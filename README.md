# Taco Tuesday

A simple, private food diary for Android, built with Flutter. Log food in a few
taps, see calories, macros and 14 other nutrients, and keep everything on your
own phone.

- 13,185 everyday foods from USDA FoodData Central, searchable offline
- Household servings, recent foods, favorites, your own foods, quick add
- Any day can be viewed, edited or copied, with undo
- Seven-day view, logging streak, daily goals
- Backup to a file you keep, light and dark themes
- No account, ads, analytics or internet permission

## Develop

Needs Flutter 3.50.4 (Dart 3.14.4) and, for Android builds, the Android SDK with
API 36 and Java 17.

    flutter pub get
    flutter run
    flutter test
    flutter analyze

`dart run build_runner build` regenerates the Hive adapters after a model
change. Read `docs/persistence_policy.md` before changing anything stored.

## Where things are

| Path | Holds |
| --- | --- |
| `lib/screens`, `lib/widgets`, `lib/theme` | what the user sees |
| `lib/providers` | state shared between screens |
| `lib/repositories`, `lib/database` | storage: the diary in Hive, the food catalogue in SQLite |
| `lib/food` | foods, servings, nutrients, search |
| `tool/build_catalog.dart` | builds the food catalogue from USDA files |
| `tool/icon/render.js` | draws every icon and store image |

## Documents

- [Audit, December 2026](docs/audit_2026_12.md)
- [Roadmap](docs/roadmap.md)
- [Decision log](docs/decision_log.md)
- [Release guide](docs/release.md)
- [Privacy policy](docs/privacy_policy.md)
- [Storage rules](docs/persistence_policy.md) and [food catalogue](docs/food_catalog_runtime.md)

## Food data

U.S. Department of Agriculture, Agricultural Research Service. FoodData Central.
<https://fdc.nal.usda.gov>. Public domain (CC0 1.0). USDA does not endorse this
app.
