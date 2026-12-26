# Persistence & Schema Evolution Policy

The foundation contracts every later phase builds on. Established in the
foundation-contracts phase; read this before adding a persisted model, a field,
or a date-based query.

The app is local-first. There is no account, no backend and no sync, and there
will not be one in v1. Everything below is written so that adding those later
does not require rewriting stored data.

---

## 1. Hive type IDs

Source of truth: `lib/database/hive_type_ids.dart`.

- Every `@HiveType` takes its `typeId` from `HiveTypeIds`. Never write a
  literal.
- **A type ID is permanent.** Once a build carrying it ships, that number is
  burned. Never reuse it for a different model, even if the original model is
  deleted — installed devices still hold bytes tagged with it.
- To retire a model, move its constant into `HiveTypeIds.retired` and leave it
  there forever. Do not delete the line.
- New models take `nextAvailable`, get added to `registered`, and bump
  `nextAvailable`.
- Never renumber an existing model.

Reserved ranges are a planning aid, documented in that file. Models are not
created ahead of time to reserve space; the registry exists to prevent
collisions, not to host speculative code.

`test/database/hive_type_ids_test.dart` fails on a duplicate, a reissued
retired ID, or a renumbered shipped model.

### Boxes

| Box              | Contents                            | Key                       |
| ---------------- | ----------------------------------- | ------------------------- |
| `meals`          | `MealEntry` records                 | `MealEntry.id` (UUID)     |
| `goals`          | the single `UserGoals` row          | constant `'goals'`        |
| `app_meta`       | schema version, profile ID, settings| constant keys, primitives |
| `food_snapshots` | `FoodReferenceSnapshot` records     | food id (`usda:...`)      |
| `custom_foods`   | foods the user made, same model     | food id (`custom:...`)    |

`app_meta` deliberately holds primitives only, so it needs no adapter and
cannot break on a model change. It is app metadata, never user content.

All box access goes through `HiveSetup`'s typed getters, and only repositories
call those. Screens and widgets never touch Hive.

---

## 2. Record IDs

Source of truth: `lib/core/ids.dart`.

Every persisted record with its own identity gets a UUID v4 from `Ids.newId()`.
A record ID is:

- globally unique — safe to merge across devices later
- locally generated — no network, fully offline
- stable across edits — editing never changes the ID
- stable across export and restore

**Never** derive identity from a list index, a Hive key position, a display
name, or a timestamp.

The one deliberate exception is singleton records. `UserGoals` is addressed by
the constant key `'goals'` because there is exactly one of it per local
profile. It carries no UUID, and that is intentional, not an oversight.

---

## 3. Local profile identity

Source of truth: `lib/repositories/local_profile_repository.dart`.

One UUID, generated on first launch, persisted in `app_meta`, never changed.
It exists so that if accounts ever arrive, the data already on the device has a
durable name and can be adopted by an account rather than stranded or wiped.

This is a hedge, not a feature. There is no multi-profile support, no
authentication, and no profile switching.

**Records do not carry a `profileId` field.** With exactly one local profile,
backfilling ownership later is a single trivial migration pass, so adding the
field to every model now would be speculative schema with no present use. Add it
when a second profile actually exists.

---

## 4. Diary date vs event timestamp

Source of truth: `lib/core/diary_date.dart`.

Two different concepts. They are not interchangeable.

| Concept             | Type        | Means                                     |
| ------------------- | ----------- | ----------------------------------------- |
| **Diary date**      | `DiaryDate` | which nutrition diary day this belongs to |
| **Event timestamp** | `DateTime`  | the instant something actually happened   |

A `DateTime` is an instant. Deriving a calendar day from an instant depends on
the device's current timezone, so if the diary day were always derived, a user
who travels would see previously logged food silently move between days. The
diary date is therefore stored explicitly, as an ISO `YYYY-MM-DD` string, which
carries no timezone and sorts in calendar order.

On `MealEntry`:

- `loggedAt` — event timestamp, when the entry was created
- `updatedAt` — event timestamp of the last edit, or null
- `diaryDateIso` — diary date, which day the food counts towards

Rules:

- Read the day through `MealEntry.diaryDate`, never `diaryDateIso` directly, so
  the legacy fallback and the malformed-value guard always apply.
- Convert an instant to a day only via `DiaryDate.fromDateTime`. Never call
  `toUtc()` / `toLocal()` to compute a day.
- Never compare days using `DateTime` equality.
- Do calendar arithmetic with `addDays` / `previousDay` / `nextDay`. These use
  exact integer day arithmetic and are immune to DST.
- `toLocalMidnight()` is for display and formatting only. Never persist it and
  never compare with it.

Day-scoped queries key off the stored diary date, not off a timestamp.

Future phases — meal planning, streaks, weight entries, analytics — must use
`DiaryDate` for anything day-shaped. Streak correctness in particular depends
on one consistent day boundary.

---

## 5. Edit semantics: immutable replacement

`MealEntry` is fully `final` and deliberately does **not** extend `HiveObject`,
so the inherited `.save()` mutation path does not exist.

To change a record: build a new one with `copyWith` (which preserves `id`) and
pass it to `MealRepository.updateMeal`, which replaces the stored value under
the same key.

Chosen over in-place mutation because:

- **Correctness** — no shared-instance aliasing. Lists handed to the UI cannot
  be mutated from underneath it.
- **No accidental side effects** — a stray field write cannot silently persist.
  A write only happens where a repository call is visible in the code.
- **Testability** — the "before" value is still intact to assert against.
- **Future sync** — replacement produces a clean old/new pair, which is what
  conflict resolution needs. In-place mutation destroys the original.

Cost: one extra object allocation per edit. Irrelevant at this data scale.

`updateMeal` throws `StateError` if the ID does not exist, rather than
inserting, so a bug cannot quietly create a duplicate record.

`UserGoals` predates this rule and still extends `HiveObject` with non-final
fields. It is already *used* immutably — every write path builds a new instance
via `copyWith` / `synced` / `normalized` — so it behaves correctly. Tightening
it is optional cleanup, not a correctness fix.

---

## 6. Schema evolution

Source of truth: `lib/database/schema_migrations.dart`.

### Adding a field

- New fields on an existing model **must** be nullable or have a safe default.
  A missing field decodes as null, so a required non-nullable field would make
  every existing record fail to read.
- Give the new `@HiveField` the next unused index for that model. Never reuse
  or renumber an index.
- Regenerate the adapter: `dart run build_runner build`
- Add a round-trip test, and a test that the old shape (field absent) still
  reads.

### Removing or renaming a field

Requires explicit migration planning. Do not silently drop a field: the index
stays claimed forever, and any data in it is lost on the next write. Renaming is
a remove plus an add, so it needs a migration to carry the values across.

### Migrations

The runner is deliberately small: a stored integer version plus an ordered list
of steps. It is not a framework, and should not become one until the repo needs
it.

Every migration must be:

- **Idempotent** — guard each step individually so re-running changes nothing,
  even if the version marker never advanced.
- **Non-destructive** — only add or fill in. Never delete a box, clear a box, or
  drop a record.
- **Version-aware** — gated on the stored schema version.
- **Forward-only** — data written by a newer build is left completely alone
  rather than being downgraded.

To add one: write the step, gate it on `from < N`, bump `currentVersion` to `N`,
and test both the migration and its idempotency.

A corrupt or missing version marker is treated as "unmigrated", never as fatal.

---

## 7. Corruption and startup failure

**Never delete or reset a box to recover from a read failure.** This turns
recoverable corruption into guaranteed, permanent user data loss. There is no
code path in the app that does this, and none may be added.

**Never open a box with Hive's default `crashRecovery: true`.** That default
truncates the file at the first unreadable record. Until December 2026 the app
used it, and one flipped byte in the third of ten meals silently deleted eight
of them. Boxes are opened only through `BoxRecoverer`
(`lib/database/box_recovery.dart`), which on real damage:

1. copies the damaged file, byte for byte, to `<box>.hive.damaged-<timestamp>`,
   and stops there if the copy fails;
2. rebuilds the box from every record whose checksum still passes, including
   those after the damage;
3. swaps the rebuilt file in with one rename, and tells the user.

The copies are never deleted automatically. Skipping a damaged *delete* or
*edit* record can bring back the older version of that entry; that is the right
way round for a diary.

Startup runs in ordered stages (`lib/app/app_bootstrap.dart`):

| Stage        | On failure                                              |
| ------------ | ------------------------------------------------------- |
| `hive`       | fatal — failure screen                                  |
| `migrations` | fatal — failure screen                                  |
| `profile`    | fatal — failure screen                                  |
| `catalog`    | **degraded** — app runs, catalogue search unavailable   |

The first three are fatal because continuing would mean operating on a store
that is unreadable or half-migrated, risking writing corrupt data on top of
recoverable data. The catalogue is not: the diary, custom foods, quick add,
history and goals all work without it.

A fatal failure shows `StartupFailureScreen`, which states plainly that nothing
was deleted, shows the error for diagnostics, and offers a retry. Retry is safe
because every stage is idempotent.

Errors are never silently swallowed. When the catalogue is missing, the add-food
screen says so; it does not show an empty search result.

A user-approved reset or recovery flow is a separate, deliberate feature. It is
not something a failure path may do on the user's behalf.

---

## 8. Two stores, split by ownership

There are two persistent stores, and which one a thing belongs in is decided by
who owns it, never by what shape it is.

| | Hive | SQLite catalogue |
| --- | --- | --- |
| Holds | everything the user created | published food data |
| Replaceable | never | wholesale, on every app update |
| Written at runtime | yes | **no** — opened read-only |
| A failure means | fatal startup | degraded search |

The catalogue is a build artefact. It is installed by copy-and-swap, opened
read-only so nothing can write to it, and validated before it is trusted; a
rejected or missing catalogue leaves the app running with search unavailable.
Nothing on the catalogue path may touch Hive.

`FoodReferenceSnapshot` is the bridge and is deliberately on the Hive side: it
is a user-owned copy of a food they referenced, kept so that reference survives
the catalogue being replaced or the food being withdrawn upstream. It is never
cleared when the catalogue is.

Runtime details — the SQLite dependency, capability checks, the installer, and
what happens on each failure — are in `docs/food_catalog_runtime.md`.

---

## 9. Backup and restore

`lib/services/backup_service.dart` writes one readable JSON file holding meals,
goals, custom foods, food snapshots and favorites. Rules:

- Record IDs are preserved, so restoring twice adds nothing twice.
- **The whole file is validated before anything is written.** A bad file
  changes nothing.
- **Restoring only adds or updates. It never deletes.** Where both sides hold an
  entry, the later edit wins.
- A file from a newer format version is refused with an explanation.

Android's own backup covers the Hive files too. It excludes the catalogue
(`android/app/src/main/res/xml/`), which the app reinstalls by itself.
