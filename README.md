# Aquarium Checker

Android app (iOS planned) to connect to and manage Chihiros and EHEIM aquarium
devices.

## Supported devices

- **EHEIM professionel 5e 350** external filter (Wi-Fi): on/off, mode
  (manual, constant flow, pulse, bio), pump speed and flow rate, service and
  running time. Your phone must be on the same Wi-Fi as the filter; connect to
  `eheimdigital.local` or the filter's IP address. The app remembers the
  filter once it has found it and reconnects when you open the screen;
  **Forget** removes it.

## Get the app on your phone

Every push that passes the checks publishes a new version under
**Releases**. On your Android phone, open the latest release, download the
`.apk` and open it to install.

## On a computer

`server/` runs Aquarium Checker as a web page on your own computer for the
EHEIM devices (Mac, Linux or Windows) and the Chihiros devices over
Bluetooth (Mac): run `server/run.sh` and see
[server/README.md](server/README.md).

## Development

```sh
flutter pub get
flutter analyze
flutter test
flutter run
```

See `CLAUDE.md` for the project layout, CI and release details.
