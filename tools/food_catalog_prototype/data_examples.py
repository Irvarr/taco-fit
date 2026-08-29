"""
Emits normalised records for the ten foods Phase 2 is required to show.

The point is to run the proposed domain model over awkward real cases —
missing micronutrients, servings with no gram equivalent, branded records with
GTINs — rather than over an imagined tidy schema.

Nutrition values are published USDA figures carried in corpus.py. They are
representative, not extracted from a local copy of FoodData Central; see the
evidence caveat in docs/food_nutrient_architecture.md.

Run: python3 data_examples.py            # writes results/data_examples.md
"""

from __future__ import annotations

import json
import os
import sqlite3

from build_catalog import build, NUTRIENTS
from corpus import build_corpus

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "results")

UNITS = {n[0]: n[2] for n in NUTRIENTS}
DISPLAY = {n[0]: n[1] for n in NUTRIENTS}

# The ten required examples, by stable id.
WANTED = [
    ("generic chicken breast", "usda:sr_legacy:171077"),
    ("banana", "usda:foundation:747997"),
    ("oats / oatmeal", "usda:sr_legacy:169705"),
    ("generic Greek yogurt", "usda:sr_legacy:170890"),
    ("branded Fairlife product", "usda:branded:2032443"),
    ("branded beverage (Coca-Cola)", "usda:branded:2100221"),
    ("corn tortilla", "usda:sr_legacy:171705"),
    ("food with multiple servings", "usda:sr_legacy:747997x"),  # resolved below
    ("food with incomplete micronutrients", "usda:branded:2455001"),
    ("food with a usable barcode", "usda:branded:2455002"),
]


def fetch(con, fid):
    row = con.execute(
        "SELECT id, source, source_ref, name, brand, category, barcode, "
        "base_unit, data_quality, kcal_100, protein_100, carb_100, fat_100, "
        "fiber_100 FROM food WHERE id = ?", (fid,)).fetchone()
    if not row:
        return None
    servings = con.execute(
        "SELECT description, amount, grams, is_default, source "
        "FROM serving WHERE food_id = ? ORDER BY is_default DESC, id", (fid,)
    ).fetchall()
    nutrients = con.execute(
        "SELECT nutrient_id, amount FROM food_nutrient WHERE food_id = ? "
        "ORDER BY nutrient_id", (fid,)).fetchall()
    return row, servings, nutrients


def render(label, row, servings, nutrients) -> str:
    (fid, source, source_ref, name, brand, category, barcode, base_unit,
     quality, kcal, protein, carb, fat, fiber) = row

    out = [f"### {label}", ""]
    out.append(f"- **Taco Tuesday id**: `{fid}`")
    out.append(f"- **Source**: `{source}`  ·  **source ref**: `{source_ref}`")
    out.append(f"- **Display name**: {name}")
    out.append(f"- **Brand**: {brand or '_(none — generic food)_'}")
    out.append(f"- **Category**: {category or '_(none)_'}")
    out.append(f"- **Barcode (GTIN-14)**: "
               f"{'`' + barcode + '`' if barcode else '_(none)_'}")
    out.append(f"- **Base unit**: `{base_unit}` (all amounts per 100 {base_unit})")
    out.append(f"- **Ranking prior**: {quality}")
    out.append("")
    out.append("**Core nutrients** (per 100 g, stored as columns):")
    out.append("")
    out.append("| Nutrient | Amount | Unit |")
    out.append("| --- | ---: | --- |")
    for nid, val in [("energy_kcal", kcal), ("protein", protein),
                     ("carbohydrate", carb), ("fat", fat), ("fiber", fiber)]:
        shown = "—" if val is None else f"{val:g}"
        out.append(f"| {DISPLAY[nid]} | {shown} | {UNITS[nid]} |")
    out.append("")

    out.append("**Servings**:")
    out.append("")
    out.append("| Description | Amount | Grams | Default | Source |")
    out.append("| --- | ---: | ---: | :-: | --- |")
    if not servings:
        out.append("| _(none — grams-only logging)_ | | | | |")
    for desc, amount, grams, is_def, ssrc in servings:
        g = f"{grams:g}" if grams is not None else "**unknown**"
        out.append(f"| {desc} | {amount:g} | {g} | "
                   f"{'yes' if is_def else ''} | `{ssrc}` |")
    out.append("")

    out.append(f"**Extended nutrients** ({len(nutrients)} stored):")
    out.append("")
    if nutrients:
        out.append("| Nutrient | Amount | Unit |")
        out.append("| --- | ---: | --- |")
        for nid, amount in nutrients:
            out.append(f"| {DISPLAY.get(nid, nid)} | {amount:g} | "
                       f"{UNITS.get(nid, '?')} |")
    else:
        out.append("_none recorded_")

    missing = [DISPLAY[n[0]] for n in NUTRIENTS
               if n[0] not in {x[0] for x in nutrients}
               and n[0] not in {"energy_kcal", "protein", "carbohydrate",
                                "fat", "fiber"}]
    if missing:
        out.append("")
        out.append(f"**Absent from this record** ({len(missing)}): "
                   f"{', '.join(missing)}.")
        out.append("")
        out.append("Absent means *not reported by the source*, which is not the "
                   "same as zero. It is stored as a missing row, never as 0.0, "
                   "so daily totals can say \"incomplete\" instead of silently "
                   "under-reporting.")
    return "\n".join(out)


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    foods = build_corpus(branded_count=0)
    db = os.path.join(OUT, "_examples.db")
    build(db, foods, fts="none")
    con = sqlite3.connect(db)

    # The multi-serving example is whichever anchor has the most servings.
    best = con.execute(
        "SELECT food_id, COUNT(*) c FROM serving GROUP BY food_id "
        "ORDER BY c DESC LIMIT 1").fetchone()

    sections = []
    payload = {}
    for label, fid in WANTED:
        if fid.endswith("x"):
            fid = best[0]
            label = f"{label} (most servings: {best[1]})"
        got = fetch(con, fid)
        if not got:
            sections.append(f"### {label}\n\n_Not present in corpus: `{fid}`_")
            continue
        row, servings, nutrients = got
        sections.append(render(label, row, servings, nutrients))
        payload[label] = {
            "id": row[0], "source": row[1], "name": row[3],
            "brand": row[4], "barcode": row[6],
            "core": {"energy_kcal": row[9], "protein": row[10],
                     "carbohydrate": row[11], "fat": row[12], "fiber": row[13]},
            "servings": [{"description": s[0], "amount": s[1], "grams": s[2],
                          "is_default": bool(s[3]), "source": s[4]}
                         for s in servings],
            "extended": {n: a for n, a in nutrients},
        }
    con.close()
    os.remove(db)

    header = (
        "# Normalised data examples\n\n"
        "Generated by `tools/food_catalog_prototype/data_examples.py`.\n\n"
        "Each record below has been through the proposed normalisation: stable "
        "namespaced id, explicit source, core nutrients as columns, extended "
        "nutrients as rows with fixed units, servings with a nullable gram "
        "equivalent, and GTIN-14 barcodes stored as zero-padded strings.\n\n"
        "Nutrition figures are published USDA values carried in `corpus.py`. "
        "They were not extracted from a local copy of FoodData Central — that "
        "download was blocked in the build environment. See the evidence "
        "caveat in `docs/food_nutrient_architecture.md`.\n"
    )
    with open(os.path.join(OUT, "data_examples.md"), "w") as fh:
        fh.write(header + "\n" + "\n\n---\n\n".join(sections) + "\n")
    with open(os.path.join(OUT, "data_examples.json"), "w") as fh:
        json.dump(payload, fh, indent=2)
    print(f"Wrote {os.path.join(OUT, 'data_examples.md')}")
    print(f"Wrote {os.path.join(OUT, 'data_examples.json')}")


if __name__ == "__main__":
    main()
