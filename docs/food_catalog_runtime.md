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

`catalog` is the last stage of `AppBootstrap` and is **degraded on
failure, never fatal** — the diary, history and goals do not depend on it.
`CatalogService.prepare()` never throws; every failure resolves to an
`UnavailableFoodRepository` that answers every call with nothing, so no screen
branches on null.

The shipped version is read from `assets/catalog/catalog_version.txt`, so an
ordinary start compares two strings and never loads the 8 MB asset.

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

**Hydration is batched.** A page of results costs exactly four queries: match,
foods, servings, extended nutrients. `SqliteFoodRepository.queryCount` exists so tests can
assert that budget rather than assume it.

Unknown stays unknown: a nutrient with no row is absent, not zero, and a
serving with no gram equivalent stays unconvertible instead of being guessed.

### Search pipeline

1. Normalise with `CatalogSchema.normalizeSearchText` — the same function the
   build pipeline uses for `search_name`, so index-side and query-side folding
   cannot drift.
2. Search the typed phrase and any `SearchAliases` variants of it.
3. Build the MATCH expression: every token required, quoted, the last one a
   prefix. Quoting is what stops FTS5 operator syntax typed into a search field
   from reaching the query parser. If no food has every word, any word will do.
4. Take every match, up to `candidateLimit` (2,000), as id and name only.
5. Score each in Dart with `FoodRanker`: how directly the name *is* the food
   typed. Whole words, a leading match and plain or basic forms raise it; extra
   words, products made from the food ("chicken soup") and restaurant names
   lower it.
6. Collapse same-named foods with nearly equal calories.

This replaced a `bm25()` shortlist of 100. An earlier version of this document
called the Dart ranking "the same arithmetic as the Phase 2 prototype's SQL".
It was not: the prototype ranked every match, and the shortlist could drop the
right food before re-ranking saw it. On real data `bm25()` was also a poor
guide, because it rewards short names rather than plain foods.

`test/food/catalog_search_quality_test.dart` pins 55 everyday searches against
the shipped catalogue. Change a weight only with that test open.

Superseded and archived records are excluded from search and remain resolvable
by id, so an old reference keeps working. `getByBarcode` returns the current
record for a GTIN even when a withdrawn record shares it.

---

## 7. Performance

Median of 15 runs on the shipped catalogue, on a Linux x86-64 **host**:

| Query | Median |
| --- | --- |
| `ch` (shortest the app sends) | 20.5 ms |
| `beef` | 14.6 ms |
| `chicken` | 7.7 ms |
| `rice` | 4.3 ms |
| `chicken breast` | 1.9 ms |
| First install of the catalogue | 40 ms |
| Later starts | 1 ms |

**These are not device numbers.** A phone will be slower by a factor nobody has
measured yet. Search runs on the UI isolate after a 150 ms pause in typing. If
`ch` or `beef` is seen to stutter on a real phone, move the repository to a
background isolate; the interface is already asynchronous.

---

## 8. Android

A release APK and app bundle build, and contain `libsqlite3.so` for arm64. The
library and the engine are aligned to 16 KB pages, which Play requires.
**Nothing has run on a device or emulator**, so FTS5 on Android is expected to
work, from the same upstream build the tests use, but has not been seen to.
`docs/release.md` lists what to check on a phone first.

---

## 9. Building the catalogue

    dart run tool/build_catalog.dart --source <folder of USDA JSON files>

The sources are the Foundation, SR Legacy and FNDDS downloads from
<https://fdc.nal.usda.gov/download-datasets>. They are large and are not in
git. The run takes about 10 seconds, is deterministic, and writes:

- `assets/catalog/food_catalog.db`
- `assets/catalog/catalog_version.txt`, which contains a hash of the content
- `tool/catalog_report.json`, with counts by source, what was dropped and why

What is kept, dropped and renamed is listed in `docs/decision_log.md`.
