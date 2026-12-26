# Decision log

Choices made during the December 2026 audit and rebuild, with the reason.
Those marked **Owner** are easy to change now and worth a look before release.

## Release

| Decision | Why |
| --- | --- |
| **Owner:** app ID `io.github.irvarr.tacotuesday` | Play refuses `com.example`. This form is unique without owning a domain. Permanent after the first upload. |
| **Owner:** name stays "Taco Tuesday" | Already in use. Whether the name is free to use as a brand has not been checked. |
| **Owner:** icon is a taco drawn for this app | No licence to worry about. `tool/icon/render.js` redraws every size. |
| No signing key was made | The key is the owner's identity on Play and must never pass through a build machine or git. |
| Release builds without a key use the debug key | They can still be tried on a phone. |
| Android backup stays on, without the catalogue | It protects the diary. The catalogue is 8 MB of a 25 MB limit and reinstalls itself. |
| Code is not shrunk with R8 | Java code is under 1 MB; the gain is not worth the risk of an untested build. |
| Android only for 1.0 | iOS cannot be built or tested here. |
| CI uses GitHub's own actions only, and checks Flutter's archive against a pinned hash | Fewer parties can run code in the repository. |

## Product

| Decision | Why |
| --- | --- |
| Three tabs: Diary, History, Goals | Four tabs showed the same numbers. |
| One diary for every day | Separate "today" and "past day" screens caused the wrong-day bugs. |
| Future days cannot be opened | Meal planning is a different feature. |
| Plus logs at once and stays; opening a food returns to the diary | Several foods can be added quickly; the slower route confirms the result. |
| Delete at once, with Undo | Faster than a question, and safer. |
| Going over a goal is shown in the same colour | The app does not scold. |
| Streak counts days with anything logged; today never breaks it | Rewards logging, not eating less. |
| Averages leave out unlogged days and today | Both would make intake look lower than it was. |
| Calorie goals under 1,200 show a note but can be saved | The user decides. |
| Goals never have to add up | Calories and grams rarely match exactly. |
| The week chart cannot be tapped | Seven bars on a small phone are too narrow. The list below opens days. |
| Search starts at two letters | One letter matches thousands of foods. |
| Processing level is no longer shown | USDA does not provide it and guessing would mislead. Old entries keep theirs. |
| Branded foods and barcodes wait | They need far more data or internet access. See the roadmap. |

## Food data

| Decision | Why |
| --- | --- |
| Foundation, SR Legacy and FNDDS from USDA | Generic foods, public domain, credited as USDA asks. |
| Foundation replaces the same food in SR Legacy | It is newer. Servings are borrowed from SR when Foundation has none. |
| Infant foods left out | They crowded ordinary searches. |
| Foods missing calories, protein, carbs or fat left out | An entry would be wrong without saying so. |
| A missing nutrient shows "Not reported" | Unknown is not zero. |
| "NFS" and "NS as to" removed from names | Survey jargon. |
| Built from JSON by one script; sources stay out of git | Repeatable, and the sources are large. |
| Catalogue version contains a hash of its content | It cannot change without the app noticing. |
| Ranking is done in Dart over every match | SQLite's own score preferred short names to plain foods. |

## Stored data

| Decision | Why |
| --- | --- |
| Entries keep the numbers they were logged with | A food update must not rewrite history. |
| Editing scales the entry's own numbers | Same reason. |
| New entry fields are optional and nothing is migrated | Old diaries open unchanged. |
| Custom foods reuse an existing record type | They are the same shape. |
| Restore adds and updates, never deletes | A wrong file cannot destroy a diary. |
| Whole backup checked before any write | No half-restored diary. |
| Damaged files are copied before repair | The original is always recoverable. |

## Tools

| Decision | Why |
| --- | --- |
| `hive_ce` in place of `hive` | Maintained, and reads the same files. |
| `material_ui` package | Flutter deprecated the built-in import. |
| `file_picker` added | Uses the system picker, so no storage permission. |
| Unused branded-food settings file removed | Nothing used it. It is in git history. |

## Corrections to earlier work

- The catalogue document said `sqlite3` compiles from source. It downloads a
  prebuilt library and checks its hash.
- It also said Dart ranking matched the prototype's. It did not, and could drop
  good results.
- The first foundation phase missed that Hive's default recovery deletes data.
