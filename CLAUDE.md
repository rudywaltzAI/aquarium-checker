# CLAUDE.md

## Project overview

Aquarium Checker lets you connect to and manage your aquarium devices from
**Chihiros** and **EHEIM**. It comes in two versions:

- **Mobile app** (Flutter, Android; iOS planned) – `lib/`
- **Web server** (pure Dart, `server/`) – runs on your own computer (a Mac
  with `server/run.sh`) and serves a page you open in the browser at
  `http://localhost:8080`; with `--lan` phones and tablets on the same Wi-Fi
  can open it too. Saves its networks, device names and flow history in
  `~/.aquarium-checker/`. See `server/README.md`.

- Chihiros devices are reached over Bluetooth LE.
- EHEIM digital devices are reached over the local Wi-Fi network.

Both versions share the protocol and device logic in
`packages/aquarium_core`.

## Keep the app and the web server in sync

The app and the web server should offer the same features and behave the
same, as far as each platform allows. When you change one, change the other
in the same commit:

- Put device logic (parsing statuses, building commands, rules such as
  keeping a paused filter off, recording flow history) in
  `packages/aquarium_core`, never in only one front end. Each front end only
  shows it: Flutter screens in `lib/`, and the JSON in
  `server/lib/src/api.dart` plus the page in `server/lib/src/web_page.dart`.
- A new device type, control, setting, status field or wording change goes
  into both, with tests on both sides (`test/` and `server/test/`).
- Keep labels, units, limits and choices the same (mode names, pause lengths,
  temperature steps, number and date formats).
- If something cannot be done on one side yet, say so in its docs and keep
  the list below current.

Known differences now:

- The server's Bluetooth (Chihiros) works on macOS only; on other
  computers it shows Bluetooth as unavailable.
- The app connects a Chihiros device while its page is open; the server
  connects all saved ones while its page is open in a browser.
- The app runs in the background and shows filter fault notifications
  (Android foreground service); the server shows faults only on its page.
- Each version keeps its own saved networks, names and flow history; they
  are not shared between phone and computer.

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
- `packages/aquarium_core/` – pure Dart (no Flutter) shared by the app and
  the server; the app depends on it by path:
  - `eheim/protocol.dart` – device types (USRDTA `version`), shared messages
  - `eheim/filter.dart`, `heater.dart`, `feeder.dart` – status and commands
    of the professionel 5e filter, thermocontrol+e heater and autofeeder+
  - `eheim/hub.dart` – `EheimHubBase`: one connection to a mesh; finds its
    devices, polls them, keeps paused filters off and reconnects by itself
  - `eheim/finder.dart` – scans the Wi-Fi subnet when `.local` does not
    resolve
  - `eheim/flow_history.dart` – `FlowHistoryBase`: hourly record of each
    filter's flow vs. clean filter, and its text format
  - `chihiros/protocol.dart` – Chihiros command framing and models
  - `chihiros/device.dart` – `ChihirosDeviceBase`: one saved device; connects
    while shown, sets a light's clock, brightness and schedule
  - `chihiros/bluetooth.dart` – what the device code needs from a Bluetooth
    stack (scanner, link); `chihiros/records.dart` – saved devices
- `lib/eheim/` – EHEIM digital over Wi-Fi in the app. Devices speak JSON
  over `ws://<host>/ws` (default host `eheimdigital.local`) and form one
  mesh: connecting to any device reaches all of them.
  - `hub.dart` – `EheimHub`: the shared hub as a `ChangeNotifier`, asking
    for the Android local network permission (`local_network.dart`)
  - `networks.dart`, `store.dart` – the saved meshes (`shared_preferences`)
  - `flow_history.dart` – `FlowHistory` (the shared one as a
    `ChangeNotifier`) kept in `shared_preferences`; `flow_chart.dart` – its
    chart
  - `*_page.dart`, `widgets.dart` – screens
  To support a new device type: give its `EheimDeviceType` a `dataTitle` and
  `getDataTitle`, add a status/commands file and a getter on `EheimDevice`
  (in `aquarium_core`), a page and a case in `device_page.dart`, and its
  JSON and commands in `server/lib/src/api.dart` plus a view in
  `web_page.dart`.
- `lib/chihiros/` – Chihiros over Bluetooth LE (`flutter_blue_plus`).
  Devices speak framed byte commands over the Nordic UART service.
  (protocol and device logic are in `aquarium_core`)
  - `ble.dart` – scanning and connecting (the only `flutter_blue_plus` code)
  - `device.dart` – `ChihirosDevice`: the shared one as a `ChangeNotifier`;
    connects only while its page is open
  - `devices.dart` – the saved devices (`shared_preferences`)
  - `add_device_page.dart`, `device_page.dart` – screens
  The kind (light, dosing pump, CO2 controller, other) is guessed from the
  name and can be changed by the user. Only lights have controls so far; to
  support another kind, add its commands to `ChihirosCommands` and
  `ChihirosDeviceBase`, a controls widget in `device_page.dart`, and the
  same controls in the server (`server/lib/src/chihiros/api.dart` and
  `web_page.dart`).
- `lib/background.dart` + `android/.../PauseService.kt` – while a filter is
  paused, or always if "Keep running in the background" is on
  (`settings_page.dart`), a foreground service (ongoing notification, wake
  and Wi-Fi locks) keeps the app running; `MainActivity` keeps one cached
  Flutter engine, so Dart keeps running when the screen is closed or swiped
  away. `FilterAlerts.kt` shows filter fault notifications.
- `test/` – unit and widget tests
- `server/` – local web server for EHEIM devices (see `server/README.md`):
  `dart:io` HTTP server with a JSON API and a WebSocket, a built-in page
  (`lib/src/web_page.dart`, plain HTML/JS, SVG flow chart), saved networks
  in `~/.aquarium-checker/server.json` and the flow history in
  `~/.aquarium-checker/flow-history/`. Chihiros devices over Bluetooth on
  macOS through a small Swift helper (`lib/src/chihiros/macos_helper.dart`)
  that the server compiles on first use and talks to as JSON lines; Swift
  cannot be compiled in Linux CI or cloud sessions, so check helper changes
  with the manual macOS build in `server.yml`.
- `android/` – Android host project (Kotlin DSL Gradle)
- `scripts/changelog.sh` – writes release notes from git history
- `.github/workflows/ci.yml` – checks, APK build, GitHub Release
- `.github/workflows/ios.yml` – manual, unsigned iOS build check
- `.github/workflows/server.yml` – checks of `packages/` and `server/`;
  a macOS build of the server (and of its Bluetooth helper) as an artifact
  only when run by hand

## Commands

```sh
flutter pub get
dart format lib test          # CI fails on unformatted code
flutter analyze
flutter test
flutter build apk --release
```

For `packages/aquarium_core` and `server/` (pure Dart, run in each folder):

```sh
dart pub get
dart format .
dart analyze --fatal-infos
dart test                     # server only
```

Run format, analyze and test before every commit: CI runs the same checks.
A change in `packages/aquarium_core` needs both the app's and the server's.

Work on `main` and push directly to it; no feature branch or pull request is
needed.

## CI and releases

Format check, analyze and tests run on every pull request and every push to
`main`. If they pass, CI builds a release APK:

- pull requests → checks and APK as a workflow artifact only, no release
- push to `main` → GitHub Release `v<MAJOR>.<MINOR>.<run number>` with the APK
  and a changelog (commits since the previous release)

Changes only under `server/` skip the app's CI and are left out of its
changelog; `server.yml` checks them instead (no release).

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
