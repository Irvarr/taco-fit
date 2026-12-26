# Release guide

## Before anything else: check it on a phone

Nothing has run on a real device yet. Install a release build and check:

1. The app opens and search finds "eggs", "rice" and "chicken breast".
2. Typing "ch" does not stutter.
3. Log, edit, delete and undo. Close the app fully, reopen it, and check that
   the diary is intact.
4. Settings, Save a backup. Then restore the same file. Nothing should double.
5. Back gestures, dark theme, and the phone's largest text size.

## Keeping a diary from an earlier copy

The app ID changed from `com.example.macro_taco`, because Google Play refuses
`com.example`. Android treats the new ID as a different app, so an existing
diary does not move by itself. To move it, **on the same computer that installed
the old copy**, and **without uninstalling the old app**:

1. Update the old copy:
   `flutter build apk --release -P taco.applicationId=com.example.macro_taco`,
   then `flutter install`. If Android reports a signature mismatch, stop:
   uninstalling would delete the diary.
2. In that app: Settings, Save a backup.
3. Install the new app and use Settings, Restore a backup.
4. Check the diary, then remove the old copy.

## The app ID is permanent

`io.github.irvarr.tacotuesday` can be changed freely until the first upload to
Google Play, and never after. It is set in `android/app/build.gradle.kts`.

## Signing key

Create it once, on your own computer:

    keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA \
      -keysize 2048 -validity 10000 -alias upload

Then create `android/key.properties`:

    storeFile=/full/path/to/upload-keystore.jks
    storePassword=...
    keyAlias=upload
    keyPassword=...

Git ignores both files. Keep a copy of the key and passwords somewhere safe.
Without `key.properties`, release builds use the debug key, which Play refuses.

## Build

Raise `version` in `pubspec.yaml` and `appVersion` in `lib/app/app_info.dart`
together; a test checks that they match. The number after `+` must rise with
every upload.

    flutter test
    flutter build appbundle --release

Upload `build/app/outputs/bundle/release/app-release.aab`.

## Google Play

- Store text and images are in `store/`. Phone screenshots are still needed;
  take them from a real phone.
- **Privacy policy:** Play needs a public web address. `docs/privacy_policy.md`
  can be linked on GitHub once it is on the main branch.
- **Health apps declaration:** required. Declare nutrition tracking.
- **Data safety:** the app sends nothing to its developer. Answer from the
  current form's own definitions.
- **Testing:** personal developer accounts created after 13 November 2023 must
  run a closed test with at least 12 testers opted in for 14 days in a row
  before applying for production
  ([Google's rule](https://support.google.com/googleplay/android-developer/answer/14151465)).
