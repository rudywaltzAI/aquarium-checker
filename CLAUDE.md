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

- `lib/` – app code (`main.dart`: entry point and home page listing the
  user's devices)
- `lib/eheim/` – EHEIM digital over Wi-Fi. Devices speak JSON over
  `ws://<host>/ws` (default host `eheimdigital.local`) and form one mesh:
  connecting to any device reaches all of them.
  - `protocol.dart` – device types (USRDTA `version`), shared messages
  - `filter.dart`, `heater.dart`, `feeder.dart` – status and commands of the
    professionel 5e filter, thermocontrol+e heater and autofeeder+
  - `hub.dart` – one connection to a mesh; finds its devices, polls them and
    reconnects saved meshes by itself
  - `networks.dart`, `store.dart` – the saved meshes (`shared_preferences`)
  - `finder.dart` – scans the Wi-Fi subnet when `.local` does not resolve
  - `flow_history.dart`, `flow_chart.dart` – hourly record of each filter's
    flow vs. clean filter, and its chart
  - `*_page.dart`, `widgets.dart` – screens
  To support a new device type: give its `EheimDeviceType` a `dataTitle` and
  `getDataTitle`, add a status/commands file, a getter on `EheimDevice`, a
  page, and a case in `device_page.dart`.
- `lib/chihiros/` – Chihiros over Bluetooth LE (`flutter_blue_plus`).
  Devices speak framed byte commands over the Nordic UART service.
  - `protocol.dart` – command framing, models recognised by advertised name
  - `ble.dart` – scanning and connecting (the only `flutter_blue_plus` code)
  - `device.dart` – one saved device; connects only while its page is open
  - `devices.dart` – the saved devices (`shared_preferences`)
  - `add_device_page.dart`, `device_page.dart` – screens
  The kind (light, dosing pump, CO2 controller, other) is guessed from the
  name and can be changed by the user. Only lights have controls so far; to
  support another kind, add its commands to `ChihirosCommands` and a
  controls widget in `device_page.dart`.
- `lib/background.dart` + `android/.../PauseService.kt` – while a filter is
  paused, or always if "Keep running in the background" is on
  (`settings_page.dart`), a foreground service (ongoing notification, wake
  and Wi-Fi locks) keeps the app running; `MainActivity` keeps one cached
  Flutter engine, so Dart keeps running when the screen is closed or swiped
  away. `FilterAlerts.kt` shows filter fault notifications.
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
