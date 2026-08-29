"""
Builds the proposed Taco Tuesday food catalogue from an FDC-shaped corpus.

The schema here IS the schema proposed in docs/food_nutrient_architecture.md.
Keeping one definition means the measurements below describe the design that
would actually ship, not an approximation of it.

Design points being validated:
  * core nutrients as columns on `food`, everything else in a narrow
    `food_nutrient` table (Option C in the architecture doc)
  * stable namespaced text IDs (`usda:sr_legacy:171077`)
  * servings with a nullable gram equivalent, so "1 container" of unknown
    weight is representable without inventing a conversion
  * FTS as a separate index over name + brand only
"""

from __future__ import annotations

import json
import os
import sqlite3
import unicodedata

from corpus import SourceFood

# Catalogue schema version — separate from the Hive user-data schema version.
CATALOG_SCHEMA_VERSION = 1

# Ranking prior per source. Lab-analysed generic foods outrank branded labels
# because they are what a user searching "chicken breast" almost always wants.
SOURCE_QUALITY = {
    "usda_foundation": 100,
    "usda_sr_legacy": 90,
    "usda_fndds": 80,
    "usda_branded": 50,
}

SCHEMA = """
PRAGMA journal_mode = OFF;
PRAGMA synchronous = OFF;

CREATE TABLE catalog_meta (
  key   TEXT PRIMARY KEY,
  value TEXT NOT NULL
);

-- Canonical nutrient registry. Units are fixed here and never inferred.
CREATE TABLE nutrient (
  id            TEXT PRIMARY KEY,
  display_name  TEXT NOT NULL,
  unit          TEXT NOT NULL,
  category      TEXT NOT NULL,
  display_order INTEGER NOT NULL,
  default_shown INTEGER NOT NULL,
  fdc_nutrient_ids TEXT
);

CREATE TABLE food (
  id              TEXT PRIMARY KEY,
  source          TEXT NOT NULL,
  source_ref      TEXT NOT NULL,
  name            TEXT NOT NULL,
  search_name     TEXT NOT NULL,
  brand           TEXT,
  category        TEXT,
  barcode         TEXT,
  base_unit       TEXT NOT NULL,
  data_quality    INTEGER NOT NULL,
  archived        INTEGER NOT NULL DEFAULT 0,
  catalog_version TEXT NOT NULL,
  -- Core nutrients per 100 base units, denormalised for logging speed.
  kcal_100    REAL,
  protein_100 REAL,
  carb_100    REAL,
  fat_100     REAL,
  fiber_100   REAL
);

CREATE TABLE serving (
  id          INTEGER PRIMARY KEY,
  food_id     TEXT NOT NULL REFERENCES food(id),
  description TEXT NOT NULL,
  amount      REAL NOT NULL,
  grams       REAL,            -- NULL means "no known gram equivalent"
  is_default  INTEGER NOT NULL DEFAULT 0,
  source      TEXT NOT NULL
);

CREATE TABLE food_nutrient (
  food_id     TEXT NOT NULL,
  nutrient_id TEXT NOT NULL,
  amount      REAL NOT NULL,
  PRIMARY KEY (food_id, nutrient_id)
) WITHOUT ROWID;
"""

INDEXES = """
CREATE INDEX idx_serving_food ON serving(food_id);
CREATE INDEX idx_food_barcode ON food(barcode) WHERE barcode IS NOT NULL;
CREATE INDEX idx_food_source_ref ON food(source, source_ref);
"""


def normalize_search_text(value: str) -> str:
    """
    Fold text for search: strip accents, lowercase, drop punctuation.

    Done at build time so the device never pays for it and so query
    normalisation and index normalisation cannot drift apart.
    """
    decomposed = unicodedata.normalize("NFKD", value)
    stripped = "".join(c for c in decomposed if not unicodedata.combining(c))
    out = []
    for ch in stripped.lower():
        out.append(ch if ch.isalnum() or ch.isspace() else " ")
    return " ".join("".join(out).split())


def normalize_barcode(raw: str | None) -> str | None:
    """
    Store barcodes as zero-padded GTIN-14 strings.

    Integer storage would destroy leading zeros, and a UPC-A and its EAN-13
    equivalent must compare equal, which only works from a common width.
    """
    if not raw:
        return None
    digits = "".join(c for c in raw if c.isdigit())
    if not digits or len(digits) > 14:
        return None
    return digits.zfill(14)


def taco_id(source: str, source_ref: str) -> str:
    """Namespaced, deterministic, stable across catalogue rebuilds."""
    return f"usda:{source.removeprefix('usda_')}:{source_ref}"


NUTRIENTS = [
    # id, display, unit, category, order, default_shown, fdc ids
    ("energy_kcal", "Calories", "kcal", "energy", 10, 1, [1008, 2047, 2048]),
    ("protein", "Protein", "g", "macro", 20, 1, [1003]),
    ("carbohydrate", "Carbohydrates", "g", "macro", 30, 1, [1005, 1050]),
    ("fat", "Total Fat", "g", "macro", 40, 1, [1004]),
    ("fiber", "Fiber", "g", "carb_component", 50, 1, [1079, 2033]),
    ("sugar", "Sugars", "g", "carb_component", 60, 1, [2000, 1063]),
    ("saturated_fat", "Saturated Fat", "g", "lipid", 70, 1, [1258]),
    ("monounsaturated_fat", "Monounsaturated Fat", "g", "lipid", 80, 0, [1292]),
    ("polyunsaturated_fat", "Polyunsaturated Fat", "g", "lipid", 90, 0, [1293]),
    ("trans_fat", "Trans Fat", "g", "lipid", 100, 0, [1257]),
    ("cholesterol", "Cholesterol", "mg", "lipid", 110, 1, [1253]),
    ("sodium", "Sodium", "mg", "mineral", 120, 1, [1093]),
    ("potassium", "Potassium", "mg", "mineral", 130, 1, [1092]),
    ("calcium", "Calcium", "mg", "mineral", 140, 0, [1087]),
    ("iron", "Iron", "mg", "mineral", 150, 0, [1089]),
    ("vitamin_d", "Vitamin D", "ug", "vitamin", 160, 0, [1114]),
    ("vitamin_a_rae", "Vitamin A", "ug", "vitamin", 170, 0, [1106]),
    ("vitamin_c", "Vitamin C", "mg", "vitamin", 180, 0, [1162]),
]


DEFAULT_TOKENIZER = "porter unicode61 remove_diacritics 2"


def build(db_path: str, foods: list[SourceFood], fts: str = "fts5",
          external_content: bool = True, catalog_version: str = "1",
          tokenizer: str = DEFAULT_TOKENIZER) -> None:
    """Create the catalogue database. `fts` is 'fts5', 'fts4' or 'none'."""
    if os.path.exists(db_path):
        os.remove(db_path)
    con = sqlite3.connect(db_path)
    con.executescript(SCHEMA)

    con.executemany(
        "INSERT INTO nutrient VALUES (?,?,?,?,?,?,?)",
        [(n[0], n[1], n[2], n[3], n[4], n[5], json.dumps(n[6]))
         for n in NUTRIENTS],
    )

    food_rows = []
    serving_rows = []
    nutrient_rows = []
    core = {"energy_kcal", "protein", "carbohydrate", "fat", "fiber"}

    for f in foods:
        fid = taco_id(f.source, f.source_ref)
        food_rows.append((
            fid, f.source, f.source_ref, f.name,
            normalize_search_text(f.name + " " + (f.brand or "")),
            f.brand, f.category, normalize_barcode(f.gtin_upc), "g",
            SOURCE_QUALITY[f.source], 0, catalog_version,
            f.kcal, f.protein, f.carb, f.fat, f.fiber,
        ))
        for idx, s in enumerate(f.servings):
            serving_rows.append((
                None, fid, s.description, s.amount, s.grams,
                1 if (s.is_default or idx == 0) else 0, s.source,
            ))
        for nid, amount in f.extended.items():
            if nid in core:
                continue
            nutrient_rows.append((fid, nid, amount))

    con.executemany(
        "INSERT INTO food VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)", food_rows)
    con.executemany(
        "INSERT INTO serving VALUES (?,?,?,?,?,?,?)", serving_rows)
    con.executemany(
        "INSERT INTO food_nutrient VALUES (?,?,?)", nutrient_rows)

    con.executescript(INDEXES)

    if fts == "fts5":
        if external_content:
            con.execute(
                "CREATE VIRTUAL TABLE food_fts USING fts5("
                "search_name, content='food', content_rowid='rowid', "
                f"tokenize='{tokenizer}')")
            con.execute(
                "INSERT INTO food_fts(rowid, search_name) "
                "SELECT rowid, search_name FROM food")
        else:
            con.execute(
                "CREATE VIRTUAL TABLE food_fts USING fts5("
                "search_name, food_id UNINDEXED, "
                f"tokenize='{tokenizer}')")
            con.execute(
                "INSERT INTO food_fts(search_name, food_id) "
                "SELECT search_name, id FROM food")
    elif fts == "fts4":
        con.execute(
            "CREATE VIRTUAL TABLE food_fts USING fts4("
            "search_name, content='food', tokenize=unicode61)")
        con.execute(
            "INSERT INTO food_fts(docid, search_name) "
            "SELECT rowid, search_name FROM food")

    con.executemany(
        "INSERT INTO catalog_meta VALUES (?,?)",
        [
            ("catalog_version", catalog_version),
            ("catalog_schema_version", str(CATALOG_SCHEMA_VERSION)),
            ("fdc_release", "SYNTHETIC-PROTOTYPE"),
            ("built_at", "2026-08-29"),
            ("fts_variant", fts),
            ("fts_tokenizer", tokenizer if fts != "none" else ""),
        ],
    )
    con.commit()
    con.execute("VACUUM")
    con.execute("ANALYZE")
    con.commit()
    con.close()


def table_sizes(db_path: str) -> dict[str, int]:
    """Bytes used per table/index, via dbstat."""
    con = sqlite3.connect(db_path)
    try:
        rows = con.execute(
            "SELECT name, SUM(pgsize) FROM dbstat GROUP BY name "
            "ORDER BY SUM(pgsize) DESC").fetchall()
        return {name: size for name, size in rows}
    except sqlite3.OperationalError:
        return {}
    finally:
        con.close()
