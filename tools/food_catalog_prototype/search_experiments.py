"""
Targeted search experiments.

The first benchmark run surfaced two concrete relevance failures:

  "eggs"   -> misses "Egg, whole, raw, fresh"      (plural vs singular)
  "ribeye" -> misses "Beef, rib eye steak, ..."    (compound vs two words)

Both are ordinary things a user types, so this script isolates what actually
fixes them rather than guessing. It also measures how hard the generic-vs-
branded ranking prior has to push before whole foods stop being buried.

Run: python3 search_experiments.py
"""

from __future__ import annotations

import json
import os
import shutil
import sqlite3
import statistics
import time

from build_catalog import build, normalize_search_text
from corpus import build_corpus, SRC_BRANDED

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "results")
WORK = os.path.join(HERE, "_work_exp")

PROBLEM_QUERIES = ["eggs", "ribeye", "oats", "oatmeal", "bananas", "avocados"]

# Query -> the anchor food id that a good search MUST surface.
EXPECTED = {
    "chicken breast": "usda:sr_legacy:171077",
    "egg": "usda:sr_legacy:173424",
    "eggs": "usda:sr_legacy:173424",
    "oatmeal": "usda:fndds:2262079",
    "oats": "usda:sr_legacy:169705",
    "greek yogurt": "usda:sr_legacy:170890",
    "fairlife": "usda:branded:2032443",
    "coca-cola": "usda:branded:2100221",
    "coke zero": "usda:branded:2100222",
    "corn tortilla": "usda:sr_legacy:171705",
    "flour tortilla": "usda:sr_legacy:171706",
    "avocado": "usda:sr_legacy:171706b",
    "rice": "usda:sr_legacy:169756",
    "ground beef": "usda:sr_legacy:174032",
    "ribeye": "usda:sr_legacy:168608",
    "whey protein": "usda:branded:2455001",
    "banana": "usda:foundation:747997",
    "bananas": "usda:foundation:747997",
    "avocados": "usda:sr_legacy:171706b",
}


def build_variant(foods, tokenizer: str, name: str) -> str:
    """Build a catalogue whose FTS table uses a specific tokenizer."""
    db = os.path.join(WORK, f"{name}.db")
    build(db, foods, fts="none")
    con = sqlite3.connect(db)
    con.execute(
        f"CREATE VIRTUAL TABLE food_fts USING fts5("
        f"search_name, content='food', content_rowid='rowid', "
        f"tokenize='{tokenizer}')")
    con.execute("INSERT INTO food_fts(rowid, search_name) "
                "SELECT rowid, search_name FROM food")
    con.commit()
    con.close()
    return db


SQL = """
SELECT f.id, f.name, f.source,
       (-bm25(food_fts)) * 1.0
         + (f.data_quality / 100.0) * :qw
         + (CASE WHEN f.search_name = :exact THEN 6.0 ELSE 0 END)
         + (CASE WHEN f.search_name LIKE :prefix THEN 2.5 ELSE 0 END) AS score
FROM food_fts JOIN food f ON f.rowid = food_fts.rowid
WHERE food_fts MATCH :m AND f.archived = 0
ORDER BY score DESC LIMIT 40
"""


def match_expr(raw: str) -> str:
    t = normalize_search_text(raw).split()
    return " AND ".join(t[:-1] + [t[-1] + "*"]) if t else ""


def run(con, raw: str, qw: float = 4.0):
    m = match_expr(raw)
    if not m:
        return []
    n = normalize_search_text(raw)
    try:
        return con.execute(SQL, {"m": m, "exact": n, "prefix": n + "%",
                                 "qw": qw}).fetchall()
    except sqlite3.OperationalError:
        return []


def rank_of(rows, food_id: str) -> int | None:
    for i, r in enumerate(rows):
        if r[0] == food_id:
            return i + 1
    return None


def experiment_tokenizers(foods) -> dict:
    """Does the porter stemmer fix plural queries without wrecking others?"""
    out = {}
    for label, tok in [
        ("unicode61", "unicode61 remove_diacritics 2"),
        ("porter_unicode61", "porter unicode61 remove_diacritics 2"),
    ]:
        db = build_variant(foods, tok, label)
        con = sqlite3.connect(db)
        ranks = {}
        for q, expected in EXPECTED.items():
            ranks[q] = rank_of(run(con, q), expected)
        con.close()
        found = sum(1 for v in ranks.values() if v is not None)
        top3 = sum(1 for v in ranks.values() if v is not None and v <= 3)
        out[label] = {"tokenizer": tok, "ranks": ranks,
                      "found": found, "of": len(ranks), "in_top3": top3}
        print(f"  {label:20s} found={found}/{len(ranks)} top3={top3}")
        for q in PROBLEM_QUERIES:
            print(f"      {q:12s} rank={ranks.get(q)}")
    return out


def experiment_quality_weight(foods) -> dict:
    """How hard must the generic prior push to keep whole foods visible?"""
    db = build_variant(foods, "porter unicode61 remove_diacritics 2", "qw")
    con = sqlite3.connect(db)
    out = {}
    for qw in [0.0, 2.0, 4.0, 8.0, 16.0]:
        generic_share = []
        target_ranks = []
        for q, expected in EXPECTED.items():
            rows = run(con, q, qw=qw)[:10]
            if rows:
                generic_share.append(
                    sum(1 for r in rows if r[2] != SRC_BRANDED) / len(rows))
            r = rank_of(run(con, q, qw=qw), expected)
            if r:
                target_ranks.append(r)
        out[str(qw)] = {
            "mean_generic_share_top10": round(
                statistics.mean(generic_share), 3) if generic_share else 0,
            "median_target_rank": statistics.median(target_ranks)
            if target_ranks else None,
            "targets_found": len(target_ranks),
        }
        print(f"  quality_weight={qw:5.1f} generic_top10="
              f"{out[str(qw)]['mean_generic_share_top10']:.2f} "
              f"median_target_rank={out[str(qw)]['median_target_rank']} "
              f"found={len(target_ranks)}/{len(EXPECTED)}")
    con.close()
    return out


def experiment_fts4(foods) -> dict:
    """Can FTS4 do the same job? It has no bm25()."""
    db = os.path.join(WORK, "fts4.db")
    build(db, foods, fts="fts4", external_content=True)
    con = sqlite3.connect(db)
    result = {}
    try:
        con.execute("SELECT bm25(food_fts) FROM food_fts LIMIT 1").fetchall()
        result["bm25_available"] = True
    except sqlite3.OperationalError as e:
        result["bm25_available"] = False
        result["bm25_error"] = str(e)
    try:
        rows = con.execute(
            "SELECT docid FROM food_fts WHERE food_fts MATCH 'chicken*' "
            "LIMIT 5").fetchall()
        result["match_works"] = len(rows) > 0
    except sqlite3.OperationalError as e:
        result["match_works"] = False
        result["match_error"] = str(e)
    try:
        con.execute("SELECT matchinfo(food_fts) FROM food_fts "
                    "WHERE food_fts MATCH 'chicken*' LIMIT 1").fetchall()
        result["matchinfo_available"] = True
    except sqlite3.OperationalError as e:
        result["matchinfo_available"] = False
        result["matchinfo_error"] = str(e)
    con.close()
    print(f"  FTS4: bm25={result['bm25_available']} "
          f"match={result['match_works']} "
          f"matchinfo={result['matchinfo_available']}")
    return result


def experiment_latency_scaling() -> dict:
    """Latency and size as the branded tier grows."""
    out = {}
    for branded in [0, 50_000, 150_000, 300_000, 600_000]:
        foods = build_corpus(branded_count=branded)
        db = os.path.join(WORK, f"scale_{branded}.db")
        build(db, foods, fts="fts5", external_content=True)
        con = sqlite3.connect(db)
        lat = []
        for q in ["chicken breast", "greek yogurt", "tortilla", "rice", "banana"]:
            run(con, q)
            s = []
            for _ in range(10):
                t0 = time.perf_counter()
                run(con, q)
                s.append((time.perf_counter() - t0) * 1000)
            lat.append(statistics.median(s))
        n = con.execute("SELECT COUNT(*) FROM food").fetchone()[0]
        nr = con.execute("SELECT COUNT(*) FROM food_nutrient").fetchone()[0]
        con.close()
        size = os.path.getsize(db)
        out[str(branded)] = {
            "foods": n, "nutrient_rows": nr,
            "db_mb": round(size / 1e6, 2),
            "median_latency_ms": round(statistics.median(lat), 3),
            "max_latency_ms": round(max(lat), 3),
        }
        print(f"  branded={branded:7,} foods={n:8,} db={size/1e6:7.1f}MB "
              f"median={out[str(branded)]['median_latency_ms']:7.3f}ms "
              f"max={out[str(branded)]['max_latency_ms']:7.3f}ms")
        os.remove(db)
    return out


def assert_fixtures_resolve(foods) -> None:
    """
    Every EXPECTED id must name a real anchor food.

    Without this a typo in the fixture looks exactly like a search-relevance
    failure — which is precisely what happened on the first run, where a wrong
    id for the banana anchor was misread as a ranking problem.
    """
    from build_catalog import taco_id
    known = {taco_id(f.source, f.source_ref) for f in foods if f.anchor}
    missing = {q: fid for q, fid in EXPECTED.items() if fid not in known}
    if missing:
        raise SystemExit(
            f"Benchmark fixture is wrong, not the search: {missing}")


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    os.makedirs(WORK, exist_ok=True)
    foods = build_corpus(branded_count=150_000)
    assert_fixtures_resolve(foods)

    print("SQLite:", sqlite3.sqlite_version)
    print("\n### tokenizer comparison ###")
    tok = experiment_tokenizers(foods)
    print("\n### generic-vs-branded ranking prior ###")
    qw = experiment_quality_weight(foods)
    print("\n### FTS4 capability ###")
    fts4 = experiment_fts4(foods)
    print("\n### latency / size scaling ###")
    scaling = experiment_latency_scaling()

    with open(os.path.join(OUT, "search_experiments.json"), "w") as fh:
        json.dump({
            "sqlite_version": sqlite3.sqlite_version,
            "data_source": "SYNTHETIC FDC-shaped corpus (corpus.py)",
            "tokenizers": tok,
            "quality_weight": qw,
            "fts4": fts4,
            "scaling": scaling,
        }, fh, indent=2)
    print(f"\nWrote {os.path.join(OUT, 'search_experiments.json')}")
    shutil.rmtree(WORK, ignore_errors=True)


if __name__ == "__main__":
    main()
