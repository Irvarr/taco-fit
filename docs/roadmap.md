# Roadmap

Replaces the earlier phase plan. Gamification rewards logging and consistency,
never eating less.

## Done: version 1.0

1. **Foundations.** Storage rules, dates, IDs, food model, catalogue runtime.
2. **Safety and tools.** Current Flutter, damage recovery that keeps data.
3. **Real food data.** 13,185 USDA foods, servings, tuned search.
4. **The app.** Diary, logging, editing, history, goals, custom foods, backup,
   themes, accessibility.
5. **Release preparation.** App ID, icon, backup rules, CI, policy, listing.

## Next: publish 1.0

Needs the owner. Steps are in `docs/release.md`.

1. Check the app on a real phone.
2. Create the upload key and Play account.
3. Closed test, then production.

## 1.1: faster repeat logging

- Saved meals: log a usual breakfast in one tap
- Reminder to log, off by default
- Weekly logging target alongside the streak
- Fixes from testers

## 1.2: packaged food

- Barcode scanning
- Branded foods. The full USDA set is far too large to bundle, so the choice is
  a trimmed set in the app or optional online lookup. Online lookup would end
  the "no internet permission" promise and is the owner's decision.

## 1.3: progress

- Weight log and trend
- Longer charts
- CSV export

## Later, only if wanted

- iPhone release
- Recipes
- Achievements for logging milestones
- Sync between devices. This needs accounts and a server.
