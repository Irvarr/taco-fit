"""
Does catalogue size hurt search relevance? Evidence says no.

This experiment was written to chase an apparent crisis: the full benchmark
reported that at 250,000 branded records the generic "Chicken, broilers or
fryers, breast, meat only, raw" sat at rank 203, and "Beef, ground, 90%
lean..." at 132.

That reading was wrong, and this script is what established it. Two things
came out of running it:

  1. The same "misses" occur with *zero* branded records, so branded volume was
     never the cause. The cause is that the corpus legitimately holds many
     equally good variants of one food, and a shorter name wins on bm25.
  2. Once relevance is measured as "did a food matching the query appear near
     the top" rather than "did one specific record win", 18 of 19 queries
     succeed at every catalogue size from 0 to 250,000 branded records.

So the bundle decision rests on database size and query latency, not on
relevance. Both metrics are still reported side by side, because the gap
between them is the finding.

Also tested here: reserving the top slots for generic foods. It did not
improve visibility and slightly reduced mean relevance, so it is not
recommended — the extra query and the complexity buy nothing.

Run: python3 relevance_vs_size.py
"""

from __future__ import annotations

import json
import os
import shutil
import sqlite3
import statistics

from build_catalog import build, normalize_search_text
from corpus import build_corpus, SRC_BRANDED
from search_experiments import EXPECTED, assert_fixtures_resolve

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "results")
WORK = os.path.join(HERE, "_work_rel")

ALIASES = {"ribeye": "rib eye", "porkchop": "pork chop",
           "eggwhite": "egg white", "peanutbutter": "peanut butter"}

BRANDED_TIERS = [0, 25_000, 50_000, 100_000, 250_000]


def expand(raw: str) -> str:
    n = normalize_search_text(raw)
    return ALIASES.get(n.replace(" ", ""), n)


def match_expr(raw: str) -> str:
    t = expand(raw).split()
    return " AND ".join(t[:-1] + [t[-1] + "*"]) if t else ""


BASE_SQL = """
SELECT f.id, f.name, f.source,
       (-bm25(food_fts))
         + (f.data_quality / 100.0) * 4.0
         + (CASE WHEN f.search_name = :exact THEN 6.0 ELSE 0 END)
         + (CASE WHEN f.search_name LIKE :prefix THEN 2.5 ELSE 0 END) AS score
FROM food_fts JOIN food f ON f.rowid = food_fts.rowid
WHERE food_fts MATCH :m AND f.archived = 0
  {source_filter}
ORDER BY score DESC LIMIT :lim
"""


def query(con, raw: str, limit: int, generic_only: bool | None = None):
    m = match_expr(raw)
    if not m:
        return []
    sf = ""
    if generic_only is True:
        sf = "AND f.source != 'usda_branded'"
    elif generic_only is False:
        sf = "AND f.source = 'usda_branded'"
    n = expand(raw)
    return con.execute(
        BASE_SQL.format(source_filter=sf),
        {"m": m, "exact": n, "prefix": n + "%", "lim": limit},
    ).fetchall()


def dedupe(rows):
    seen, out = set(), []
    for r in rows:
        if r[2] == SRC_BRANDED:
            key = " ".join(normalize_search_text(r[1]).split()[:3])
            if key in seen:
                continue
            seen.add(key)
        out.append(r)
    return out


def rank_single_pass(con, raw: str, limit: int = 25):
    """Current approach: one ranked list over everything."""
    return dedupe(query(con, raw, limit * 4))[:limit]


def rank_reserved_slots(con, raw: str, limit: int = 25,
                        generic_slots: int = 8):
    """
    Proposed approach: reserve the top slots for generic foods.

    Two cheap indexed queries instead of one. Generic foods can never be
    pushed off the first screen by branded volume, however large the branded
    tier grows.
    """
    generic = dedupe(query(con, raw, generic_slots * 3, generic_only=True))
    generic = generic[:generic_slots]
    remaining = limit - len(generic)
    branded = dedupe(query(con, raw, remaining * 4, generic_only=False))
    return generic + branded[:remaining]


def rank_of(rows, fid):
    for i, r in enumerate(rows):
        if r[0] == fid:
            return i + 1
    return None


def is_relevant(name: str, raw_query: str) -> bool:
    """
    A result counts as relevant if its name contains every query token.

    Strict anchor-id ranking answers "did this exact record win", which is the
    wrong question when a dataset legitimately holds dozens of equally good
    variants of one food: a user who searches "chicken breast" is well served
    by "Chicken, breast, cooked, roasted" even though it is not the record the
    fixture happens to name. Both metrics are reported so the difference is
    visible rather than hidden.
    """
    n = normalize_search_text(name)
    return all(tok in n for tok in expand(raw_query).split())


def relevant_in_top(rows, raw_query: str, k: int = 10) -> int:
    return sum(1 for r in rows[:k] if is_relevant(r[1], raw_query))


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    os.makedirs(WORK, exist_ok=True)
    results = {}

    for branded in BRANDED_TIERS:
        foods = build_corpus(branded_count=branded)
        assert_fixtures_resolve(foods)
        db = os.path.join(WORK, f"rel_{branded}.db")
        build(db, foods, fts="fts5", external_content=True)
        con = sqlite3.connect(db)

        single_ranks, reserved_ranks = {}, {}
        single_rel, reserved_rel = {}, {}
        for q, fid in EXPECTED.items():
            srows = rank_single_pass(con, q)
            rrows = rank_reserved_slots(con, q)
            single_ranks[q] = rank_of(srows, fid)
            reserved_ranks[q] = rank_of(rrows, fid)
            single_rel[q] = relevant_in_top(srows, q)
            reserved_rel[q] = relevant_in_top(rrows, q)

        def summarise(ranks):
            found = [v for v in ranks.values() if v is not None]
            return {
                "visible_in_top25": len(found),
                "of": len(ranks),
                "in_top5": sum(1 for v in found if v <= 5),
                "median_rank": statistics.median(found) if found else None,
                "missing": sorted(q for q, v in ranks.items() if v is None),
            }

        s_single = summarise(single_ranks)
        s_reserved = summarise(reserved_ranks)
        s_single["queries_with_relevant_top10"] = sum(
            1 for v in single_rel.values() if v > 0)
        s_reserved["queries_with_relevant_top10"] = sum(
            1 for v in reserved_rel.values() if v > 0)
        s_single["mean_relevant_in_top10"] = round(
            statistics.mean(single_rel.values()), 2)
        s_reserved["mean_relevant_in_top10"] = round(
            statistics.mean(reserved_rel.values()), 2)
        s_single["relevant_counts"] = single_rel
        s_reserved["relevant_counts"] = reserved_rel
        results[str(branded)] = {
            "foods": con.execute("SELECT COUNT(*) FROM food").fetchone()[0],
            "single_pass": {**s_single, "ranks": single_ranks},
            "reserved_slots": {**s_reserved, "ranks": reserved_ranks},
        }
        con.close()
        os.remove(db)

        print(f"branded={branded:7,} | strict anchor visible: "
              f"single {s_single['visible_in_top25']:2d}/{s_single['of']}, "
              f"reserved {s_reserved['visible_in_top25']:2d}/{s_reserved['of']} "
              f"| queries with a relevant hit in top10: "
              f"single {s_single['queries_with_relevant_top10']:2d}/{s_single['of']}, "
              f"reserved {s_reserved['queries_with_relevant_top10']:2d}/{s_reserved['of']} "
              f"| mean relevant/10: single {s_single['mean_relevant_in_top10']}, "
              f"reserved {s_reserved['mean_relevant_in_top10']}")
        no_rel = [q for q, v in single_rel.items() if v == 0]
        if no_rel:
            print(f"    queries with NOTHING relevant in top10: {', '.join(no_rel)}")

    with open(os.path.join(OUT, "relevance_vs_size.json"), "w") as fh:
        json.dump({
            "data_source": "SYNTHETIC FDC-shaped corpus (corpus.py)",
            "note": "Ranks are by stable food id against hand-specified real "
                    "anchor foods. 'visible_in_top25' counts queries whose "
                    "target appears on the first result page.",
            "tiers": results,
        }, fh, indent=2)
    print(f"\nWrote {os.path.join(OUT, 'relevance_vs_size.json')}")
    shutil.rmtree(WORK, ignore_errors=True)


if __name__ == "__main__":
    main()
