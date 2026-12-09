# Aquarium Checker server

Aquarium Checker as a small web server that runs on your own computer: open
a page in your browser to watch and control your **EHEIM digital** devices
(professionel 5e filter, thermocontrol+e heater, autofeeder+). It uses the
same protocol code as the Android app (`packages/aquarium_core`).

Chihiros (Bluetooth) devices are not supported in the server yet.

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

The networks you add and the names you give your devices are saved in
`~/.aquarium-checker/server.json`. The server reconnects to them when it
starts.

## Options

```sh
server/run.sh --port 9000     # another port
server/run.sh --lan           # allow your phone or tablet too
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
