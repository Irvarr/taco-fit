# Food & Nutrient Architecture

The food-data and nutrient decisions for Taco Tuesday v1, with the evidence
behind them. Written in the Phase 2 research phase; **nothing here is
implemented yet**. Phase 4 builds from this document.

Companion prototype: `tools/food_catalog_prototype/` (research tooling, ships
nothing). Raw measurements: `tools/food_catalog_prototype/results/`.

---

## 0. Evidence and its limits

**Read this before trusting any number below.**

The real FoodData Central bulk CSVs could not be downloaded in the environment
this work was done in. Every `usda.gov` host — `fdc.nal.usda.gov`,
`www.ars.usda.gov`, `data.nal.usda.gov`, `api.nal.usda.gov`,
`catalog.data.gov` — is blocked by the network egress proxy, and no reachable
mirror carries the bulk files (the two GitHub FDC mirrors that surface in
search contain only a README).

That leaves three grades of evidence in this document, marked throughout:

| Grade | Meaning |
| --- | --- |
| **Published** | Taken from USDA documentation via web search. Cited. Should be re-confirmed against the primary page when it is reachable. |
| **Measured** | Produced by the prototype, from a corpus with FDC's *shape* but not its contents. Structural conclusions are sound; absolute byte counts are estimates. |
| **Design** | A decision argued from the two above plus the Phase 1 contracts. |

What "measured" is good for: size per row, index overhead, FTS4 vs FTS5
capability, latency at realistic row counts, whether ranking and dedup behave,
whether the domain model survives awkward records. What it is *not* good for:
claiming an exact size for a real bundled FDC catalogue.

**Every size figure must be re-measured against real FDC data as the first task
of Phase 4.** The prototype scripts are written to accept real CSVs when a
network path exists.

> **Correction applied in Phase 3.** The Phase 2 corpus generated nutrient
> density backwards: Foundation Foods averaged 8.94 extended nutrients against
> Branded's 9.98, when lab-analysed foods should carry far more than label
> data. Cause: the extended-nutrient pool holds only 13 members and the scaling
> formula divided by each tier's own upper bound, so Foundation's large divisor
> crushed it below Branded.
>
> Re-measured with realistic per-tier density, the size figures in §4 move by
> **+6.8% (Option A), −10.2% (Option B), −14.0% (Option C)** — Option A was
> understated, B and C overstated. The bundle *ranking* and the Option B
> recommendation are unaffected, and `food_nutrient` remains the largest table
> either way. Treat every megabyte figure below as ±15% until real data is
> imported. Details: `docs/food_architecture_review.md` §5.

---

## 1. Current state (what exists today)

Verified against the repository at commit `45d494f`, not from prior reports.

| Aspect | Today |
| --- | --- |
| Food source | `assets/foods.json` — **40 records** |
| Food model | `lib/models/food.dart` — 7 fields: `id`, `name`, 4 per-100 g macros, `processingLevel` |
| Nutrients | Calories, protein, carbs, fat. **No micronutrients.** |
| Servings | None. Grams only. |
| Brand / barcode / source | None of the three exist |
| Search | `FoodDataLoader.search()` — linear `contains()` over 40 in-memory records |
| Access | Static class, no repository, loaded once at startup |

Phase 1 contracts this design must respect: stable UUID record ids
(`lib/core/ids.dart`), `DiaryDate` vs event timestamps
(`lib/core/diary_date.dart`), the Hive type-id registry
(`lib/database/hive_type_ids.dart`), additive-nullable schema evolution and
never-destructive migrations (`lib/database/schema_migrations.dart`), immutable
`MealEntry` replacement, and the corruption policy in
`docs/persistence_policy.md`.

### A gap the brief did not anticipate

`Food.processingLevel` drives a real, working feature: `lib/utils/food_rating.dart`
colour-codes every food by how processed it is, and `MealEntry` snapshots the
value at log time. **USDA FDC has no equivalent field.** There is no NOVA
classification in Foundation, SR Legacy, FNDDS or Branded data.

So migrating to FDC silently drops a shipped product differentiator. Options,
in rough order of cost: derive a coarse level from FDC category plus branded
status (imprecise but cheap); curate levels for the few hundred most-logged
foods and show "unrated" elsewhere; or drop the feature. This is a product
decision, not a technical one — flagged in §14 as requiring an owner call
before Phase 4.

---

## 2. Recommended architecture

If Phase 4 started tomorrow, it should build this:

A **read-only SQLite catalogue**, generated offline from USDA FDC by a build
script, shipped as a compressed asset, decompressed to app storage on first
run. It holds foods, servings and nutrients. It is disposable: replaced
wholesale on app update, never written to at runtime.

**All user data stays in Hive**, exactly where Phase 1 left it. The catalogue
never holds user content and user data never moves to SQLite.

Foods carry **deterministic namespaced ids** (`usda:sr_legacy:171077`) so a
reference survives a catalogue rebuild. Anything a user *references* — a food
in a Saved Meal, a favourite — also gets a **durable snapshot in Hive**, so the
reference survives even the food's disappearance from a future dataset.

Search is **FTS5 with the porter tokenizer**, over a pre-normalised name field,
with bm25 plus a modest source prior, brand-aware deduplication, and a small
alias list for compound words. Because FTS5 is not reliably present in
Android's system SQLite, the app bundles its own SQLite.

Nutrients come from a **canonical registry with fixed units** — never a bare
`Map<String, double>`. Five core nutrients are columns on `food` for speed;
the rest are rows in a narrow table.

---

## 3. USDA dataset findings

Sizes are **published** (December 2025 release, via
`fdc.nal.usda.gov/download-datasets`):

| Dataset | CSV zipped | CSV unzipped | Ship in v1? |
| --- | ---: | ---: | --- |
| Foundation Foods | 3.4 MB | 29 MB | **Yes, whole** |
| SR Legacy | 6.7 MB | 54 MB | **Yes, whole** |
| FNDDS (Survey) | 200 MB | 1.6 GB | **Yes, foods only** |
| Branded Foods | 427 MB | 2.9 GB | **Curated subset only** |
| Full download | 458 MB | 3.1 GB | No |

Record counts, **published**: SR Legacy holds 7,793 foods; FoodData Central
totals roughly 2.01 million records, of which about 8,262 are lab-analysed
whole foods (Foundation plus SR Legacy). Branded therefore dominates the
corpus by more than 200:1.

**Foundation Foods** — the highest quality tier. Lab-analysed, richly
characterised (40-90 nutrients), with provenance and sampling detail. Small
and slow-growing. Ship all of it, rank it highest.

**SR Legacy** — frozen since April 2018 and no longer updated, but still the
broadest generic coverage available: the "chicken breast, raw" and "rice,
white, long-grain" records users actually search for. Being frozen is an
advantage for reference stability. Ship all of it.

**FNDDS** — survey foods describing *prepared and mixed* dishes ("Oatmeal,
cooked, regular, made with water"), which generic ingredient tables cannot
express. Valuable for real-world logging. The catch: 1.6 GB unzipped is
dominated by ingredient-level decomposition tables that a tracker does not
need. Import the food, nutrient and portion tables and discard the ingredient
breakdown — most of the size disappears with none of the user value.

**Branded Foods** — 2.9 GB and roughly 1.9 million records, with GTIN/UPC and
label servings. Two problems beyond size: nutrient data is label-only (a dozen
values, no real micronutrient panel), and the same product recurs many times
across package sizes, distributors and re-submissions. Bundling it whole is
not viable (§4). Curate.

**Precedence on duplicates**: Foundation > SR Legacy > FNDDS > Branded. When
the same food appears in several tiers, the lab-analysed record wins for
display and ranking.

---

## 4. Bundle strategy comparison

**Measured** by `tools/food_catalog_prototype/bench.py`. Generic tiers are held
constant; the branded tier is the dial. Latency is the median across the 19
benchmark queries, warm cache, Python on a desktop — a mid-range Android device
should be assumed several times slower.

| Option | Foods | Nutrient rows | DB size | Gzipped | Median | Slowest |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| **A** Generic only | 15,611 | 164,005 | 13.3 MB | 2.8 MB | 0.04 ms | 2.5 ms |
| **B** + curated branded | 65,611 | 662,931 | 57.9 MB | 12.8 MB | 2.9 ms | 7.8 ms |
| **C** + large branded | 265,611 | 2,662,411 | 236.8 MB | 52.8 MB | 14.7 ms | 39.7 ms |
| **D** + very large branded | 615,611 | 6,161,844 | 549.8 MB | 122.4 MB | 35.0 ms | 94.3 ms |

Extrapolating D linearly to the full ~1.9 M branded catalogue gives roughly
**1.7 GB installed and ~380 MB compressed** — far past what belongs in a
mobile download, before considering that latency would follow.

Where the size actually goes, at Option B (**measured**):

| Table | Size | Share |
| --- | ---: | ---: |
| `food_nutrient` | 30.1 MB | 52% |
| `food` | 15.2 MB | 26% |
| `serving` | 3.8 MB | 7% |
| indexes | 6.8 MB | 12% |
| `food_fts` | 1.3 MB | 2% |

**The nutrient table dominates, not the search index.** Nutrient breadth per
food is the size lever; search costs almost nothing. That inverts the intuition
this phase started with and it changes what Phase 4 should optimise.

### Recommendation: Option B

Complete generic coverage (Foundation + SR Legacy + FNDDS foods) plus roughly
50,000 curated branded products. About **58 MB installed, ~13 MB added to the
download**, comfortably interactive latency, and full offline logging.

Option A is tempting on size but leaves users unable to log common packaged
food, which is a large share of real logging. Options C and D buy diminishing
coverage — branded data has a long tail of products almost nobody logs — while
multiplying size roughly linearly and latency with it.

Curation for the branded subset should be by category coverage rather than
guesswork: keep the most common categories (dairy, beverages, snacks, cereals,
frozen meals, breads), prefer records with complete label nutrients and a valid
GTIN, and collapse near-duplicates at build time. The exact selection rule
needs real data to tune and is Phase 4 work.

---

## 5. Search architecture

**Technology**: SQLite FTS5 over a `search_name` column that is normalised at
build time (accent-folded, lowercased, punctuation stripped), so the device
never pays for normalisation and query-side and index-side folding cannot
drift apart.

### FTS5 is required, and Android does not reliably provide it

**Published**: FTS5 needs SQLite 3.9+, nominally Android 7.0 (API 24), but
Android's system SQLite is not built with FTS5 across OEM images — the standard
guidance is to bundle your own SQLite if you need it.

**Measured**: FTS4 builds and matches fine, and exposes `matchinfo()`, but
`bm25()` is unavailable — `unable to use function bm25 in the requested
context`. Ranking on FTS4 means implementing relevance by hand on top of
`matchinfo()`.

So: use `sqlite3` + `sqlite3_flutter_libs` (bundles SQLite, guarantees FTS5)
rather than `sqflite` (system SQLite). **Published** cost is about 2.5 MB of
APK. Given search is the core interaction of a food tracker, paying 2.5 MB for
guaranteed, consistent, well-ranked search across every device is worth it.

Index shape, **measured** at 65,611 foods:

| Variant | DB size | Overhead | Median latency |
| --- | ---: | ---: | ---: |
| No FTS | 55.9 MB | — | — |
| FTS5 external-content | 57.9 MB | +2.0 MB (3.5%) | 3.09 ms |
| FTS5 standalone | 63.0 MB | +7.1 MB (12.7%) | 2.99 ms |

External-content FTS5 costs a third of the space for effectively identical
latency. Use it.

### Query construction

Every token required, last token a prefix, so results narrow as the user types:
`chicken AND breast*`. Tokenizer `porter unicode61 remove_diacritics 2`.

**Measured**: the porter stemmer is what makes plural queries work — "eggs"
finds "Egg, whole, raw, fresh" at rank 5 with porter and not at all with plain
`unicode61`. Recommended.

**Measured**: a short curated alias list is what makes compound words work.
"ribeye" never matches "Beef, rib eye steak, ..." — FDC spells it as two
tokens. Expanding `ribeye` → `rib eye` at query time moves it to rank 1. Keep
the list small and curated (`ribeye`, `porkchop`, `eggwhite`, `peanutbutter`,
…); this is not a general speller and should not become one.

### Ranking

```
score = -bm25(food_fts)
      + (data_quality / 100) * 4.0     -- Foundation 100 … Branded 50
      + 6.0  if search_name == query   -- exact
      + 2.5  if search_name starts with query
```

**Measured**: bm25 spread across a result set is narrow (about 1.4 for "greek
yogurt"), so a prior of this magnitude does reorder results without swamping
relevance. Sweeping the prior from 0 to 16 moved targets found from 12/19 to
14/19 — real but modest.

**Rejected — hard source tiering.** Sorting by an explicit tier bucket first and
using bm25 only to break ties performed *worse* (10/19 targets visible versus
13/19): boosting every generic food floods the top with generic records that
merely happen to match. Additive priors beat hard tiers here.

**Rejected — reserving top slots for generic foods.** Two queries instead of
one, guaranteeing the first N slots to lab-analysed foods. **Measured**: no
improvement in target visibility at any catalogue size and slightly *lower*
mean relevance (2.58 vs 3.00 relevant results in the top 10 at zero branded;
5.00 vs 5.32 at 50,000). The complexity buys nothing.

### Deduplication

Collapse branded results keyed on `(brand, first three name words)`.
**Measured**: this removes up to 22 near-duplicates from a single 25-result
page ("coca-cola" 22, "protein shake" 21, "greek yogurt" 20). Without it the
first screen is one product repeated. Generic foods are never deduplicated —
their variants are meaningfully different foods.

**Result limit**: 25 per page. Deeper paging is available but rarely useful.

### Does catalogue size hurt relevance? No.

This was the phase's biggest scare and it turned out to be a measurement
artefact, which is worth recording so Phase 4 does not re-panic.

The first benchmark reported generic chicken breast at rank 203 and ground beef
at 132 among 250,000 branded records, which read as branded noise burying whole
foods. Running the same measurement at **zero** branded records reproduced the
same misses. The real cause: a corpus legitimately holds many equally good
variants of one food, and bm25's length normalisation favours the shorter name.
FDC generic names genuinely are long and repetitive, so the effect is real —
but it is about *which variant wins*, not about whether the user gets chicken
breast.

Measured as "did a food matching the query appear in the top 10", **18 of 19
queries succeed at every catalogue size from 0 to 250,000 branded records**.
Relevance is flat with respect to catalogue size.

Consequence: **the bundle decision rests on size and latency, not relevance.**

A second lesson worth keeping: the first version of this benchmark judged
success by fuzzy name matching, which reported success whenever anything
vaguely similar appeared and hid the burying problem entirely. Ranking is now
measured by stable food id against hand-specified anchors, and a fixture guard
fails loudly when an expected id does not resolve — because a typo'd fixture
and a real relevance bug produce identical output. One such typo did occur and
was briefly misread as a search failure.

---

## 6. Canonical food model

Taco Tuesday's own representation, not a copy of FDC's schema. Every persisted
field justified:

| Field | Type | Why it exists |
| --- | --- | --- |
| `id` | text | Stable Taco Tuesday id (§7). Referenced by Saved Meals, plans, favourites. |
| `source` | text | Which dataset or origin (§ below). Drives ranking and display. |
| `source_ref` | text | The upstream id. Provenance, re-import, remote lookup. |
| `name` | text | Display name. |
| `search_name` | text | Build-time normalised name + brand. Indexed by FTS. |
| `brand` | text? | Null for generic foods. Shown and searched. |
| `category` | text? | Grouping and branded curation. |
| `barcode` | text? | GTIN-14 (§13). Nullable now, scanner later. |
| `base_unit` | text | `g` or `ml`. All amounts are per 100 of this. |
| `data_quality` | int | Ranking prior derived from source. |
| `archived` | int | Soft delete (§8). Hidden from search, still resolvable. |
| `catalog_version` | text | Which catalogue build produced this row. |
| `kcal_100` … `fiber_100` | real? | Five core nutrients as columns (§10). |

Deliberately **not** carried: FDC's sampling metadata, lab methods, footnotes,
derivation codes, publication dates, ingredient decomposition. They are real
fields in FDC and none of them change what the app shows or computes.

### Food source identity

A closed set of stable string constants, never derived from a display label:

```
usda_foundation · usda_sr_legacy · usda_fndds · usda_branded
custom · quick_add · remote_cache
```

Stored as the string, not an enum index, so adding a source never renumbers
existing rows and a value stays readable in an export. Display names live in
the UI layer; `source` is data.

---

## 7. Stable food id strategy

**Deterministic namespaced text ids**: `usda:sr_legacy:171077`,
`usda:branded:2032443`, `custom:<uuid>`, `quickadd:<uuid>`.

The rule that matters: the id is a pure function of `(source, source_ref)`. The
same FDC record always produces the same Taco Tuesday id, on every machine, in
every catalogue build, forever. A rebuild cannot renumber anything.

| Alternative | Why rejected |
| --- | --- |
| Raw FDC integer ids | Works today — `fdc_id` is unique across FDC — but leaves no room for non-USDA sources, custom foods or cached remote foods without a collision risk. Namespacing costs nothing now. |
| UUID generated per catalogue build | **Fatal.** Every rebuild would orphan every Saved Meal and Meal Plan reference. |
| UUID assigned on first use, with a lookup table | Extra indirection and a second thing to keep consistent, for no benefit a deterministic id does not already give. |
| Name-based hash | Names change between releases; the id would change with them. |

Custom foods and Quick Add entries use `Ids.newId()` from Phase 1
(`lib/core/ids.dart`) inside their namespace — they have no upstream reference,
so a UUID is right there.

---

## 8. Reference resilience

The catalogue is **disposable**; user data is not. A Saved Meal must not break
because a food vanished from a newer USDA release.

Two mechanisms:

1. **Deterministic ids** (§7) mean a reference stays valid across rebuilds as
   long as the record still exists upstream.
2. **Reference snapshots in Hive.** When a user first references a food from a
   Saved Meal, Meal Plan or favourite, the app copies enough of it into Hive to
   stand alone: id, name, brand, source, servings, core and extended nutrients,
   catalogue version, captured-at timestamp. The catalogue can then disappear
   entirely without breaking the reference.

Resolution order at read time: live catalogue → Hive snapshot → an explicit
"unavailable" state that still renders the saved name and nutrition. Never a
crash, never a silent zero.

The five required scenarios:

| Scenario | Behaviour |
| --- | --- |
| **A USDA item disappears from a later bundled dataset** | Catalogue lookup returns null; the Hive snapshot resolves it. The Saved Meal renders and logs normally, marked as coming from a saved copy. Nothing is deleted. |
| **A USDA item's nutrition changes** | The catalogue is authoritative for *new* logs, so future logging uses the corrected values. Existing `MealEntry` rows never change — Phase 1's snapshot-at-log-time contract. The Hive reference snapshot is refreshed opportunistically when the food is next resolved. |
| **A user archives or deletes a Custom Food** | Soft delete only (`archived = 1`) whenever it is referenced. Hidden from search, still fully resolvable. A hard delete is offered only for an unreferenced food. |
| **A Saved Meal references an archived Custom Food** | Resolves normally and stays loggable, shown with an "archived" marker so the user understands why it no longer appears in search. |
| **A Meal Plan references a Saved Meal containing an archived food** | Same: the plan resolves, totals compute, logging works. Archival is a visibility state, never a data deletion. |

This follows directly from the Phase 1 corruption policy: the app does not
destroy user data to resolve an inconsistency.

---

## 9. Canonical nutrient registry

Never a bare `Map<String, double>`. Every nutrient is a registry entry with a
fixed canonical unit, and stored amounts are always in that unit.

| Id | Display | Unit | Group | Default shown | FDC source |
| --- | --- | --- | --- | :-: | --- |
| `energy_kcal` | Calories | kcal | energy | ● | 1008 (2047/2048 fallback) |
| `protein` | Protein | g | macro | ● | 1003 |
| `carbohydrate` | Carbohydrates | g | macro | ● | 1005 (1050 fallback) |
| `fat` | Total Fat | g | macro | ● | 1004 |
| `fiber` | Fiber | g | carb component | ● | 1079 (2033 fallback) |
| `sugar` | Sugars | g | carb component | ● | 2000 (1063 fallback) |
| `saturated_fat` | Saturated Fat | g | lipid | ● | 1258 |
| `monounsaturated_fat` | Monounsaturated Fat | g | lipid | ○ | 1292 |
| `polyunsaturated_fat` | Polyunsaturated Fat | g | lipid | ○ | 1293 |
| `trans_fat` | Trans Fat | g | lipid | ○ | 1257 |
| `cholesterol` | Cholesterol | mg | lipid | ● | 1253 |
| `sodium` | Sodium | mg | mineral | ● | 1093 |
| `potassium` | Potassium | mg | mineral | ● | 1092 |
| `calcium` | Calcium | mg | mineral | ○ | 1087 |
| `iron` | Iron | mg | mineral | ○ | 1089 |
| `vitamin_d` | Vitamin D | µg | vitamin | ○ | 1114 |
| `vitamin_a_rae` | Vitamin A | µg RAE | vitamin | ○ | 1106 |
| `vitamin_c` | Vitamin C | mg | vitamin | ○ | 1162 |

18 nutrients: enough depth to be a real tracker, few enough to display without
recreating the wall of numbers larger apps show. `default_shown` drives
progressive disclosure — seven prominent, the rest behind a collapsed section.

### Unit normalisation rules

**Published** and important:

- **Vitamin A must be stored as µg RAE (1106), never IU (1104).** IU → RAE is
  *not* universally convertible: retinol converts at ×0.3, β-carotene at ×0.05.
  The correct factor depends on the food's carotenoid composition, which the
  record does not always state. **Never convert IU to RAE.** If only IU is
  present, store nothing and treat the nutrient as absent for that food.
- **Vitamin D converts safely**: 1 µg = 40 IU exactly, so IU ÷ 40 → µg is a
  valid universal conversion. Foundation Foods already reports µg.
- Milligram nutrients (sodium, potassium, calcium, iron, cholesterol,
  vitamin C) are reported in mg by FDC; store as-is.
- Energy: prefer nutrient 1008 (kcal). Foundation also carries Atwater-specific
  energies (2047/2048) — use only as a fallback, and never mix bases within one
  food.

General rule: **convert only where the conversion is exact and
composition-independent.** Where it is not, record the nutrient as absent
rather than guessing.

### Absent is not zero

A missing nutrient is stored as a missing row, never `0.0`. Branded label data
carries roughly a dozen nutrients against 40-90 for lab-analysed foods, so
treating absent as zero would silently under-report daily totals for anyone
logging packaged food. Day aggregation must be able to say "incomplete" — and
that distinction has to exist in the data model before the Nutrients UI is
built, or it cannot be added honestly later.

---

## 10. Nutrient storage architecture

**Chosen: Option C — five core nutrients as columns on `food`, everything else
as rows in a narrow `food_nutrient` table.**

| Option | Assessment |
| --- | --- |
| A — fully normalised `(food_id, nutrient_id, amount)` | Cleanest and most extensible, but every search result showing calories and protein needs a join or 18 rows fetched per food. The hot path pays for flexibility it does not use. |
| B — wide table, one column per nutrient | Fastest reads, but adding a nutrient becomes a schema migration on the largest table, and branded rows would be mostly NULL across 18 columns. |
| **C — core columns + extended rows** | **Chosen.** Search results and the diary read only `food`, no join. Adding a nutrient is an insert, not a migration. |
| D — JSON blob per food | No indexed nutrient queries, no per-nutrient analytics, and unit semantics collapse back into an untyped map. |

Evidence for C: the five core nutrients are what search results, the diary and
`DayAggregation` read constantly; the other 13 are read only when a food detail
or the Nutrients tab is open. **Measured**: `food_nutrient` is already 52% of
the database at Option B — pulling the core five out of it is also the single
biggest reduction in hot-path row count.

Extending later costs one registry row plus one insert per food. No migration
of the `food` table, which is exactly the property §9's "add nutrients without
repeated schema redesign" requires.

---

## 11. Serving model

```
serving(id, food_id, description, amount, grams?, is_default, source)
```

The critical field is **`grams` being nullable**. It encodes the difference
between a serving the app can convert and one it cannot:

- `("1 cup", 1.0, 240.0)` — convertible. Multiply and log.
- `("1 container", 1.0, NULL)` — a real human serving with no known weight.

**Never invent a gram conversion.** A guessed container weight produces wrong
calories that look authoritative, which is worse than admitting the unknown.

**Measured**: unknown-gram servings are common in branded data — 6,814 of
65,946 servings (10.3%) at Option B, entirely from branded label data.

Fallback behaviour: grams are always valid, because all nutrition is stored per
100 base units. A food with no usable serving is still fully loggable by
weight. Foods with no servings at all get a synthesised 100 g default so the
logging UI always has something to show.

FDC maps in cleanly: `food_portion` rows become servings with known grams
(`source = fdc_portion`); branded `serving_size` + `serving_size_unit` +
`household_serving_fulltext` become a label serving (`source = fdc_label`),
with grams only when the unit is a mass.

### Grocery aggregation (design only, not built)

The model supports the required future cases without change:

- **Known + known**: 170 g yogurt + 1 serving where the serving is 170 g →
  both resolve to grams → aggregate to 340 g.
- **Unknown + known**: 1 container of unknown weight + 200 g → *must not*
  combine. The grocery list keeps them as separate lines ("1 container" and
  "200 g") rather than inventing a total.

Aggregation groups by `(food_id, convertible?)`, sums the convertible side in
grams, and keeps non-convertible servings as discrete counted lines.

---

## 12. SQLite schema

Reproduced from `tools/food_catalog_prototype/build_catalog.py`, which is the
same schema the measurements above were taken against.

```sql
CREATE TABLE catalog_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);

CREATE TABLE nutrient (
  id TEXT PRIMARY KEY, display_name TEXT NOT NULL, unit TEXT NOT NULL,
  category TEXT NOT NULL, display_order INTEGER NOT NULL,
  default_shown INTEGER NOT NULL, fdc_nutrient_ids TEXT);

CREATE TABLE food (
  id TEXT PRIMARY KEY, source TEXT NOT NULL, source_ref TEXT NOT NULL,
  name TEXT NOT NULL, search_name TEXT NOT NULL, brand TEXT, category TEXT,
  barcode TEXT, base_unit TEXT NOT NULL, data_quality INTEGER NOT NULL,
  archived INTEGER NOT NULL DEFAULT 0, catalog_version TEXT NOT NULL,
  kcal_100 REAL, protein_100 REAL, carb_100 REAL, fat_100 REAL, fiber_100 REAL);

CREATE TABLE serving (
  -- NOTE (Phase 3): this integer id is assigned by insertion order and is NOT
  -- stable across catalogue rebuilds. It is a join key inside the catalogue
  -- only. Durable user data must never reference a serving by this id --
  -- store (description, grams) instead. See food_architecture_review.md 17.
  id INTEGER PRIMARY KEY, food_id TEXT NOT NULL REFERENCES food(id),
  description TEXT NOT NULL, amount REAL NOT NULL,
  grams REAL,                       -- NULL = no known gram equivalent
  is_default INTEGER NOT NULL DEFAULT 0, source TEXT NOT NULL);

-- NOTE (Phase 3): measured, switching these TEXT keys to INTEGER surrogates
-- shrinks this table by 59% and the whole catalogue by 31% (57.9 -> 40.0 MB at
-- Option B). Phase 4 should build the INTEGER form; the stable public id stays
-- on `food`, so the ID contract is unaffected. See review 16.
CREATE TABLE food_nutrient (
  food_id TEXT NOT NULL, nutrient_id TEXT NOT NULL, amount REAL NOT NULL,
  PRIMARY KEY (food_id, nutrient_id)) WITHOUT ROWID;

CREATE INDEX idx_serving_food     ON serving(food_id);
CREATE INDEX idx_food_barcode     ON food(barcode) WHERE barcode IS NOT NULL;
CREATE INDEX idx_food_source_ref  ON food(source, source_ref);

CREATE VIRTUAL TABLE food_fts USING fts5(
  search_name, content='food', content_rowid='rowid',
  tokenize='porter unicode61 remove_diacritics 2');
```

`food_nutrient` is `WITHOUT ROWID` — it is a pure composite-key lookup table and
this removes a redundant rowid index from the largest table in the database.

---

## 13. Barcode readiness

Add `barcode` to the food model **now**, nullable, even though scanning is
post-v1. Adding a column later to the largest table for a field the importer
already has is pointless work.

Normalisation rules, implemented and exercised in the prototype:

- Store as **text, never an integer** — integer storage destroys leading zeros,
  and `0049000050103` and `49000050103` must not become different products.
- Zero-pad everything to **GTIN-14**. A UPC-A (12 digits) and its EAN-13 form
  are the same product and must compare equal, which only works from a common
  width.
- Strip non-digits; reject anything longer than 14 digits rather than
  truncating.
- Index partially (`WHERE barcode IS NOT NULL`) — **measured**: only branded
  foods carry one, so a full index would be mostly empty.

**Published**: USDA Branded Foods supplies `gtin_upc` alongside
`serving_size`, `serving_size_unit` and `household_serving_fulltext`, so v1's
importer can populate this from day one.

> **Gap found in Phase 3.** This section treats a barcode as if it identified
> one catalogue record. It does not: several FDC records legitimately share a
> GTIN as labels are resubmitted over time, and a reproduction showed three
> records on one GTIN spanning 50-52 kcal with no deterministic winner.
> Catalogue-record identity and commercial-product identity are different
> things and v1 needs both. See `docs/food_architecture_review.md` §9.

---

## 14. Storage boundary

| SQLite (catalogue) | Hive (user data) |
| --- | --- |
| Foods, servings, nutrients | Diary entries (`MealEntry`) |
| Nutrient registry | Goals, profile, local profile id |
| Search index | Favourites, custom foods, Quick Add |
| Catalogue metadata | Saved meals, meal plans, grocery lists |
| | Weight, body fat, activity |
| | XP, streaks, achievements, consistency |
| | Preferences, reassessment metadata |
| | **Food reference snapshots** (§8) |

The dividing line is ownership, not size: SQLite holds **replaceable reference
data the app ships**; Hive holds **irreplaceable data the user created**.

Two consequences worth stating plainly. The catalogue can be deleted and
rebuilt at any time with zero user-visible data loss — which is what makes
wholesale replacement on app update safe. And **no existing Hive data moves to
SQLite**, because moving working, tested, migration-safe user data for
architectural symmetry would risk exactly what Phase 1 was built to prevent.

Custom foods stay in **Hive**, not SQLite, despite being food-shaped: they are
user-created and irreplaceable. Search unions catalogue results with a
much smaller in-memory scan of custom foods — a user has tens of these, not
thousands, so the cost is negligible and the durability guarantee is worth
more.

---

## 15. Catalogue versioning and updates

`catalog_meta` carries `catalog_version`, `catalog_schema_version`,
`fdc_release` (the upstream release the build came from) and `built_at`.

**v1 policy: replace the catalogue wholesale on app update.** The bundled asset
is regenerated by the build script against a newer FDC release and shipped as a
normal app release. On launch, if the bundled catalogue version differs from
the installed one, decompress and swap.

This is safe precisely because of §8 and §14: the catalogue owns no user data,
and anything referenced has a Hive snapshot. Wholesale replacement cannot lose
anything.

**Deliberately not built for v1: over-the-air catalogue updates.** They need
hosting, versioned deltas, download resumption, integrity verification and a
rollback path — real infrastructure with real failure modes — to solve a
problem app releases already solve. Revisit only if food data proves to go stale
faster than the release cadence.

`catalog_schema_version` is separate from the Hive schema version in
`lib/database/schema_migrations.dart`. They evolve independently and must never
be conflated.

---

## 16. Future remote lookup (seam only)

Not built, not needed for v1 — the local catalogue covers offline logging,
which is the requirement. But the seam should exist so adding it later is not a
redesign:

- All food access goes through a **`FoodRepository` interface** from the start,
  mirroring the Phase 1 repository boundary. A remote-backed implementation
  slots in behind the same interface.
- Resolution order is **local catalogue → custom foods → cached remote → remote
  lookup**, so remote is always the last resort and the app stays fully usable
  offline.
- Remote results are **cached into Hive** under source `remote_cache` with the
  same `usda:*` deterministic id, so a food found remotely today is a normal
  offline food tomorrow.
- **No USDA API key ships in the app.** A key in an APK is a published key.
  When remote lookup arrives it goes app → Taco Tuesday backend → FDC, with the
  key server-side. That backend does not exist and this phase does not create
  one.
- No Firebase, no backend, no API client is added now. The seam is an interface
  and a resolution order, nothing more.

---

## 17. `MealEntry` snapshot evolution (design only)

Phase 1 made `MealEntry` an immutable snapshot with additive-nullable schema
evolution. Extending it for the richer catalogue follows those rules exactly.

Fields a production `MealEntry` should eventually snapshot at log time:

| Field | Why |
| --- | --- |
| `foodId`, `foodSource` | Which catalogue record this came from; enables re-log and "view food". |
| `foodName`, `brand` | Display without a catalogue lookup; survives the food disappearing. |
| `servingDescription`, `servingAmount`, `servingGrams` | Show "1 cup (240 g)" as logged, not re-derived. |
| `grams` | Already present. The canonical quantity. |
| Core nutrients | Already present. |
| `nutrients` map (canonical ids → amounts) | Extended nutrients as logged, in registry units. |
| `catalogVersion` | Which catalogue produced these numbers; makes a past entry explainable. |
| `loggedAt`, `updatedAt`, `diaryDateIso` | Already present, Phase 1 contract. |

**Migration**: every new field is nullable or defaulted, added at the next
unused `@HiveField` index, with `HiveTypeIds.mealEntry` unchanged. Old rows
decode with nulls exactly as the Phase 1 `diaryDateIso` addition already
demonstrated, and the same round-trip and old-shape tests apply. No data
rewrite is required; a backfill migration can populate `foodSource` from
`foodId` if it is ever worth doing.

Existing entries **must not** be recomputed against the new catalogue. A logged
meal is a historical fact.

---

## 18. Licensing and attribution

**Status: substantially favourable, but not verified against a primary source
in this environment — treat as pending confirmation.**

The USDA hosts are proxy-blocked here, so the licensing text below was gathered
through web search rather than read from `fdc.nal.usda.gov` directly. What the
search results consistently report:

- FoodData Central data are **in the public domain and not copyrighted**;
  no permission is needed for use, and the data are published under
  **CC0 1.0 Universal**.
- **Redistribution is permitted**, including combining with other sources —
  which covers bundling a curated, derived subset inside an app.
- **Commercial use is not restricted.**
- USDA **requests** (does not require) that FoodData Central be cited as the
  source. Suggested citation: *U.S. Department of Agriculture, Agricultural
  Research Service. FoodData Central, 2019. https://fdc.nal.usda.gov*.

Two independent third-party FDC mirrors restate the same terms verbatim, which
is corroboration but not primary evidence.

**Before Phase 4 ships a bundled dataset, someone with network access must
confirm this against `fdc.nal.usda.gov` directly.** Do not treat this section
as a legal conclusion. What to check: the current terms text, whether the CC0
designation still applies to every dataset (Branded Foods is manufacturer-
submitted and is the most likely to carry different terms), and the current
preferred citation.

Regardless of outcome, **attribute FoodData Central in-app** — an About screen
line naming USDA FoodData Central and the dataset release. It is requested,
it is cheap, and it is good practice.

**Open Food Facts is not part of this architecture.** USDA Branded Foods covers
branded products with GTINs, so there is no product-critical gap for it to
fill. It remains a possible future supplemental source, and if it is ever
considered it carries **separate ODbL share-alike obligations** that need real
legal review for a closed-source commercial app — a materially different
question from USDA's public-domain terms.

---

## 19. Decisions

| Decision | Options considered | Recommendation | Evidence | Main tradeoff | Confidence |
| --- | --- | --- | --- | --- | --- |
| USDA dataset combination | All four; generic only; generic + curated branded | Foundation + SR Legacy + FNDDS foods + **curated** Branded | Published sizes; branded is 2.9 GB / ~1.9 M records | Loses long-tail branded products | **High** |
| Dataset precedence | Various | Foundation > SR Legacy > FNDDS > Branded | Lab-analysed data is richer and is what generic queries want | FNDDS prepared dishes rank below SR variants | **High** |
| Local DB technology | SQLite; Hive for catalogue; embedded search engine | **SQLite** | 58 MB / sub-10 ms at Option B | None significant | **High** |
| Flutter SQLite package | `sqflite` (system); `sqlite3` + `sqlite3_flutter_libs` (bundled) | **Bundled** `sqlite3_flutter_libs` | Android system SQLite lacks FTS5; FTS4 has no `bm25()` (measured) | ~2.5 MB APK | **Medium-High** — verify APK delta and FTS5 build flags on a real device |
| Bundle strategy | A / B / C / D | **B — generic + ~50 k curated branded** | 57.9 MB, 12.8 MB gz, 2.9 ms median vs 236.8 MB / 14.7 ms for C | Long-tail branded needs remote lookup later | **Medium-High** — record counts need real-data confirmation |
| Bundling mechanism | Compressed asset → copy on first run; read from asset | **Compressed asset, decompress on first run** | Android assets are not openable as DB files in place | First-run cost; brief double storage | **High** |
| Search index | FTS5 external-content; FTS5 standalone; FTS4; LIKE | **FTS5 external-content** | +2.0 MB (3.5%) vs +7.1 MB standalone, same latency | Requires bundled SQLite | **High** |
| Tokenizer | `unicode61`; `porter unicode61` | **`porter unicode61 remove_diacritics 2`** | Porter fixes "eggs" → "Egg, whole…" (rank 5 vs no match) | Occasional over-stemming | **Medium-High** |
| Ranking | bm25 only; bm25 + additive prior; hard tiers; reserved slots | **bm25 + additive source prior + exact/prefix boosts** | Hard tiers 10/19 vs additive 13/19; reserved slots no gain, lower mean relevance | Needs retuning on real data | **Medium** |
| Deduplication | None; brand+name-prefix key | **Collapse branded on (brand, first 3 words)** | Removes up to 22 duplicates from a 25-result page | May merge genuinely different variants | **Medium** |
| Food id strategy | Raw FDC ids; per-build UUIDs; UUID + lookup; **deterministic namespaced** | **`usda:<dataset>:<fdc_id>`** | Only option surviving a catalogue rebuild without orphaning references | Slightly larger keys than integers | **High** |
| Food source representation | Enum index; display string; stable string constant | **Stable string constant** | Renumbering-proof, readable in exports | Marginally larger | **High** |
| Nutrient registry | Ad-hoc map; registry with fixed units | **Registry, 18 launch nutrients, fixed units** | Vitamin A IU→RAE is not universally convertible | 18 is a judgement call | **High** on shape, **Medium** on the exact list |
| Nutrient storage shape | A normalised; B wide; **C core+extended**; D JSON | **C** | `food_nutrient` is 52% of DB; core five are the hot path | Two places nutrients live | **High** |
| Serving model | grams only; required gram equivalent; **nullable grams** | **Nullable grams + explicit source** | 10.3% of servings have no known weight | UI must handle unconvertible servings | **High** |
| Reference resilience | Ids only; ids + Hive snapshots; keep old catalogues | **Ids + Hive reference snapshots** | Catalogue is replaced wholesale; references must outlive it | Small duplication of referenced foods | **High** |
| Catalogue versioning | Wholesale replace on release; OTA delta updates | **Wholesale replace, no OTA in v1** | Catalogue owns no user data, so replacement is lossless | Data freshness tied to release cadence | **High** |
| SQLite vs Hive boundary | Catalogue in SQLite / user data in Hive; all SQLite | **Split by ownership** | Phase 1 user-data guarantees are tested and working | Two storage engines | **High** |
| Custom foods location | SQLite with catalogue; **Hive** | **Hive** | User-created and irreplaceable; catalogue is disposable | Search must union two sources | **Medium-High** |
| Barcode field | Add now (nullable); add later | **Add now, GTIN-14 text** | Importer already has `gtin_upc`; adding later means migrating the largest table | An unused column until scanning ships | **High** |
| Remote lookup | Build now; interface seam only; nothing | **Interface seam only** | Local catalogue satisfies v1 offline logging | Long-tail branded unavailable until later | **High** |

---

## 20. Risks and unknowns

### Must resolve before Phase 4

- **Every size and count in this document is from a synthetic corpus.** Import
  real FDC data and re-measure before committing to Option B's numbers.
- **USDA licensing needs primary-source confirmation** (§18), especially for
  manufacturer-submitted Branded data.
- **`processingLevel` has no USDA equivalent** (§1). A shipped feature depends
  on it. Product owner must decide: derive, curate, or drop.
- **Branded curation rule is undefined.** "About 50,000 curated" is a target,
  not a method. Needs real data to design and validate.
- **Verify `sqlite3_flutter_libs` on a real Android device**: that FTS5 and the
  porter tokenizer are compiled in, and the true APK size delta.

### Must resolve before Phase 5

- **Ranking weights need retuning on real data.** The current constants come
  from a synthetic corpus; treat them as a starting point, not a result.
- **First-run decompression cost is unmeasured** on a real device — a ~58 MB
  decompress-and-copy needs a progress state and a failure path consistent with
  Phase 1's startup contract.
- **Nutrient completeness per tier is assumed, not observed.** The "absent is
  not zero" UI depends on knowing how sparse branded data really is.

### Cheap improvements later

- Alias list will need extending as real queries arrive.
- Category-filtered and brand-filtered search.
- Popularity-based ranking once logging history exists — a far better signal
  than the static source prior.

### Acceptable debt

- Two storage engines. Justified by the ownership split (§14).
- Core nutrients duplicated between columns and the registry concept.
- Search unions catalogue and custom foods separately.

### Post-launch

- OTA catalogue updates; barcode scanning; remote lookup and its backend;
  Open Food Facts as a supplemental source (with its own licensing review).

---

## 21. Data examples

Ten normalised records — including a food with multiple servings, one with
incomplete micronutrients, one with an unconvertible serving, and one with a
GTIN — are generated at
`tools/food_catalog_prototype/results/data_examples.md` by `data_examples.py`.

They exist to run the model over awkward records rather than a tidy imaginary
schema. Nutrition values are published USDA figures carried in `corpus.py`,
not extracted from a local FDC copy.
