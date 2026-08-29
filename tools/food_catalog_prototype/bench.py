"""
Measures the proposed catalogue: size, FTS variant cost, search latency and
search quality.

Run:  python3 bench.py            # full sweep, writes results/
      python3 bench.py --quick    # smaller branded tiers, faster

Every number produced here comes from the synthetic corpus described in
corpus.py, not from real FoodData Central data. Sizes and latencies are
structural estimates; relevance findings are about ratios and ranking, not
about FDC's literal contents.
"""

from __future__ import annotations

import argparse
import gzip
import json
import os
import shutil
import sqlite3
import statistics
import sys
import time

from build_catalog import build, normalize_search_text, table_sizes
from corpus import build_corpus

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "results")
WORK = os.path.join(HERE, "_work")

# The queries this phase is required to evaluate.
QUERIES = [
    "chicken breast", "egg", "eggs", "oatmeal", "oats", "greek yogurt",
    "fairlife", "protein shake", "coca-cola", "coke zero", "tortilla",
    "corn tortilla", "flour tortilla", "avocado", "rice", "ground beef",
    "ribeye", "whey protein", "banana",
]

# Bundle strategies under evaluation. Generic tiers are constant; the branded
# tier is the dial.
BUNDLES = {
    "A_small_generic_only": 0,
    "B_balanced_curated_branded": 50_000,
    "C_large_branded": 250_000,
    "D_full_branded_scaled": 600_000,
}
QUICK_BUNDLES = {
    "A_small_generic_only": 0,
    "B_balanced_curated_branded": 50_000,
    "C_large_branded": 150_000,
}


# Compound words FDC spells as two tokens. Curated, applied at query time.
ALIASES = {
    "ribeye": "rib eye",
    "porkchop": "pork chop",
    "cheeseburger": "cheese burger",
    "eggwhite": "egg white",
    "peanutbutter": "peanut butter",
}


def expand_query(raw: str) -> str:
    norm = normalize_search_text(raw)
    return ALIASES.get(norm.replace(" ", ""), norm)


def fts_match_query(raw: str) -> str:
    """
    Turn user text into an FTS MATCH expression.

    Every token is required and the final one is a prefix, so results narrow as
    the user types rather than exploding.
    """
    tokens = expand_query(raw).split()
    if not tokens:
        return ""
    return " AND ".join(tokens[:-1] + [tokens[-1] + "*"])


# Ranking. bm25() returns a negative score in SQLite where more negative is a
# better match, so it is negated before weighting.
SEARCH_SQL = """
SELECT f.id, f.name, f.brand, f.source, f.data_quality,
       f.kcal_100, f.protein_100,
       (-bm25(food_fts)) * 1.0
         + (f.data_quality / 100.0) * :quality_weight
         + (CASE WHEN f.search_name = :exact THEN 6.0 ELSE 0 END)
         + (CASE WHEN f.search_name LIKE :prefix THEN 2.5 ELSE 0 END)
         AS score
FROM food_fts
JOIN food f ON f.rowid = food_fts.rowid
WHERE food_fts MATCH :match AND f.archived = 0
ORDER BY score DESC
LIMIT :limit
"""


def search(con: sqlite3.Connection, raw: str, limit: int = 25,
           quality_weight: float = 4.0) -> list[tuple]:
    match = fts_match_query(raw)
    if not match:
        return []
    norm = expand_query(raw)
    return con.execute(SEARCH_SQL, {
        "match": match, "exact": norm, "prefix": norm + "%",
        "quality_weight": quality_weight, "limit": limit,
    }).fetchall()


def dedupe(rows: list[tuple]) -> list[tuple]:
    """
    Collapse branded near-duplicates.

    Keyed on (brand, first three words of the name). Real branded data repeats
    one product across package sizes and re-submissions; without this the first
    screen of results is the same item over and over.
    """
    seen: set[tuple] = set()
    out = []
    for r in rows:
        _id, name, brand, source, *_ = r
        if source == "usda_branded":
            key = (brand, " ".join(normalize_search_text(name).split()[:3]))
            if key in seen:
                continue
            seen.add(key)
        out.append(r)
    return out


def time_query(con: sqlite3.Connection, raw: str, repeats: int = 12) -> float:
    """Median wall-clock milliseconds for one search, warm cache."""
    search(con, raw)  # warm
    samples = []
    for _ in range(repeats):
        t0 = time.perf_counter()
        search(con, raw)
        samples.append((time.perf_counter() - t0) * 1000.0)
    return statistics.median(samples)


def gzip_size(path: str) -> int:
    gz = path + ".gz"
    with open(path, "rb") as fi, gzip.open(gz, "wb", compresslevel=9) as fo:
        shutil.copyfileobj(fi, fo)
    size = os.path.getsize(gz)
    os.remove(gz)
    return size


def mb(n: int) -> float:
    return round(n / 1_000_000, 2)


def run_bundles(bundles: dict[str, int]) -> dict:
    results = {}
    for label, branded in bundles.items():
        print(f"\n=== bundle {label}: branded={branded:,} ===", flush=True)
        t0 = time.time()
        foods = build_corpus(branded_count=branded)
        db = os.path.join(WORK, f"{label}.db")
        build(db, foods, fts="fts5", external_content=True)
        build_secs = time.time() - t0

        con = sqlite3.connect(db)
        counts = {
            "foods": con.execute("SELECT COUNT(*) FROM food").fetchone()[0],
            "servings": con.execute("SELECT COUNT(*) FROM serving").fetchone()[0],
            "nutrient_rows":
                con.execute("SELECT COUNT(*) FROM food_nutrient").fetchone()[0],
            "with_barcode": con.execute(
                "SELECT COUNT(*) FROM food WHERE barcode IS NOT NULL").fetchone()[0],
            "servings_unknown_grams": con.execute(
                "SELECT COUNT(*) FROM serving WHERE grams IS NULL").fetchone()[0],
        }
        latencies = {q: time_query(con, q) for q in QUERIES}
        con.close()

        raw = os.path.getsize(db)
        results[label] = {
            "branded_count": branded,
            "counts": counts,
            "db_bytes": raw,
            "db_mb": mb(raw),
            "db_gzip_mb": mb(gzip_size(db)),
            "tables_mb": {k: mb(v) for k, v in table_sizes(db).items()},
            "latency_ms": {k: round(v, 3) for k, v in latencies.items()},
            "latency_median_ms": round(statistics.median(latencies.values()), 3),
            "latency_p95_ms": round(max(latencies.values()), 3),
            "build_seconds": round(build_secs, 1),
        }
        print(f"  foods={counts['foods']:,} nutrient_rows={counts['nutrient_rows']:,} "
              f"db={mb(raw)}MB gz={results[label]['db_gzip_mb']}MB "
              f"median={results[label]['latency_median_ms']}ms", flush=True)
    return results


def run_fts_variants(branded: int = 50_000) -> dict:
    """Compare FTS5 external-content, FTS5 standalone, FTS4, and no FTS."""
    foods = build_corpus(branded_count=branded)
    out = {}
    variants = [
        ("none", "none", False),
        ("fts5_external_content", "fts5", True),
        ("fts5_standalone", "fts5", False),
        ("fts4_external_content", "fts4", True),
    ]
    for label, kind, external in variants:
        db = os.path.join(WORK, f"fts_{label}.db")
        try:
            build(db, foods, fts=kind, external_content=external)
        except sqlite3.OperationalError as e:
            out[label] = {"error": str(e)}
            continue
        size = os.path.getsize(db)
        entry = {"db_mb": mb(size), "tables_mb": {k: mb(v)
                                                  for k, v in table_sizes(db).items()}}
        if kind != "none":
            con = sqlite3.connect(db)
            try:
                entry["latency_median_ms"] = round(
                    statistics.median(time_query(con, q) for q in QUERIES), 3)
            except sqlite3.OperationalError as e:
                entry["query_error"] = str(e)
            con.close()
        out[label] = entry
        print(f"  {label:28s} {entry['db_mb']:8.2f}MB "
              f"{entry.get('latency_median_ms','-')}", flush=True)
    return out


def run_quality(branded: int = 250_000, deep_limit: int = 500) -> dict:
    """
    Judge result quality for each query.

    "Did the right food come back" is measured by stable food id, never by
    fuzzy name matching — a loose name check reports success whenever anything
    vaguely similar appears, which hides exactly the burying problem this
    benchmark exists to detect. `deep_limit` looks far past the visible result
    page so a target that is merely ranked badly is distinguishable from one
    that is genuinely unmatched.
    """
    from search_experiments import EXPECTED

    foods = build_corpus(branded_count=branded)
    db = os.path.join(WORK, "quality.db")
    build(db, foods, fts="fts5", external_content=True)
    con = sqlite3.connect(db)

    report = {}
    for q in QUERIES:
        rows = search(con, q, limit=25)
        deduped = dedupe(rows)
        top10 = deduped[:10]
        generic_in_top10 = sum(1 for r in top10 if r[3] != "usda_branded")

        expected_id = EXPECTED.get(q)
        rank_visible = None
        rank_deep = None
        if expected_id:
            for i, r in enumerate(deduped):
                if r[0] == expected_id:
                    rank_visible = i + 1
                    break
            deep = dedupe(search(con, q, limit=deep_limit))
            for i, r in enumerate(deep):
                if r[0] == expected_id:
                    rank_deep = i + 1
                    break

        report[q] = {
            "expected_id": expected_id,
            "results_before_dedup": len(rows),
            "results_after_dedup": len(deduped),
            "duplicates_removed": len(rows) - len(deduped),
            "generic_in_top10": generic_in_top10,
            "target_rank_in_top25": rank_visible,
            "target_rank_deep": rank_deep,
            "latency_ms": round(time_query(con, q), 3),
            "top5": [
                {"name": r[1], "brand": r[2], "source": r[3],
                 "score": round(r[7], 2)}
                for r in deduped[:5]
            ],
        }
    con.close()
    return report


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--quick", action="store_true")
    args = ap.parse_args()

    os.makedirs(OUT, exist_ok=True)
    os.makedirs(WORK, exist_ok=True)

    print("SQLite:", sqlite3.sqlite_version)
    print("\n########## FTS VARIANT COMPARISON ##########")
    fts = run_fts_variants(50_000)

    print("\n########## BUNDLE STRATEGIES ##########")
    bundles = run_bundles(QUICK_BUNDLES if args.quick else BUNDLES)

    print("\n########## SEARCH QUALITY ##########")
    quality = run_quality(150_000 if args.quick else 250_000)
    for q, r in quality.items():
        print(f"  {q:18s} dedup -{r['duplicates_removed']:3d} "
              f"generic_top10={r['generic_in_top10']}/10 "
              f"rank25={r['target_rank_in_top25']} "
              f"deep={r['target_rank_deep']} {r['latency_ms']}ms")

    payload = {
        "sqlite_version": sqlite3.sqlite_version,
        "python": sys.version.split()[0],
        "data_source": "SYNTHETIC FDC-shaped corpus (see corpus.py). "
                       "Not real FoodData Central data.",
        "fts_variants": fts,
        "bundles": bundles,
        "search_quality": quality,
    }
    with open(os.path.join(OUT, "benchmark.json"), "w") as fh:
        json.dump(payload, fh, indent=2)
    print(f"\nWrote {os.path.join(OUT, 'benchmark.json')}")

    shutil.rmtree(WORK, ignore_errors=True)


if __name__ == "__main__":
    main()
