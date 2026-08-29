"""
Diagnoses why the first ranking attempt underperformed, and tests a fix.

Three failures came out of search_experiments.py:

  1. Raising the generic-vs-branded prior from 0 to 16 barely changed the
     result mix (0.52 -> 0.53 generic share). Something is swamping it.
  2. "bananas" finds nothing even though an anchor food is named
     "Bananas, ripe and slightly ripe, raw".
  3. "ribeye" never matches "Beef, rib eye steak, ..." — one token vs two.

This script establishes the cause of each and measures a revised ranking that
sorts by an explicit match tier first and uses bm25 only to break ties inside
a tier, instead of adding a small constant to an unbounded relevance score.

Run: python3 ranking_diagnosis.py
"""

from __future__ import annotations

import json
import os
import shutil
import sqlite3
import statistics

from build_catalog import build, normalize_search_text
from corpus import build_corpus, SRC_BRANDED
from search_experiments import EXPECTED

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "results")
WORK = os.path.join(HERE, "_work_diag")
TOKENIZER = "porter unicode61 remove_diacritics 2"

# Alias expansion for compound words FDC spells as two tokens. A short curated
# list, applied at query time, not a general speller.
ALIASES = {
    "ribeye": "rib eye",
    "porkchop": "pork chop",
    "cheeseburger": "cheese burger",
    "eggwhite": "egg white",
    "peanutbutter": "peanut butter",
}


def make_db(foods) -> str:
    db = os.path.join(WORK, "diag.db")
    build(db, foods, fts="none")
    con = sqlite3.connect(db)
    con.execute(
        f"CREATE VIRTUAL TABLE food_fts USING fts5("
        f"search_name, content='food', content_rowid='rowid', "
        f"tokenize='{TOKENIZER}')")
    con.execute("INSERT INTO food_fts(rowid, search_name) "
                "SELECT rowid, search_name FROM food")
    con.commit()
    con.close()
    return db


def expand(raw: str) -> str:
    norm = normalize_search_text(raw)
    return ALIASES.get(norm.replace(" ", ""), norm)


def match_expr(raw: str) -> str:
    t = expand(raw).split()
    return " AND ".join(t[:-1] + [t[-1] + "*"]) if t else ""


# --- Ranking A: the original additive score -------------------------------
SQL_ADDITIVE = """
SELECT f.id, f.name, f.source, (-bm25(food_fts)) AS raw_bm25,
       (-bm25(food_fts)) + (f.data_quality / 100.0) * :qw
         + (CASE WHEN f.search_name = :exact THEN 6.0 ELSE 0 END) AS score
FROM food_fts JOIN food f ON f.rowid = food_fts.rowid
WHERE food_fts MATCH :m AND f.archived = 0
ORDER BY score DESC LIMIT :lim
"""

# --- Ranking B: explicit tiers, bm25 only breaks ties ----------------------
# Tier is fully determined by how the name matched and which dataset it came
# from, so it cannot be swamped by an unbounded relevance number.
SQL_TIERED = """
SELECT f.id, f.name, f.source, (-bm25(food_fts)) AS raw_bm25,
  (
    CASE WHEN f.search_name = :exact THEN 400
         WHEN f.search_name LIKE :prefix THEN 300
         WHEN f.search_name LIKE :word THEN 200
         ELSE 100 END
    + CASE WHEN f.source = 'usda_branded' THEN 0 ELSE 50 END
  ) AS tier
FROM food_fts JOIN food f ON f.rowid = food_fts.rowid
WHERE food_fts MATCH :m AND f.archived = 0
ORDER BY tier DESC, (-bm25(food_fts)) DESC LIMIT :lim
"""


def run(con, sql, raw, qw=4.0, lim=40):
    m = match_expr(raw)
    if not m:
        return []
    n = expand(raw)
    params = {"m": m, "exact": n, "prefix": n + "%", "word": "%" + n + "%",
              "qw": qw, "lim": lim}
    # Trim params the statement does not use.
    used = {k: v for k, v in params.items() if ":" + k in sql}
    used["m"] = m
    used["lim"] = lim
    return con.execute(sql, used).fetchall()


def rank_of(rows, fid):
    for i, r in enumerate(rows):
        if r[0] == fid:
            return i + 1
    return None


def diagnose_bananas(con) -> dict:
    """Establish exactly why the banana anchor does or does not surface."""
    fid = "usda:sr_legacy:747997"
    row = con.execute(
        "SELECT id, name, search_name FROM food WHERE id = ?", (fid,)).fetchone()
    hits = con.execute(
        "SELECT COUNT(*) FROM food_fts WHERE food_fts MATCH 'bananas*'"
    ).fetchone()[0]
    in_index = con.execute(
        "SELECT COUNT(*) FROM food_fts JOIN food f ON f.rowid = food_fts.rowid "
        "WHERE food_fts MATCH 'bananas*' AND f.id = ?", (fid,)).fetchone()[0]
    additive_rank = rank_of(run(con, SQL_ADDITIVE, "bananas", lim=200), fid)
    tiered_rank = rank_of(run(con, SQL_TIERED, "bananas", lim=200), fid)
    return {
        "anchor_search_name": row[2] if row else None,
        "total_matches_for_bananas": hits,
        "anchor_present_in_match_set": bool(in_index),
        "rank_additive_top200": additive_rank,
        "rank_tiered_top200": tiered_rank,
    }


def compare_rankings(con) -> dict:
    out = {}
    for label, sql in [("additive", SQL_ADDITIVE), ("tiered", SQL_TIERED)]:
        ranks, generic_share = {}, []
        for q, fid in EXPECTED.items():
            rows = run(con, sql, q, lim=40)
            ranks[q] = rank_of(rows, fid)
            top10 = rows[:10]
            if top10:
                generic_share.append(
                    sum(1 for r in top10 if r[2] != SRC_BRANDED) / len(top10))
        found = [v for v in ranks.values() if v is not None]
        out[label] = {
            "ranks": ranks,
            "found": len(found),
            "of": len(ranks),
            "in_top3": sum(1 for v in found if v <= 3),
            "median_rank": statistics.median(found) if found else None,
            "mean_generic_share_top10": round(statistics.mean(generic_share), 3),
        }
        print(f"  {label:10s} found={out[label]['found']}/{len(ranks)} "
              f"top3={out[label]['in_top3']} "
              f"generic_top10={out[label]['mean_generic_share_top10']:.2f}")
    return out


def bm25_spread(con) -> dict:
    """Show how wide raw bm25 is, which is why adding 4.0 changed nothing."""
    rows = run(con, SQL_ADDITIVE, "greek yogurt", lim=200)
    vals = [r[3] for r in rows]
    return {
        "query": "greek yogurt",
        "n": len(vals),
        "min_bm25": round(min(vals), 3) if vals else None,
        "max_bm25": round(max(vals), 3) if vals else None,
        "spread": round(max(vals) - min(vals), 3) if vals else None,
        "note": "A prior of 4.0 added to a score whose spread is far larger "
                "cannot reorder the list; the tiered ranking fixes this.",
    }


def alias_check(con) -> dict:
    """Confirm the alias list is what rescues 'ribeye'."""
    fid = EXPECTED["ribeye"]
    without = con.execute(
        "SELECT COUNT(*) FROM food_fts JOIN food f ON f.rowid = food_fts.rowid "
        "WHERE food_fts MATCH 'ribeye*' AND f.id = ?", (fid,)).fetchone()[0]
    with_alias = rank_of(run(con, SQL_TIERED, "ribeye", lim=40), fid)
    return {
        "matches_without_alias": bool(without),
        "rank_with_alias": with_alias,
        "aliases_used": ALIASES,
    }


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    os.makedirs(WORK, exist_ok=True)
    foods = build_corpus(branded_count=150_000)
    db = make_db(foods)
    con = sqlite3.connect(db)

    print("### why the additive prior did nothing ###")
    spread = bm25_spread(con)
    print(f"  bm25 range for 'greek yogurt': {spread['min_bm25']} .. "
          f"{spread['max_bm25']} (spread {spread['spread']})")

    print("\n### bananas diagnosis ###")
    ban = diagnose_bananas(con)
    for k, v in ban.items():
        print(f"  {k}: {v}")

    print("\n### ranking comparison ###")
    cmp = compare_rankings(con)

    print("\n### ribeye alias ###")
    alias = alias_check(con)
    for k, v in alias.items():
        if k != "aliases_used":
            print(f"  {k}: {v}")

    con.close()
    with open(os.path.join(OUT, "ranking_diagnosis.json"), "w") as fh:
        json.dump({
            "data_source": "SYNTHETIC FDC-shaped corpus (corpus.py)",
            "bm25_spread": spread,
            "bananas": ban,
            "ranking_comparison": cmp,
            "alias": alias,
        }, fh, indent=2)
    print(f"\nWrote {os.path.join(OUT, 'ranking_diagnosis.json')}")
    shutil.rmtree(WORK, ignore_errors=True)


if __name__ == "__main__":
    main()
