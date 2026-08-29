# Food Architecture Review (Phase 3)

A critical review of the Phase 1 foundation and the Phase 2 food/nutrient
architecture, before production code depends on either.

Verdict: **PASS WITH REQUIRED PHASE 4 CONDITIONS.** The architecture is sound.
Four defects were found that must be fixed *in* Phase 4, not before it, plus
one product decision that must be made by a person.

Reviewed at commit `f01e971`. Companion documents:
`docs/food_nutrient_architecture.md` (the design under review, corrected in
place where this review proved it wrong), `docs/persistence_policy.md` (the
Phase 1 contracts).

---

## 1. What survives review unchanged

These decisions were attacked and held. Phase 4 should build them as specified.

- **Read-only SQLite catalogue, user data stays in Hive.** The ownership split
  is the strongest idea in the design. It makes the catalogue disposable, which
  is what makes wholesale replacement safe, which is what removes the need for
  OTA update infrastructure in v1. Three hard problems collapse into one easy
  one.
- **Deterministic namespaced food ids** (`usda:sr_legacy:171077`). The id is a
  pure function of `(source, source_ref)`, so a rebuild cannot renumber
  anything. The rejected alternatives were rejected for the right reasons; a
  per-build UUID really would orphan every Saved Meal.
- **Core nutrients as columns, extended as narrow rows.** Confirmed below, with
  one change to *which* nutrients are core.
- **Nullable `serving.grams`.** Representing "1 container of unknown weight"
  honestly, rather than inventing a conversion, is correct and is what makes
  future grocery aggregation possible without a redesign.
- **Nutrient registry with fixed units, and the Vitamin A rule.** Refusing the
  IU→RAE conversion because it is composition-dependent is exactly right and is
  the kind of thing that is very expensive to discover after shipping.
- **FTS5 over FTS4, with bundled SQLite.** Re-examined below; the conclusion
  holds and the reasoning is stronger than Phase 2 stated.
- **Absent ≠ zero.** Correct, and now given concrete aggregation semantics
  (§14).

---

## 2. Findings by severity

No P0. Nothing blocks Phase 4 from starting.

| ID | Sev | Finding |
| --- | --- | --- |
| R1 | **P1** | Serving integer ids are not stable across catalogue rebuilds; durable references to them would silently repoint to a different food's serving. |
| R2 | **P1** | No commercial-product identity. Several FDC records share one GTIN; barcode lookup and dedup have no deterministic winner. |
| R3 | **P1** | Branded curation is a target (`~50k`), not an algorithm. Not reproducible across releases as specified. |
| R4 | **P1** | Phase 2's nutrient-density model was inverted, so every megabyte figure is ±15%. Corrected in the Phase 2 doc; real-data re-measurement still required. |
| R5 | **P1** | Missing-nutrient aggregation semantics were asserted but never defined. Needs deciding before micronutrients ship. |
| R6 | **P2** | `food_nutrient` TEXT keys waste 59% of the largest table (31% of the whole catalogue). |
| R7 | **P2** | `fiber` does not belong in the core five. |
| R8 | **P2** | First-run decompression has no progress or failure UI; the current splash is a bare spinner. |
| R9 | **P2** | Porter stemming mangles brand tokens (`fairlife` → `fairlif`). Harmless today, worth understanding. |
| R10 | **P3** | Barcode normalisation zero-pads implausibly short codes instead of rejecting them. |
| R11 | **P3** | `MealEntry.copyWith` cannot clear a nullable field. |
| — | **Product** | `processingLevel` has no USDA equivalent. Needs an owner decision. |

---

## 3. Phase 1 compatibility

No conflicts found. Specifically checked:

**Immutable `MealEntry`.** The food architecture strengthens it rather than
straining it. A logged entry snapshots values at log time and never re-reads
the catalogue, so a catalogue swap cannot retroactively change history. The
extension path is clean: next free `@HiveField` index is **13**, the type id
stays `0`, and every new field is nullable per the Phase 1 rule.

**No second identity system.** Catalogue ids (`usda:*`, deterministic) and user
record ids (`Ids.newId()`, UUID) look like two systems but are not: they occupy
disjoint namespaces and answer different questions — "which catalogue record"
versus "which thing the user created". Custom foods sensibly use
`custom:<uuid>`, bridging both conventions without ambiguity.

**Ownership separation holds.** No user data moves to SQLite. The catalogue
contains nothing irreplaceable.

**Bootstrap.** The catalogue slots in as a fifth `BootstrapStage`. It must be
**degraded, not fatal** — like `foodData` today — because the diary, history
and goals all work without it. See R8 for the one gap.

**Export/restore.** Works, *because* of the reference-snapshot design. Restoring
onto a device whose catalogue lacks a referenced food still renders the food
from its Hive snapshot.

---

## 4. Evidence: structurally reliable vs needs re-measurement

The single most important thing this review can do is stop estimates becoming
production assumptions.

| Finding | Evidence | Confidence | Re-measure? | When |
| --- | --- | --- | --- | --- |
| FTS4 has no `bm25()` | Measured, real SQLite | High | No | — |
| Android system SQLite lacks reliable FTS5 | Published | High | Verify on device | Phase 4 |
| External-content FTS5 costs ~⅓ of standalone | Measured | High | No | — |
| Deterministic ids survive rebuild | Measured, logic | High | No | — |
| Serving integer ids do **not** survive rebuild | Measured (§17) | High | No | — |
| Porter fixes plural queries | Measured | High | No | — |
| Aliases fix compound words | Measured | High | No | — |
| Dedup removes up to 22 duplicates per page | Measured, synthetic | Medium | Yes — real duplicate rates | Phase 4 |
| Relevance is flat with catalogue size | Measured, synthetic | Medium | Yes — real names | Phase 4 |
| INTEGER keys save 31% of catalogue | Measured | High | Confirm at real scale | Phase 4 |
| **Absolute DB sizes (13/58/237/550 MB)** | Measured, synthetic, **±15%** | **Low-Medium** | **Yes** | **Phase 4, first task** |
| **Nutrient rows per food** | Synthetic, **was inverted** | **Low** | **Yes** | **Phase 4, first task** |
| Search latency figures | Measured, desktop Python | Low for absolutes | Yes — on device | Phase 4 |
| GTIN coverage / serving sparsity | Synthetic | Low | Yes | Phase 4 |
| Branded duplicate rate | Synthetic by construction | Low | Yes | Phase 4 |
| USDA file sizes, SR Legacy = 7,793 | Published | Medium-High | Confirm | Phase 4 |
| USDA licensing (public domain / CC0) | Published, **not primary** | Medium | **Yes — legal** | Before shipping data |

**Safe to implement before real data**: schema shape, id strategy, source
constants, nutrient registry and units, serving semantics, reference-snapshot
policy, storage boundary, FTS5 choice, catalogue versioning.

**Must stay configurable until measured**: branded record count and curation
thresholds, ranking weights, dedup key aggressiveness, result limits, and
whether FNDDS is included.

---

## 5. R4 — the nutrient density defect

`corpus.py` declared Foundation at 40-90 nutrients and Branded at 8-14, but
generated **Foundation 8.94, Branded 9.98** — inverted. The extended pool holds
only 13 entries and the scaling formula divided by each tier's own upper bound,
so the tier with the largest declared range was compressed the hardest.

A mitigating fact keeps this from being fatal: Taco Tuesday's registry only
stores **18 nutrients** (5 core + 13 extended), so no food can ever hold 40-90
of them regardless of what FDC provides. The real question is how many of the
*13 extended registry nutrients* each tier populates — lab foods nearly all of
them, branded label data roughly 5-9.

Re-measured with realistic density:

| Bundle | Phase 2 | Corrected | Delta |
| --- | ---: | ---: | ---: |
| A generic only | 13.25 MB | 14.15 MB | **+6.8%** |
| B + curated branded | 57.85 MB | 51.96 MB | **−10.2%** |
| C + large branded | 236.75 MB | 203.56 MB | **−14.0%** |

Bundle ranking, the Option B recommendation, and "`food_nutrient` is the
largest table" all survive. Only the absolute megabytes move, and Option B gets
*better*. The Phase 2 document has been corrected in place.

---

## 6. USDA dataset verdict

| Dataset | Verdict | Change from Phase 2 |
| --- | --- | --- |
| Foundation Foods | **Ship whole** | None |
| SR Legacy | **Ship whole** | None |
| FNDDS | **Ship foods only — but behind a flag** | Tightened |
| Branded | **Ship curated subset** | Curation rule now defined (§8) |

**Foundation + SR Legacy duplication is not a real problem.** They overlap, but
the precedence rule (Foundation wins) plus name-based dedup handles it, and SR
Legacy's breadth is worth the overlap. Do not attempt to reconcile them into
one record — they are separately sourced measurements and merging would
fabricate a food that USDA never published.

**FNDDS earns its place but should be provably optional.** Prepared-dish
records ("Oatmeal, cooked, regular, made with water") are things users log and
that ingredient tables cannot express. But its value is asserted, not measured,
and it is the least certain inclusion. Phase 4 should make FNDDS inclusion a
build-pipeline flag so it can be dropped on evidence without a redesign.

**Branded is necessary at launch.** Packaged food is a large share of real
logging, and an app that cannot log a branded yogurt is not a credible daily
tracker. The question was never whether, only how much.

**Source should affect ranking** — confirmed, modestly. Phase 2 measured that a
hard tier is worse than an additive prior, and that stands.

---

## 7. Real-vs-synthetic: what Phase 2 got wrong

Beyond R4, three things were overstated:

1. **Latency figures were desktop Python.** Phase 2 said "assume mobile is
   several times slower", which is a guess wearing a number's clothes. The
   *relative* scaling (linear in row count) is trustworthy; the absolute
   milliseconds are not, and a cold page cache on a mid-range phone is a
   materially different situation. Re-measure on device.

2. **"18/19 queries succeed" is a property of the synthetic corpus.** The
   finding that relevance does not degrade with catalogue size is structurally
   believable, but the corpus was generated with names that make it easy —
   branded filler used a small vocabulary of product words. Real FDC branded
   names are far messier. Re-run against real data before trusting the ranking
   weights.

3. **Dedup effectiveness is circular.** The corpus was built to cluster
   duplicates, then dedup was measured removing them. That validates the
   mechanism, not the parameters. Real duplicate rates are unknown.

To Phase 2's credit, it labelled the synthetic limitation prominently and
caught its own worst error — the "generic foods buried at rank 203" scare that
turned out to be a metric artefact. That correction was sound and the
methodology fix (ID-based ranking plus a fixture guard) was the right response.

---

## 8. R3 — branded curation, made deterministic

"~50,000 curated" is not a specification. A build six months later must produce
a defensible set without human intervention. Proposed pipeline, applied in
order to `branded_food` joined to `food`:

**Stage 1 — hard eligibility filters (drop, no scoring):**

1. `market_country` is United States.
2. Not marked discontinued; if `discontinued_date` exists and is in the past,
   drop.
3. `gtin_upc` present and normalises to a valid GTIN-14.
4. Energy present and plausible: `0 ≤ kcal_100g ≤ 900`.
5. All three macros present and non-negative.
6. Macro sanity: `protein*4 + carb*4 + fat*9` within ±30% of stated energy, or
   energy is 0 with all macros 0 (valid for water, diet soda).
7. A usable serving: `serving_size` > 0 with a mass unit, **or** a
   `household_serving_fulltext` string.
8. `brand_owner` or `brand_name` non-empty.
9. Name quality: ≥ 3 characters, contains a letter, not pure SKU noise
   (reject names that are ≥ 80% digits/punctuation).
10. `branded_food_category` non-empty.

**Stage 2 — collapse to one record per product identity:**

Group by normalised GTIN-14. Within a group keep exactly one record, chosen by:
most recent `available_date`, then most recent `modified_date`, then most
recent `publication_date`, then highest nutrient count, then lowest `fdc_id` as
a deterministic tiebreak. This directly resolves R2 and is the mechanism that
makes barcode lookup single-valued.

Then group the survivors by `(brand_owner_normalised, name_normalised)` where
`name_normalised` strips package-size tokens, and keep the highest-scoring one.

**Stage 3 — score and take per category:**

```
score = 3 * nutrient_completeness      (fraction of the 13 extended present)
      + 2 * has_mass_serving
      + 1 * name_quality
      + 1 * recency (available_date within 24 months)
```

Allocate a **quota per `branded_food_category`** proportional to
`sqrt(category_size)` rather than taking a global top-N. A global cut would
hand almost the whole budget to whichever category submits most aggressively;
the square root keeps large categories dominant while guaranteeing small ones
survive.

**Stage 4 — cap.** Take the quota per category up to the configured total.

**Answering "what changes six months later":** a product **stays** if it still
passes Stage 1 and still wins its GTIN group and category quota; it **enters**
if it newly passes and outscores the previous marginal member; it **leaves** if
it is discontinued, loses required fields, or is displaced. Because ids are
deterministic, a product that leaves and later returns gets its original id
back — and anything a user referenced meanwhile survives via its Hive snapshot
regardless.

**On the target number**: `50_000` should be a *pipeline parameter*, not a
constant in the design. Phase 4 should generate at several caps (25k / 50k /
100k) against real data and choose on measured size, latency and category
coverage. The Phase 2 figure is a starting point, not a result.

---

## 9. R2 — catalogue identity vs product identity

Phase 2 stores a GTIN column but treats a barcode as if it identified one
record. Reproduced: three FDC records sharing GTIN `00811620021401`, spanning
50-52 kcal, with no rule to pick between them.

**Both concepts are needed, and they are different:**

- **Catalogue record identity** — `usda:branded:2032443`. Immutable, what
  references point at, what a diary entry snapshots.
- **Commercial product identity** — the normalised GTIN-14. What a barcode scan
  resolves, what dedup groups on, what "newer version of the same product"
  means.

**Never use the barcode as the record id.** It is not unique across records, it
is absent for every generic food, and it can be corrected upstream.

**Decision: collapse at import time, not at runtime.** Stage 2 above reduces
each GTIN to exactly one catalogue record, so at runtime `barcode` is unique by
construction and a scan is a single indexed lookup. This is much better than
runtime disambiguation: it is deterministic, testable in the build pipeline,
and costs the device nothing.

Add a `superseded_by` column (nullable, references `food.id`) so a record that
lost its GTIN group can still be *resolved* by an old reference while being
excluded from search. A Favorite pointing at the losing record then transparently
follows the pointer to the current one, and nothing 404s.

---

## 10. R1 — serving id instability

Demonstrated directly. Two catalogue builds, the second with one food withdrawn
upstream (ordinary FDC churn):

```
build 1:  serving id=1 -> usda:sr_legacy:A  "1 cup"  240.0 g
build 2:  serving id=1 -> usda:sr_legacy:B  "1 cup"  240.0 g
```

`serving.id` is `INTEGER PRIMARY KEY` assigned by insertion order. It is not an
identifier, it is a row number. A Saved Meal storing "serving id 1" would, after
a catalogue update, silently resolve to a different food's serving — wrong
grams, wrong calories, no error, no way for the user to notice.

**Decision: durable references never store a serving id.** They store
`(description, amount, grams)` directly — the same snapshot philosophy already
used for `MealEntry`. The integer id remains a join key *inside* the catalogue
only, and Phase 4 must document it as such at the schema.

This also answers "what if a food's preferred serving changes in a later
catalogue": nothing breaks, because the reference carries its own copy. New
logging picks up the new default; existing references keep what they captured.

---

## 11. Reference resilience — pressure test

All nine required scenarios, against catalogue → Hive snapshot → unavailable:

| # | Scenario | Behaviour |
| --- | --- | --- |
| 1 | USDA record stays, nutrition changes | New logs use new values. Existing `MealEntry` rows unchanged (Phase 1 contract). Saved Meal recomputes at log time — intended: the user wants current data. Snapshot refreshed opportunistically. |
| 2 | USDA record disappears next bundle | Catalogue miss → Hive snapshot resolves. Saved Meal renders and logs, marked as a saved copy. |
| 3 | Superseded by newer record, same GTIN | Import collapses to one record (§9). Old id resolves via `superseded_by` and follows to the current record. |
| 4 | Favourite on the old record | Same as 3. Favourite stores the id only, plus a snapshot for display; it renders either way. |
| 5 | Saved Meal references old record | Same resolution chain. Quantities are the user's, never re-derived. |
| 6 | Meal Plan references that Saved Meal | Resolves transitively; plan totals compute; logging works. |
| 7 | Custom Food archived | Soft delete. Hidden from search, fully resolvable, marked archived. |
| 8 | Custom Food referenced by several Saved Meals | Archival is per-food, not per-reference; all of them keep working. Hard delete offered only when unreferenced. |
| 9 | Restore onto an app whose catalogue lacks the food | The snapshot travels with the export, so the food renders with correct name, brand and nutrition. |

**No scenario silently drops items, retroactively changes history, or makes a
Favourite unrenderable.** The design holds.

**Minimum snapshot fields** — deliberately not the whole record: `foodId`,
`source`, `name`, `brand`, `baseUnit`, the five core nutrients, the extended
nutrient map, the serving list (`description`, `amount`, `grams`),
`catalogVersion`, `capturedAt`. That is enough to render, scale and log without
the catalogue. Excluded: category, search text, quality prior, barcode — all
either re-derivable or irrelevant offline.

Snapshots are stored **once per referenced food**, keyed by food id, not copied
into every reference. A food used by five Saved Meals has one snapshot.

---

## 12. R6/R7 — nutrient storage, corrected

**Option C confirmed** (core columns + extended rows), with two changes.

**R6 — use INTEGER surrogate keys in `food_nutrient`.** Measured at Option B
scale (662,931 rows):

| Key type | `food_nutrient` | Whole DB |
| --- | ---: | ---: |
| TEXT (Phase 2) | 30.08 MB | 57.85 MB |
| INTEGER surrogate | 12.23 MB | 40.01 MB |
| **Saving** | **−59.3%** | **−30.8%** |

Storing `'usda:branded:1234567'` plus `'monounsaturated_fat'` on every one of
millions of rows is the single largest avoidable cost in the catalogue. The
public contract is untouched: `food.id` stays the stable TEXT id, and the
integer is an internal join key in a wholesale-regenerated artifact, so it never
needs to be stable across builds.

**R7 — fiber leaves the core five.** The core columns exist to make the hot path
(search results, diary rows, day totals) a single-table read. Calories, protein,
carbs and fat are shown on essentially every food row in the app. Fiber is not:
it appears in the Nutrients tab and in a future fiber goal, both of which
already load extended nutrients. Fiber is also **frequently missing from branded
label data**, so a fiber column would be substantially NULL across the largest
tier — paying column width on every row for a value often absent.

**Final core columns: `kcal_100`, `protein_100`, `carb_100`, `fat_100`.** Fiber
moves to the extended table, making the registry 4 core + 14 extended.

Counter-argument considered and rejected: gamification will want a fiber target,
which suggests promoting it. But a daily fiber total is computed once per day
view, not per search result — the extended table serves that fine.

---

## 13. Nutrient registry verdict

**18 nutrients approved**, units confirmed, with the core/extended split
changed per R7.

| Id | Unit | Tier | Default shown | Reliability |
| --- | --- | --- | :-: | --- |
| `energy_kcal` | kcal | core | ● | High |
| `protein` | g | core | ● | High |
| `carbohydrate` | g | core | ● | High |
| `fat` | g | core | ● | High |
| `fiber` | g | extended | ● | Medium — often absent on branded |
| `sugar` | g | extended | ● | Medium-High |
| `saturated_fat` | g | extended | ● | High |
| `monounsaturated_fat` | g | extended | ○ | Low on branded |
| `polyunsaturated_fat` | g | extended | ○ | Low on branded |
| `trans_fat` | g | extended | ○ | Medium |
| `cholesterol` | mg | extended | ● | High |
| `sodium` | mg | extended | ● | High |
| `potassium` | mg | extended | ● | Medium |
| `calcium` | mg | extended | ○ | Medium |
| `iron` | mg | extended | ○ | Medium |
| `vitamin_d` | µg | extended | ○ | Medium |
| `vitamin_a_rae` | µg RAE | extended | ○ | Low-Medium |
| `vitamin_c` | mg | extended | ○ | Medium |

**Vitamin A and D conclusions confirmed and reinforced.**

- **Vitamin A: store µg RAE (1106) only. Never convert from IU (1104).** The
  factor depends on whether the source is retinol (×0.3) or β-carotene (×0.05),
  which the record does not reliably state. If only IU is present, **store
  nothing** — the nutrient is absent for that food. This is the correct call and
  is worth restating because it will look like a bug to someone later.
- **Vitamin D: converting IU → µg by ÷40 is exact and composition-independent.**
  Safe, and the only automatic conversion permitted.

**No generic unit-conversion layer.** Conversions are per-nutrient, explicitly
enumerated, and default to refusing. A generic converter is how IU silently
becomes µg for the wrong nutrient.

Goal-meaningful nutrients for v1: calories, protein, carbohydrate, fat, fiber,
sodium. The rest are informational; giving every micronutrient a target invites
the numeric overload the product is trying to avoid.

---

## 14. R5 — missing vs zero, defined

Phase 2 asserted "absent is not zero" but never said what a day total should
*show*. Deciding this now, because it changes the storage shape and cannot be
retrofitted honestly.

**Three states, distinguishable everywhere:**

| State | SQLite | Dart | Meaning |
| --- | --- | --- | --- |
| Known, zero | row present, `amount = 0.0` | `0.0` | Measured as containing none |
| Known, positive | row present | value | Measured |
| Unknown | **no row** | `null` | Source did not report it |

Never write `0.0` to mean unknown. Never coalesce null to zero in SQL.

**Aggregation returns a value *and* a coverage figure**, not a bare number:

```
NutrientTotal { amount, contributingFoods, totalFoods }
```

Answering the question posed in the brief — three foods logged, two have
potassium data:

- **Do not** display "Potassium 1,200 mg" as though complete.
- **Display "1,200 mg · 2 of 3 foods"**, with the incompleteness visible but
  not alarming.
- Full coverage shows the plain number with no annotation.
- Zero coverage shows "no data", **not** "0 mg".

Progress bars against a goal must not fill from incomplete data as though it
were complete — show the bar with a distinct "partial data" treatment rather
than implying the user has hit 40% of their potassium target when a third of
their food simply has no potassium record.

**Consequences**: `MealEntry`'s snapshot map stores only nutrients that were
known, so coverage is reconstructable per day forever. Analytics must propagate
coverage — a "average daily potassium" trend built from partial days is
misleading unless it says so. Applies to the four core nutrients too, though in
practice they are almost always present.

---

## 15. Serving model verdict

**Approved as designed**, with R1's referencing rule attached.

Representable, verified against the required cases: mass units (g, oz —
converted to grams at import since the factor is exact), volume with a known
gram equivalent ("1 cup = 240 g"), countable pieces ("1 slice", "1 bar"),
package servings ("1 container = unknown"), branded label servings, and FDC
portions. Grams are always a valid fallback because all nutrition is per 100
base units.

Specific answers:

- **Ounces → grams at import**: yes. 1 oz = 28.3495 g exactly. Do it in the
  pipeline so the device never converts.
- **Quantity and description separate**: yes, keep `amount` and `description`
  distinct. "2 cups" is `amount=2, description='cup'`, which lets the UI show a
  stepper without string parsing.
- **Serving ids stable?** No, and they must not be relied on — §10.
- **Preferred serving changes in a later catalogue?** New logging uses the new
  default; existing references keep their captured serving. No breakage.

**Grocery compatibility confirmed.** 170 g yogurt + 1 serving (=170 g) → 340 g.
1 container (unknown) + 200 g → stays two lines. Aggregation groups by
`(food_id, convertible?)`. No redesign needed at the Meal Planning or Grocery
phases.

---

## 16. Storage boundary verdict

**Approved unchanged.** Split by ownership and lifecycle, not by shape.

- **Custom Foods stay in Hive.** They are user-created and irreplaceable; the
  catalogue is disposable and gets deleted on every update. Putting user
  content in a file the app routinely destroys would be a serious mistake. A
  user has tens of custom foods, so unioning them into search is cheap.
- **Favorites store ids only** — plus a shared reference snapshot keyed by food
  id (§11), not a private copy per favourite.
- **Cached remote foods** eventually want their own Hive box, not a catalogue
  table, for the same reason as custom foods: they must survive catalogue
  replacement.
- **Nothing user-owned is being pushed into SQLite** because it looks
  food-shaped. Verified.

Do not merge the databases.

---

## 17. FTS / SQLite engine decision

**Decision: bundled SQLite via `sqlite3` + `sqlite3_flutter_libs`, using FTS5.**
Phase 2's recommendation confirmed, with better reasoning.

The case for it:

- **FTS4 genuinely cannot do the job.** `bm25()` is unavailable — reproduced.
  Ranking on FTS4 means hand-implementing relevance over `matchinfo()` byte
  arrays in Dart, which is more code, slower, and far harder to test than a
  built-in.
- **System SQLite is not a stable target.** FTS5 availability varies by OEM
  image, so `sqflite` would make search quality a function of the user's phone
  brand. That is an untestable support burden.
- **Predictability is worth more than 2.5 MB.** Search is the core interaction;
  a bug reproducible only on some vendors' devices is the worst kind.
- The package is a Dart FFI wrapper over standard SQLite — a well-trodden path,
  also what Drift uses underneath, so it is not an exotic dependency.

Risks accepted, with mitigations:

| Risk | Mitigation |
| --- | --- |
| Native library on 4 ABIs inflates APK | Android App Bundle ships one ABI per device. Measure the real per-device delta in Phase 4. |
| Package maintenance | Widely used; the same native layer as Drift. Re-verify before adding. |
| FTS5 might not be compiled in | **Must verify on a real device in Phase 4** before committing. |
| More manual open/close than `sqflite` | Small, and confined to one repository class. |

**Fallback if device verification fails**: FTS4 with a `matchinfo()`-based
ranker, accepting weaker ranking. Do not fall back to `LIKE` scanning.

This decision is reversible at low cost — the index is a build artifact, so
switching engines means regenerating the catalogue, not migrating user data.

---

## 18. Search and dedup: import time vs runtime

The governing principle: **do it in the pipeline, not on the phone.** Import
time is deterministic, testable, and free at runtime.

**At import time:**
- Collapse GTIN groups to one record (§9).
- Collapse `(brand, normalised name)` duplicates, stripping package-size tokens.
- Normalise `search_name` (accent-fold, lowercase, strip punctuation).
- Convert ounces to grams; drop implausible servings.
- Compute the `data_quality` prior.
- Build the FTS index.

**At runtime, only:**
- Tokenise and alias-expand the query.
- FTS match with a prefix on the final token.
- Rank: bm25 + source prior + exact/prefix boosts.
- A light safety-net dedup on `(brand, first three name words)` — kept because
  import-time collapse cannot catch everything, but it should be doing far less
  work once import-time cleanup exists.
- Limit 25.

**Do not add runtime clustering.** Phase 2 measured that reserved slots and hard
tiering both made things worse; more runtime cleverness is the wrong direction.

**R9 — porter and brand names.** Measured: porter alters 10 of 18 brand tokens
(`fairlife`→`fairlif`, `nestle`→`nestl`, `gatorade`→`gatorad`) and 6 of 10
Spanish terms. **No brand failed to match its own name**, because the same
stemmer runs at index and query time, so the mangling is symmetric and
invisible. Prefix search stays consistent for the same reason.

Keep porter. The residual risks — over-stemming collisions, and English rules
applied to Spanish irregulars later — are small, and crucially **the tokenizer
is a build-time choice with zero migration cost**: changing it means
regenerating the catalogue. It is not a dead end. Revisit if and when Spanish
search is a real requirement.

**Aliases belong in the query builder**, as a small static Dart map. Not in the
generated DB (they would need a catalogue rebuild to fix a typo), not a synonym
table (over-engineered for a dozen entries). Keep it curated and small; it is
not a speller.

---

## 19. R8 — database bundling strategy

**Recommendation: ship a gzipped SQLite asset and decompress on first run
(Option B), with a real progress state — but treat the choice as
measurement-gated.**

| Option | Assessment |
| --- | --- |
| A — uncompressed asset, copy | Simplest, no decompression, but ~2× the download. Android compresses assets in the AAB anyway, so the "uncompressed" saving is partly illusory. |
| **B — compressed asset, decompress** | **Recommended.** ~13 MB download vs ~58 MB installed. Costs first-run time and briefly needs space for both copies. |
| C — split into multiple assets | Only worth it if a single asset hits a platform limit. Adds complexity for no current benefit. |

Either way SQLite needs a real file path, so a first-run copy is unavoidable —
the only question is whether it decompresses along the way.

**What Phase 4 must measure on a real mid-range device** before finalising:
decompress-and-copy wall time, peak disk during the copy, and whether the
first-run delay needs a determinate progress bar or just a spinner.

**Failure and atomicity requirements** (these are architecture, not polish):
- Decompress to a temp path, then atomically rename into place. A half-written
  catalogue must never be openable.
- A failed extraction is **degraded, not fatal** — the app opens, and only food
  search is unavailable, matching the existing `foodData` stage.
- Never delete Hive data to recover space. Phase 1's corruption policy applies.
- On app update, write the new catalogue beside the old and swap; delete the old
  only after the new one opens successfully.

The current `_StartupSplash` is a bare spinner with no progress and no failure
path for a long operation. Phase 4 must extend it.

---

## 20. Catalogue versioning verdict

**Approved: wholesale replacement via ordinary Play Store updates. No OTA.**

Four distinct versions, none conflated:

| Version | Meaning |
| --- | --- |
| `catalog_schema_version` | Shape of the SQLite tables |
| `catalog_version` | Which build of the catalogue content |
| `fdc_release` | Upstream USDA release it derives from |
| Hive `schema_version` | User-data schema — **entirely separate** |

Update detection compares the bundled `catalog_version` against the installed
one. Rollback safety comes from the atomic swap in §19. Reference snapshots make
replacement lossless.

OTA updates stay out: they need hosting, deltas, resumption, integrity checks
and rollback, to solve a problem app releases already solve.

---

## 21. Future compatibility

- **Custom Foods** — supported. `custom:<uuid>` via `Ids.newId()`, same nutrient
  registry, same serving semantics, Hive storage, archive-not-delete when
  referenced, unioned into search, immutable diary snapshots. Phase 4 need only
  make `FoodRepository` source-agnostic; do not build Custom Foods.
- **Barcode** — ready. Nullable GTIN-14 text, partial index, UPC-A/EAN-13
  equivalence verified. Scanning becomes additive UI. §9 makes lookup
  single-valued.
- **Remote search** — the `FoodRepository` interface plus local → custom →
  cached → remote resolution order is the whole seam. No backend, no key in the
  APK.
- **Accounts / sync** — Phase 1's single local profile id stands; **do not add
  `profileId` to every record**. With one profile, backfilling later is one
  pass. Deterministic catalogue ids and `updatedAt` on user records are the two
  things sync actually needs, and both exist.
- **Saved Meals / Meal Planning / Grocery** — all three compose on the food
  model without redesign; grocery aggregation verified in §15.

---

## 22. Processing level — product recommendation

**Recommend Option B: keep it, make it explicitly nullable, treat unknown as a
first-class state.**

Reasoning. Option A (remove) destroys a shipped differentiator and would require
a destructive migration of `MealEntry.processingLevel`, which the Phase 1 policy
forbids doing casually — existing logged entries carry real values. Option C
(build a classification system) means inventing nutritional judgements about
foods, which is exactly the kind of unverified health claim the product should
not make up.

Option B costs almost nothing and keeps every door open:

- `Food.processingLevel` becomes `String?`. USDA foods import as `null`.
- `MealEntry.processingLevel` stays as it is — existing values remain valid,
  and Phase 1's rules already handle a nullable field.
- `food_rating.dart` already returns grey/"Unknown" for unrecognised values, so
  it needs little or no change — verify rather than assume.
- The UI shows no colour bar for unrated foods instead of a wrong one.
- Custom Foods can let the user set it, which is where the concept is most
  defensible anyway.

This leaves room to add curated ratings for the most-logged few hundred foods
later, as a data-only change, without any schema work.

**Owner decision required**: whether an unrated majority weakens the feature
enough to justify removing it. The engineering recommendation is to keep it
nullable — it is cheap, non-destructive, and reversible.

---

## 23. Real-FDC validation checklist for Phase 4

Do these **before** committing to production parameters:

**Dataset shape**
1. Actual record counts per dataset.
2. FNDDS: confirm food/nutrient/portion tables can be imported without the
   ingredient decomposition, and the resulting size.
3. Nutrient rows per food per tier against the 18-nutrient registry — the
   number R4 got wrong.
4. Serving availability, and the real share with no gram equivalent.
5. GTIN coverage and validity across branded records.
6. Real duplicate rate per GTIN and per `(brand, name)`.

**Catalogue**
7. Real DB size per bundle cap (25k / 50k / 100k branded).
8. FTS index size at real scale.
9. Confirm the INTEGER-key saving (§12) holds.
10. Import pipeline duration.

**Device**
11. FTS5 and porter present in `sqlite3_flutter_libs` on a real device.
12. Search latency, cold and warm cache, mid-range hardware.
13. First-run decompress/copy time and peak disk.
14. APK/AAB size delta from the native library.

**Search quality**
15. Re-run the 19 benchmark queries against real names.
16. Re-tune ranking weights; current values are synthetic-corpus artifacts.
17. Validate curation output: category coverage and spot-check quality.

**Legal**
18. Confirm USDA terms from the primary source, especially for Branded.

---

## 24. Phase 4 contract

What Phase 4 should build.

**Entities**
- `Food` — id, source, sourceRef, name, brand?, category?, barcode?, baseUnit,
  dataQuality, archived, supersededBy?, catalogVersion, four core nutrients.
- `Serving` — description, amount, grams?, isDefault, source.
- `Nutrient` — id, displayName, unit, category, displayOrder, defaultShown.
- `FoodReferenceSnapshot` (Hive) — the §11 field list.
- `FoodRepository` interface — search, byId, byBarcode, resolve-with-fallback.

**IDs**
- Catalogue: `usda:<dataset>:<fdc_id>`, deterministic.
- Custom/QuickAdd: `custom:<uuid>` / `quickadd:<uuid>` via `Ids.newId()`.
- Serving ids are catalogue-internal only; durable references store
  `(description, amount, grams)`.

**SQLite tables**
`catalog_meta`, `nutrient`, `food`, `serving`, `food_nutrient` (**INTEGER
surrogate keys**), `food_fts` (FTS5, external content, porter tokenizer).
Indexes: `serving(food_id)`, partial `food(barcode)`, `food(source, source_ref)`.

**Nutrients**
18 registry entries, fixed units. **Core columns: kcal, protein, carb, fat**
(fiber moves to extended). Missing = absent row = null, never 0. Aggregation
returns amount plus coverage.

**Dependencies to add**: `sqlite3`, `sqlite3_flutter_libs`, `archive` (or
equivalent) for first-run decompression. Nothing else. No Firebase, no HTTP
client, no backend.

**Hive changes**: a new type id from `HiveTypeIds.nextAvailable` for
`FoodReferenceSnapshot` (registry updated, `nextAvailable` bumped).
`MealEntry` nutrient-snapshot fields start at `@HiveField(13)`, all nullable,
schema version → 2 with an idempotent, non-destructive migration.

**Bootstrap**: add a `catalog` stage — **degraded on failure, not fatal** —
with progress reporting for first-run extraction and an atomic swap.

**Must remain configurable until real data is measured**: branded cap and
curation thresholds, FNDDS inclusion, ranking weights, dedup aggressiveness,
result limit, first-run packaging choice.

**Out of scope for Phase 4**: Custom Foods UI, Favorites, Saved Meals, Meal
Planning, Grocery, barcode scanning, remote lookup, micronutrient UI, processing
classification.
