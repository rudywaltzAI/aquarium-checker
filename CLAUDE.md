# CLAUDE.md

## Project overview

Aquarium Checker is an Android app that lets you connect to and manage your
aquarium devices from **Chihiros** and **EHEIM**.

- Chihiros devices are reached over Bluetooth LE.
- EHEIM digital devices are reached over the local Wi-Fi network.

## Stack

- Flutter (pinned in `.github/workflows/*.yml` as `FLUTTER_VERSION`), Dart.
  Material widgets come from the `material_ui` package.
- Android: supports the two latest releases, Android 17 (API 37) and
  Android 16 (API 36). `compileSdk`/`targetSdk` 37, `minSdk` 26
  (`android/app/build.gradle.kts`).
- iOS: planned. There is no `ios/` folder yet; the iOS workflow generates one
  with `flutter create --platforms=ios .` when it is missing.

## Layout

- `lib/` – app code (`main.dart` entry point, `devices.dart` brand model)
- `lib/eheim/` – EHEIM digital Wi-Fi protocol (`filter.dart`), connection
  (`filter_controller.dart`), saved address (`filter_store.dart`, on
  `shared_preferences`) and screen (`filter_page.dart`) for the
  professionel 5e 350 filter. The device speaks JSON over `ws://<host>/ws`
  (default host `eheimdigital.local`).
- `test/` – unit and widget tests
- `android/` – Android host project (Kotlin DSL Gradle)
- `scripts/changelog.sh` – writes release notes from git history
- `.github/workflows/ci.yml` – checks, APK build, GitHub Release
- `.github/workflows/ios.yml` – manual, unsigned iOS build check

## Commands

```sh
flutter pub get
dart format lib test          # CI fails on unformatted code
flutter analyze
flutter test
flutter build apk --release
```

Run format, analyze and test before every commit: CI runs the same checks.

Work on `main` and push directly to it; no feature branch or pull request is
needed.

## CI and releases

Format check, analyze and tests run on every pull request and every push to
`main`. If they pass, CI builds a release APK:

- pull requests → checks and APK as a workflow artifact only, no release
- push to `main` → GitHub Release `v<MAJOR>.<MINOR>.<run number>` with the APK
  and a changelog (commits since the previous release)

Releases happen only from `main`. Pushes to other branches run no CI until a
pull request is opened for them.

`MAJOR.MINOR` come from `version:` in `pubspec.yaml`; bump them there by hand.
The patch and Android `versionCode` come from the workflow run number, so each
build installs over the previous one.

Release signing uses the repository secrets `ANDROID_KEYSTORE_BASE64`,
`ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and `ANDROID_KEY_PASSWORD`.
Without them the APK is signed with a throwaway debug key and the previous
build must be uninstalled first. Never commit keystores or `key.properties`.

Write commit messages as a short summary line: they become the changelog.
