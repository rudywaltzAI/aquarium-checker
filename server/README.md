# Aquarium Checker server

Aquarium Checker as a small web server that runs on your own computer: open
a page in your browser to watch and control your **EHEIM digital** devices
(professionel 5e filter, thermocontrol+e heater, autofeeder+) and your
**Chihiros** devices over Bluetooth (lights; dosing pumps and CO2
controllers can be added and their clock set). It uses the same device code
as the Android app (`packages/aquarium_core`).

## Run it on a Mac

1. Install Dart once. With [Homebrew](https://brew.sh):

   ```sh
   brew install dart-sdk
   ```

   If you already have Flutter installed, you have Dart too.

2. From the repository folder, start the server:

   ```sh
   server/run.sh
   ```

   This opens <http://localhost:8080> in your browser. Keep the Terminal
   window open while you use it; press **Ctrl+C** to stop.

3. On the page, enter `eheimdigital.local` (or the IP address of one of your
   EHEIM devices) and click **Connect**. If you don't know the address,
   **Scan network** looks for the devices. The Mac must be on the same Wi-Fi
   as the devices.

The first time, macOS may ask whether Terminal may find devices on your
local network: allow it. If you said no, turn it back on in **System
Settings › Privacy & Security › Local Network**.

The networks and Chihiros devices you add and the names you give your
devices are saved in `~/.aquarium-checker/server.json`. The server
reconnects to them when it starts.

## Chihiros (Bluetooth)

Chihiros devices work on a **Mac** only for now. Bluetooth on macOS needs a
small helper program, which the server builds the first time you scan or
connect, with the Apple command line tools that Homebrew already installed.
If they are missing, the page says so: install them with
`xcode-select --install`. The helper is kept in
`~/.aquarium-checker/bluetooth/`.

1. Turn on your Chihiros devices and close the Chihiros app on your phone:
   a device accepts only one connection at a time.
2. In the **Chihiros (Bluetooth)** section of the page, click **Scan for
   devices**, choose what each one is, and click **Add**.
3. The first time, macOS asks whether Terminal (or the app you started the
   server from) may use Bluetooth: allow it. If you said no, turn it back on
   in **System Settings › Privacy & Security › Bluetooth** and restart the
   server.

As in the app, a device is connected only while you look at it: the saved
devices stay connected while the page is open in a browser and are let go
when you close it, so the Chihiros app can use them again. A light's clock
is set to the computer's when it connects.

For a light you can turn it on or off, set each colour channel, or let it
follow its own schedule. The light does not report its brightness, so the
sliders show what was last set from Aquarium Checker.

To run without Bluetooth, start the server with `--no-bluetooth`.

## Options

```sh
server/run.sh --port 9000     # another port
server/run.sh --lan           # allow your phone or tablet too
server/run.sh --no-bluetooth  # without Chihiros (Bluetooth)
server/run.sh --help          # every option
```

By default only this computer can open the page. With `--lan`, any device on
your network can open `http://<your Mac's name>.local:8080`. **There is no
password**, so anyone on your network can then control your devices.

### A single program, without Dart

To get one program file you can copy and run on another Mac of the same
type (Apple silicon or Intel) without installing Dart:

```sh
cd server
dart pub get
dart compile exe bin/aquarium_server.dart -o aquarium-server
./aquarium-server --open
```

CI can build this for Apple silicon Macs: on GitHub, open **Actions ›
Server › Run workflow**, then download the `aquarium-server-macos` artifact
from that run. This needs GitHub's macOS runners, which may not be available
to your account. macOS blocks
programs downloaded from the internet. To allow it, run
`xattr -d com.apple.quarantine aquarium-server` and then
`chmod +x aquarium-server` once.

## Flow history

Each filter card shows the **flow history**: the measured flow as a share of
what clean filter media would give at that pump speed, recorded once an hour.
A share that falls over the weeks means the filter needs cleaning. Point at
the chart to read any hour; **Week**, **Month**, **Year** and **All** choose
the time span.

The server records it only while it runs and while the filter measures its
flow, which it does in **constant flow** mode. It keeps two years in
`~/.aquarium-checker/flow-history/`, one text file per filter. The phone app
keeps its own record on the phone; the two are separate.

## Pausing a filter

As in the app, a filter turns itself back on a few minutes after it is
switched off. For a longer pause, the server switches it off again just
before that, for as long as the server keeps running. If you stop the
server, the filter restarts by itself.

## Development

```sh
cd server
dart pub get
dart format .
dart analyze
dart test
dart run bin/aquarium_server.dart
```

- `bin/aquarium_server.dart` – command line
- `lib/src/server.dart` – HTTP server and JSON API (listed at the top of the
  file)
- `lib/src/networks.dart` – the saved networks and their connections
- `lib/src/api.dart` – state as JSON, and the commands
- `lib/src/web_page.dart` – the page (HTML, CSS and JavaScript), built into
  the program
- `lib/src/chihiros/` – Chihiros devices: `devices.dart` (the saved ones),
  `api.dart` (JSON and commands), `helper.dart` (talks to the Bluetooth
  helper, builds it on macOS) and `macos_helper.dart` (the helper's Swift
  source, built on first use; bump `macosHelperVersion` when changing it).
  `dart run bin/aquarium_server.dart --build-bluetooth` builds it on a Mac
  to check it compiles.
