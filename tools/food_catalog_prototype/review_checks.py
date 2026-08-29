"""
Phase 3 review checks — attempts to break the Phase 2 architecture.

Each check tests a specific suspicion about the Phase 2 design or its evidence.
Findings feed docs/food_architecture_review.md.

Run: python3 review_checks.py
"""

from __future__ import annotations

import json
import os
import random
import shutil
import sqlite3
import statistics

from build_catalog import build, normalize_search_text, normalize_barcode, taco_id
from corpus import build_corpus, SourceFood, Serving, SRC_BRANDED

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "results")
WORK = os.path.join(HERE, "_work_review")


# ---------------------------------------------------------------------------
# CHECK 1 — nutrient density is inverted in the Phase 2 corpus
# ---------------------------------------------------------------------------
# corpus.py declares Foundation at 40-90 nutrients and Branded at 8-14, but the
# extended-nutrient pool has only 13 members and the scaling formula divides by
# each tier's own upper bound. Foundation's large divisor crushes it below
# Branded. Every per-tier nutrient-row count in Phase 2 is therefore suspect.
#
# The mitigating fact: Taco Tuesday's registry only holds 18 nutrients (5 core
# + 13 extended), so no food can ever store 40-90 of them. The real question is
# how many of the *13 registry* nutrients each tier populates.

REALISTIC_EXTENDED = {
    # Lab-analysed foods populate almost the whole registry.
    "usda_foundation": (12, 13),
    "usda_sr_legacy": (11, 13),
    "usda_fndds": (10, 13),
    # Branded carries Nutrition Facts label values only: saturated fat, trans
    # fat, cholesterol, sodium, sugars, sometimes calcium/iron/potassium/vit D.
    "usda_branded": (5, 9),
}

_POOL = [
    "sugar", "saturated_fat", "monounsaturated_fat", "polyunsaturated_fat",
    "trans_fat", "cholesterol", "sodium", "potassium", "calcium", "iron",
    "vitamin_d", "vitamin_a_rae", "vitamin_c",
]


def reweight(foods: list[SourceFood], seed: int = 7) -> list[SourceFood]:
    """Re-draw extended nutrients using realistic per-tier density."""
    rng = random.Random(seed)
    for f in foods:
        if f.anchor:
            continue
        lo, hi = REALISTIC_EXTENDED[f.source]
        k = rng.randint(lo, hi)
        chosen = rng.sample(_POOL, k)
        f.extended = {n: round(rng.uniform(0, 500), 2) for n in chosen}
    return foods


def check_density() -> dict:
    print("\n### CHECK 1 — nutrient density inversion ###")
    out = {}
    for branded in [0, 50_000, 250_000]:
        row = {}
        for label, fix in [("phase2_as_measured", False), ("corrected", True)]:
            foods = build_corpus(branded_count=branded)
            if fix:
                foods = reweight(foods)
            db = os.path.join(WORK, f"d_{branded}_{label}.db")
            build(db, foods, fts="fts5", external_content=True)
            con = sqlite3.connect(db)
            n_food = con.execute("SELECT COUNT(*) FROM food").fetchone()[0]
            n_nut = con.execute(
                "SELECT COUNT(*) FROM food_nutrient").fetchone()[0]
            sizes = dict(con.execute(
                "SELECT name, SUM(pgsize) FROM dbstat GROUP BY name").fetchall())
            con.close()
            total = os.path.getsize(db)
            row[label] = {
                "foods": n_food,
                "nutrient_rows": n_nut,
                "rows_per_food": round(n_nut / n_food, 2),
                "db_mb": round(total / 1e6, 2),
                "food_nutrient_mb": round(sizes.get("food_nutrient", 0) / 1e6, 2),
                "food_nutrient_share": round(
                    sizes.get("food_nutrient", 0) / total * 100, 1),
            }
            os.remove(db)
        a, b = row["phase2_as_measured"], row["corrected"]
        row["db_mb_delta_pct"] = round(
            (b["db_mb"] - a["db_mb"]) / a["db_mb"] * 100, 1)
        out[str(branded)] = row
        print(f"  branded={branded:7,}  phase2: {a['rows_per_food']:5.2f} rows/food "
              f"{a['db_mb']:7.2f}MB ({a['food_nutrient_share']}% nutrients)  ->  "
              f"corrected: {b['rows_per_food']:5.2f} rows/food {b['db_mb']:7.2f}MB "
              f"({b['food_nutrient_share']}%)  delta {row['db_mb_delta_pct']:+.1f}%")
    return out


# ---------------------------------------------------------------------------
# CHECK 2 — does the porter stemmer damage brand names?
# ---------------------------------------------------------------------------
# Phase 2 adopted the porter tokenizer because it fixes "eggs" -> "egg". Porter
# is an English morphological stemmer; brand names are proper nouns and are not
# English words. If it mangles them, brand search regresses — and brand search
# is the whole reason branded data is bundled.

BRAND_PROBES = [
    "fairlife", "chobani", "kellogg", "kelloggs", "nestle", "danone",
    "hormel", "campbells", "cheerios", "doritos", "gatorade", "pringles",
    "oikos", "quest", "premier", "yoplait", "activia", "triscuit",
]
SPANISH_PROBES = [
    "pollo", "arroz", "frijoles", "tortillas", "queso", "aguacate",
    "platano", "leche", "huevos", "carne",
]


def check_tokenizer() -> dict:
    print("\n### CHECK 2 — porter stemming vs brand and Spanish terms ###")
    con = sqlite3.connect(":memory:")
    results = {}
    for label, tok in [("unicode61", "unicode61 remove_diacritics 2"),
                       ("porter", "porter unicode61 remove_diacritics 2")]:
        con.execute(f"DROP TABLE IF EXISTS t")
        con.execute(f"CREATE VIRTUAL TABLE t USING fts5(w, tokenize='{tok}')")
        stems = {}
        for w in BRAND_PROBES + SPANISH_PROBES:
            rows = con.execute(
                "SELECT term FROM fts5vocab_tmp" if False else
                "SELECT 1", ).fetchall() if False else None
            # Use the tokenizer directly via fts5 aux: insert then read vocab.
            con.execute("DELETE FROM t")
            con.execute("INSERT INTO t(w) VALUES (?)", (w,))
            con.execute("DROP TABLE IF EXISTS v")
            con.execute("CREATE VIRTUAL TABLE v USING fts5vocab(t, 'row')")
            terms = [r[0] for r in con.execute("SELECT term FROM v").fetchall()]
            con.execute("DROP TABLE v")
            stems[w] = terms[0] if terms else None
        results[label] = stems

    changed_brands = {w: (results["unicode61"][w], results["porter"][w])
                      for w in BRAND_PROBES
                      if results["unicode61"][w] != results["porter"][w]}
    changed_spanish = {w: (results["unicode61"][w], results["porter"][w])
                       for w in SPANISH_PROBES
                       if results["unicode61"][w] != results["porter"][w]}

    print(f"  brand terms altered by porter: "
          f"{len(changed_brands)}/{len(BRAND_PROBES)}")
    for w, (a, b) in list(changed_brands.items()):
        print(f"      {w:12s} {a:14s} -> {b}")
    print(f"  spanish terms altered by porter: "
          f"{len(changed_spanish)}/{len(SPANISH_PROBES)}")
    for w, (a, b) in list(changed_spanish.items()):
        print(f"      {w:12s} {a:14s} -> {b}")

    # The decisive test: does a stemmed brand still match its own name?
    con.execute("DROP TABLE IF EXISTS b")
    con.execute("CREATE VIRTUAL TABLE b USING fts5("
                "name, tokenize='porter unicode61 remove_diacritics 2')")
    for w in BRAND_PROBES:
        con.execute("INSERT INTO b(name) VALUES (?)", (f"{w} product original",))
    self_match = {}
    for w in BRAND_PROBES:
        hits = con.execute(
            "SELECT COUNT(*) FROM b WHERE b MATCH ?", (w + "*",)).fetchone()[0]
        self_match[w] = hits
    broken = [w for w, h in self_match.items() if h == 0]
    print(f"  brands that no longer match their own name: {broken or 'none'}")
    con.close()
    return {
        "brand_terms_altered": changed_brands,
        "spanish_terms_altered": changed_spanish,
        "brands_failing_self_match": broken,
        "verdict": "safe" if not broken else "REGRESSION",
    }


# ---------------------------------------------------------------------------
# CHECK 3 — are serving ids stable across a catalogue rebuild?
# ---------------------------------------------------------------------------
# The Phase 2 schema declares `serving(id INTEGER PRIMARY KEY, ...)`, assigned
# by insertion order. If anything durable (a Saved Meal, a MealEntry snapshot)
# stores a serving id, a rebuild that changes insertion order silently
# repoints it at a different serving — wrong grams, wrong calories, no error.

def check_serving_id_stability() -> dict:
    print("\n### CHECK 3 — serving id stability across rebuild ###")
    foods_a = build_corpus(branded_count=2000)
    # A later FDC release: a handful of foods removed, order otherwise intact.
    foods_b = [f for i, f in enumerate(foods_a) if not (f.anchor is False and i % 997 == 5)]

    ids = {}
    for label, foods in [("build_a", foods_a), ("build_b", foods_b)]:
        db = os.path.join(WORK, f"srv_{label}.db")
        build(db, foods, fts="none")
        con = sqlite3.connect(db)
        rows = con.execute(
            "SELECT food_id, id, description, grams FROM serving "
            "WHERE food_id LIKE 'usda:sr_legacy:17%' ORDER BY food_id, id"
        ).fetchall()
        ids[label] = {(r[0], r[2]): (r[1], r[3]) for r in rows}
        con.close()
        os.remove(db)

    shared = set(ids["build_a"]) & set(ids["build_b"])
    moved = [k for k in shared if ids["build_a"][k][0] != ids["build_b"][k][0]]
    # The dangerous case: id now points at a serving with different grams.
    a_by_id = {v[0]: (k, v[1]) for k, v in ids["build_a"].items()}
    b_by_id = {v[0]: (k, v[1]) for k, v in ids["build_b"].items()}
    repointed = []
    for sid in set(a_by_id) & set(b_by_id):
        if a_by_id[sid][0] != b_by_id[sid][0]:
            repointed.append({
                "serving_id": sid,
                "was": {"food": a_by_id[sid][0][0], "desc": a_by_id[sid][0][1],
                        "grams": a_by_id[sid][1]},
                "now": {"food": b_by_id[sid][0][0], "desc": b_by_id[sid][0][1],
                        "grams": b_by_id[sid][1]},
            })
    print(f"  servings compared: {len(shared)}")
    print(f"  servings whose id changed after rebuild: {len(moved)}")
    print(f"  ids now pointing at a DIFFERENT serving: {len(repointed)}")
    for r in repointed[:3]:
        print(f"      id={r['serving_id']} was {r['was']['desc']}"
              f" ({r['was']['grams']}g) -> now {r['now']['desc']}"
              f" ({r['now']['grams']}g)")
    return {
        "compared": len(shared),
        "ids_changed": len(moved),
        "ids_repointed_to_different_serving": len(repointed),
        "examples": repointed[:5],
        "verdict": "UNSTABLE — do not reference servings by integer id"
                   if repointed else "stable in this scenario",
    }


# ---------------------------------------------------------------------------
# CHECK 4 — multiple FDC records per GTIN
# ---------------------------------------------------------------------------
# Phase 2 gives every FDC record its own id and stores GTIN as a plain column,
# but never decides what happens when several records share a GTIN — which is
# normal in Branded Foods as labels are resubmitted over time.

def check_gtin_collisions() -> dict:
    print("\n### CHECK 4 — multiple catalogue records per GTIN ###")
    gtin = "00811620021401"
    foods = [
        SourceFood(source=SRC_BRANDED, source_ref="900001",
                   name="Fairlife, Ultra-Filtered Milk, 2% Reduced Fat",
                   brand="Fairlife, LLC", gtin_upc=gtin,
                   kcal=51.0, protein=5.29, carb=2.35, fat=2.06,
                   servings=[Serving("1 cup", 1.0, 240.0)]),
        SourceFood(source=SRC_BRANDED, source_ref="900002",
                   name="Fairlife, Ultra Filtered Milk 2%",
                   brand="Fairlife, LLC", gtin_upc=gtin,
                   kcal=52.0, protein=5.4, carb=2.4, fat=2.1,
                   servings=[Serving("1 cup", 1.0, 240.0)]),
        SourceFood(source=SRC_BRANDED, source_ref="900003",
                   name="FAIRLIFE 2% REDUCED FAT ULTRA-FILTERED MILK",
                   brand="Fairlife, LLC", gtin_upc=gtin,
                   kcal=50.0, protein=5.2, carb=2.3, fat=2.0,
                   servings=[Serving("1 cup", 1.0, 240.0)]),
    ]
    db = os.path.join(WORK, "gtin.db")
    build(db, foods, fts="fts5", external_content=True)
    con = sqlite3.connect(db)
    rows = con.execute(
        "SELECT id, name, barcode, kcal_100 FROM food ORDER BY id").fetchall()
    dupes = con.execute(
        "SELECT barcode, COUNT(*) FROM food WHERE barcode IS NOT NULL "
        "GROUP BY barcode HAVING COUNT(*) > 1").fetchall()
    con.close()
    os.remove(db)
    print(f"  distinct catalogue ids sharing one GTIN: {len(rows)}")
    for r in rows:
        print(f"      {r[0]:22s} {r[3]:6.1f} kcal  {r[1][:46]}")
    print(f"  GTIN lookup would be ambiguous for: {len(dupes)} barcode(s)")
    print("  -> a barcode scan has no deterministic winner without a rule")
    return {
        "records_sharing_gtin": len(rows),
        "ambiguous_gtins": len(dupes),
        "kcal_spread": round(max(r[3] for r in rows) - min(r[3] for r in rows), 2),
        "verdict": "Phase 2 has no product-identity concept; a rule is required",
    }


# ---------------------------------------------------------------------------
# CHECK 5 — barcode normalisation correctness
# ---------------------------------------------------------------------------

def check_barcode_normalisation() -> dict:
    print("\n### CHECK 5 — GTIN normalisation ###")
    cases = [
        ("049000050103", "UPC-A 12 digit"),
        ("0049000050103", "EAN-13 form of the same product"),
        ("00049000050103", "GTIN-14 form of the same product"),
        ("4900005010", "10 digits, short"),
        ("", "empty"),
        (None, "null"),
        ("123456789012345", "15 digits, too long"),
        ("0-49000-05010-3", "hyphenated"),
        ("abc", "non-numeric"),
    ]
    out = {}
    for raw, why in cases:
        out[str(raw)] = {"why": why, "normalised": normalize_barcode(raw)}
        print(f"  {str(raw):18s} {why:34s} -> {normalize_barcode(raw)}")
    equal = (normalize_barcode("049000050103")
             == normalize_barcode("0049000050103")
             == normalize_barcode("00049000050103")
             == normalize_barcode("0-49000-05010-3"))
    print(f"  UPC-A / EAN-13 / GTIN-14 / hyphenated all equal: {equal}")
    out["upc_ean_gtin_equivalence"] = equal
    return out


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    os.makedirs(WORK, exist_ok=True)
    payload = {
        "note": "Phase 3 review checks against the Phase 2 prototype.",
        "density": check_density(),
        "tokenizer": check_tokenizer(),
        "serving_ids": check_serving_id_stability(),
        "gtin": check_gtin_collisions(),
        "barcode": check_barcode_normalisation(),
    }
    with open(os.path.join(OUT, "review_checks.json"), "w") as fh:
        json.dump(payload, fh, indent=2)
    print(f"\nWrote {os.path.join(OUT, 'review_checks.json')}")
    shutil.rmtree(WORK, ignore_errors=True)


if __name__ == "__main__":
    main()
