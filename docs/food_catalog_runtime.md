# Food Catalogue Runtime

How the read-only food catalogue is depended on, installed, opened, searched
and failed over. The schema itself is `lib/database/catalog_schema.dart`; the
storage boundary it sits on is §8 of `docs/persistence_policy.md`.

---

## 1. SQLite dependency

| Package | Version | Why |
| --- | --- | --- |
| `sqlite3` | `^3.9.4` | Bundles SQLite with the app and exposes it over FFI |
| `path_provider` | `^2.1.7` | Resolves the app-support directory the catalogue is installed into |

`sqlite3` 3.x gets its SQLite through a Dart build hook. **By default the hook
downloads a prebuilt library** from the package's GitHub releases and checks it
against hashes shipped in the package. (An earlier version of this document said
it compiled from source. That was wrong: compiling is opt-in, through
`hooks.user_defines` and a vendored `sqlite3.c`.) So a clean build needs network
access to github.com. Every published build defines `SQLITE_ENABLE_FTS5`. Two
consequences matter:

- **FTS5 is guaranteed.** Android's system SQLite does not reliably include
  it, and it varies by OEM and OS version. `bm25()` exists only in FTS5, and
  Phase 2 rejected FTS4 precisely because it has no relevance ranking.
- **Host and device builds share one configuration.** The host tests link the
  host variant of the same release, compiled with the same flags, so a
  capability that passes here is expected on device too.

The Dart SDK floor was raised to `>=3.10.0` because `sqlite3` 3.x requires it.

### What was deliberately not added

- **`sqlite3_flutter_libs`** — the Phase 4B plan named it, and it turned out to
  be the wrong call. From version `0.6.0+eol` upstream marked the package
  end-of-life and removed all of its code, because `sqlite3` 3.x bundles the
  library itself. Adding it would install a package that does nothing. Anyone
  pinning `sqlite3` back to 2.x **would** need it, at `^0.5.41`.
- **`sqflite`** — no `bm25()`, and no control over the compiled feature set. It
  wraps the platform's SQLite, which is the thing being avoided.

---

## 2. Capability check

`lib/database/sqlite_runtime.dart` probes, at runtime, against a throwaway
in-memory database built from the production DDL:

| Check | Why it can fail |
| --- | --- |
| FTS5 compiled in | not universal in system SQLite builds |
| the catalogue tokenizer is accepted | `porter unicode61 remove_diacritics 2` |
| `MATCH` returns rows | — |
| `bm25()` returns a finite score | absent outside FTS5 |
| external-content FTS joins back to `food` | the index stores no content of its own |
| porter actually stems ("eggs" → "Egg") | a stemmer that silently no-ops halves recall |

The first five gate the catalogue: without them `CatalogService` refuses to
install anything and the app runs degraded, because installing a catalogue that
cannot be queried only moves the failure into the user's first search. Stemming
is reported but not disqualifying — without it search is worse, not broken.

Measured on the host: SQLite **3.53.4**, all checks pass.

---

## 3. Catalogue identity and compatibility

Every catalogue carries its own description in `catalog_meta`:
`catalog_schema_version`, `catalog_version`, `fdc_release`, `built_at`, and
optionally `fts_tokenizer` and `food_count`.

A catalogue is refused when:

- the schema version is not exactly this build's `CatalogSchema.schemaVersion`;
- a recorded tokenizer differs from the one queries are issued with (a
  mismatch drops results with no error anywhere);
- a required meta key is missing, or the schema version is not an integer;
- a required table is missing;
- it contains no foods;
- **the FTS index exists but was never populated.**

That last one is the reason validation runs a query rather than only inspecting
structure. An unpopulated index opens cleanly, satisfies every structural
check, and makes every search return nothing. Validation takes a real row and
searches for its own first word.

The rule is deliberately strict rather than tolerant: the catalogue holds no
user data, so refusing one costs a degraded search until the next app update,
whereas guessing at an unknown shape means reading columns that may not mean
what the code thinks.

---

## 4. Installation

`lib/services/catalog_installer.dart`. The invariant: **the catalogue in use is
never modified in place and never deleted before its replacement is proven
good.**

1. Delete any `food_catalog.db.incoming` left by an interrupted install — it
   was never the live file, so nothing depends on it.
2. Validate the installed catalogue, if there is one.
3. If the source declares a version and it matches what is installed, stop.
   Nothing is copied.
4. Read the candidate. Nothing to read → keep what is installed, or report
   unavailable.
5. Write the candidate to `.incoming`, open it read-only, and validate it
   there.
6. If it is invalid, delete the candidate. The live catalogue has not been
   touched at any point.
7. If the source did not declare a version, compare now; an identical build is
   discarded rather than reinstalled.
8. Swap in with a single `rename(2)`, which is atomic on POSIX — a reader sees
   either the whole old file or the whole new one.

Windows cannot rename onto an existing file. It is not a target platform; the
fallback there deletes first and is briefly non-atomic, and since the validated
candidate is still on disk the worst case is one retry on the next start.

Nothing on this path opens, reads or writes Hive.

### Outcomes

| Outcome | Meaning | Search |
| --- | --- | --- |
| `installed` | a new catalogue was validated and swapped in | works |
| `alreadyCurrent` | the installed catalogue is the one offered | works |
| `keptExisting` | the candidate was bad or absent; the old one stands | works, older data |
| `unavailable` | nothing usable | degraded |

---

## 5. Startup

`catalog` is stage 5 of `AppBootstrap`, after `foodData`, and is **degraded on
failure, never fatal** — the diary, history and goals do not depend on it.
`CatalogService.prepare()` never throws; every failure resolves to an
`UnavailableFoodRepository` that answers every call with nothing, so no screen
branches on null.

Until Phase 5 ships the built asset, `BundledCatalogSource` finds nothing and
this stage reports `unavailable` on every run. That is a supported state, and
running in it every day is why the degraded path is exercised rather than
theoretical. The legacy 40-food `assets/foods.json` path is untouched and still
backs the logging screen.

The splash names only this stage ("Preparing food database…"). The others
complete in about a frame, and a caption that flashes for 16ms is worse than
none.

---

## 6. Repository contract

`lib/food/sqlite_food_repository.dart` is the only code in the app that knows
the catalogue is SQLite. What never leaves it: rows, integer surrogate keys,
SQL, and above all `serving.id` — assigned by insertion order and shifted by
any upstream withdrawal, which is why durable references store servings by
value (`lib/food/serving.dart`).

**Hydration is batched.** A page of results costs exactly three queries: the
FTS query, one servings query, one extended-nutrients query. At 25 results the
N+1 shape would be 51. `SqliteFoodRepository.queryCount` exists so tests can
assert that budget rather than assume it.

Unknown stays unknown: a nutrient with no row is absent, not zero, and a
serving with no gram equivalent stays unconvertible instead of being guessed.

### Search pipeline

1. Normalise with `CatalogSchema.normalizeSearchText` — the same function the
   build pipeline uses for `search_name`, so index-side and query-side folding
   cannot drift.
2. Expand a `SearchAliases` entry if one matches ("ribeye" → "rib eye"; without
   it the query finds nothing at all).
3. Build the MATCH expression: every token required, quoted, the last one a
   prefix. Quoting is what stops FTS5 operator syntax typed into a search field
   from reaching the query parser.
4. Fetch `candidateMultiplier`× the requested rows, ordered by `bm25()`.
5. Re-rank in Dart: `-bm25 + (data_quality/100)·sourcePriorWeight`, plus an
   exact-name or prefix boost. Same arithmetic as the Phase 2 prototype's SQL;
   doing it here means the weights can be re-tuned without editing queries.
6. Collapse branded near-duplicates on (brand, first *n* name words). Branded
   only — "Chicken, breast, raw" and "Chicken, breast, cooked" share leading
   words and are different foods. This is a safety net; import-time GTIN
   collapse does the real work.

**Every weight in `FoodSearchConfig` is provisional.** They were tuned against
a synthetic FDC-shaped corpus because the real bulk data could not be
downloaded during Phase 2. Phase 5 re-tunes them against real USDA data.

Superseded and archived records are excluded from search and remain resolvable
by id, so an old reference keeps working. `getByBarcode` returns the current
record for a GTIN even when a withdrawn record shares it.

---

## 7. Performance

Measured on the **host** (Linux x86-64, the machine running the test suite),
against a synthetic 50,000-food catalogue of 16.7 MB — roughly the Phase 2
branded curation target. `test/food/catalog_search_performance_test.dart`
reproduces these.

| Query | Median |
| --- | --- |
| `chicken` | 9.2 ms |
| `chicken breast` | 10.3 ms |
| `ch` (shortest useful prefix) | 24.1 ms |
| `greek yogurt` | 10.4 ms |
| `ribeye` (alias expansion) | 1.5 ms |
| `organic` | 9.0 ms |
| `getById` | 0.14 ms |
| `getByBarcode` | 0.05 ms |

**These are not device numbers.** A mid-range Android phone is materially
slower — Phase 2 could not verify a factor and neither can this phase. The
assertion thresholds in that test are loose on purpose: they exist to catch an
algorithmic regression (an FTS query degrading into a table scan), not to pin
down milliseconds. Treat the two-character prefix query as the worst case worth
watching; it is the one a user hits while typing.

---

## 8. Android verification: NOT AVAILABLE

The development environment has no Android SDK (`flutter doctor` reports
"Unable to locate Android SDK"), no NDK and no device or emulator, so **no
Android build was produced and nothing was verified on a device.** Everything
above is host-measured.

Two things specifically remain unverified on Android:

- that the `sqlite3` build hook compiles for the Android ABIs and that the
  resulting library loads (`sqlite3` 3.x needs the NDK at build time, where
  `sqlite3_flutter_libs` 0.5.x used a Gradle/CMake script instead);
- that FTS5, the porter tokenizer and `bm25()` behave on-device as they do on
  the host.

### Manual steps to close this out

1. Install the Android SDK and NDK, then `flutter doctor` until the Android
   toolchain is green.
2. `flutter build apk --debug` — this is what exercises the build hook for
   `arm64-v8a`, `armeabi-v7a` and `x86_64`. A failure here is a dependency
   problem, not a code one, and the fallback is `sqlite3: ^2.x` plus
   `sqlite3_flutter_libs: ^0.5.41`.
3. Confirm `libsqlite3.so` is in the APK: `unzip -l build/app/outputs/
   flutter-apk/app-debug.apk | grep sqlite3`.
4. On a device or emulator, run the capability probe and print the result —
   `SqliteRuntime.probe()` — and confirm `supportsCatalog` is true and
   `problems` is empty. An integration test under `integration_test/` driven by
   `flutter test integration_test` is the least ceremonious way.
5. Re-measure the search medians from §7 on the device and record the device
   factor here.
6. Check the APK size delta from bundling SQLite (expect roughly 1–1.5 MB per
   ABI) against the split-per-ABI build.

---

## 9. What Phase 5 still has to do

- Build a real catalogue from USDA FoodData Central and write it to
  `assets/catalog/food_catalog.db` (`BundledCatalogSource.assetPath`), adding
  that path to `pubspec.yaml`'s asset list. **The asset is not declared today**
  — declaring a path with no file breaks the build.
- Write `catalog_meta` from the pipeline, including `fts_tokenizer`, and run
  `CatalogSchema.populateFts` — an unpopulated index is the failure validation
  is watching for.
- Build the file with a rollback journal, not WAL: the app opens it read-only
  and a WAL database needs write access to its sidecar.
- Re-tune every weight in `FoodSearchConfig` against real data, and re-measure
  §7 on a device.
- Move the logging screen from `FoodDataLoader` to the injected
  `FoodRepository`, and retire `assets/foods.json` once the catalogue ships.
