import 'dart:async';
import 'dart:io';

import 'package:aquarium_core/chihiros/bluetooth.dart';
import 'package:aquarium_server/aquarium_server.dart';
import 'package:args/args.dart';

Future<void> main(List<String> arguments) async {
  final parser = ArgParser()
    ..addOption('port', abbr: 'p', defaultsTo: '8080', help: 'Port to use.')
    ..addFlag(
      'lan',
      negatable: false,
      help:
          'Also accept connections from other devices on your network '
          '(phone, tablet). There is no password: anyone on the network '
          'can then control your devices.',
    )
    ..addFlag(
      'open',
      negatable: false,
      help: 'Open the page in the browser once started.',
    )
    ..addFlag(
      'bluetooth',
      defaultsTo: true,
      help:
          'Chihiros devices over Bluetooth (macOS). The first use builds a '
          'small helper, which needs Apple’s command line tools.',
    )
    ..addFlag(
      'build-bluetooth',
      negatable: false,
      help: 'Build the Bluetooth helper now (macOS), then stop.',
    )
    ..addOption(
      'config',
      help:
          'File for the saved networks and names '
          '(default: ~/.aquarium-checker/server.json).',
    )
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show this help.');

  final ArgResults options;
  try {
    options = parser.parse(arguments);
  } on FormatException catch (e) {
    stderr
      ..writeln(e.message)
      ..writeln(parser.usage);
    exit(64);
  }
  if (options.flag('help')) {
    stdout
      ..writeln('Aquarium Checker server: manage your EHEIM digital devices')
      ..writeln('from a browser on this computer.')
      ..writeln()
      ..writeln('Usage: aquarium_server [options]')
      ..writeln(parser.usage);
    return;
  }
  if (options.flag('build-bluetooth')) {
    try {
      stdout.writeln(
        'Bluetooth helper: ${await buildMacosHelper(force: true)}',
      );
    } on ChihirosBluetoothException catch (e) {
      stderr.writeln(e.message);
      exit(1);
    }
    return;
  }
  final port = int.tryParse(options.option('port')!);
  if (port == null || port < 0 || port > 65535) {
    stderr.writeln('--port must be a number from 0 to 65535');
    exit(64);
  }

  final configPath = options.option('config');
  final store = configPath == null
      ? FileConfigStore.inHome()
      : FileConfigStore(configPath);
  final networks = ServerNetworks(
    store: store,
    flowHistory: ServerFlowHistory(
      store: FileFlowHistoryStore(store.flowHistoryDirectory),
    ),
  );
  final lan = options.flag('lan');
  final bluetooth = options.flag('bluetooth') ? BluetoothHelper() : null;
  final chihiros = bluetooth == null
      ? null
      : ServerChihirosDevices(
          config: networks.config,
          connector: helperConnector(bluetooth),
          scanner: HelperChihirosScanner(bluetooth),
        );
  final server = AquariumServer(
    networks,
    chihiros: chihiros,
    bluetooth: bluetooth,
    lan: lan,
  );

  final HttpServer http;
  try {
    http = await server.start(port: port);
  } on SocketException catch (e) {
    stderr.writeln(
      'Could not listen on port $port: ${e.osError?.message ?? e.message}. '
      'Is the server already running? Try another one with --port.',
    );
    exit(1);
  }
  final url = 'http://localhost:${http.port}';
  stdout.writeln('Aquarium Checker is running at $url');
  if (lan) {
    stdout.writeln(
      'Other devices on your network can use http://<this computer>:${http.port}',
    );
  }
  stdout
    ..writeln('Saved networks: ${store.path}')
    ..writeln('Press Ctrl+C to stop.');

  await networks.restore();
  chihiros?.restore();

  if (options.flag('open')) unawaited(_openBrowser(url));

  late final StreamSubscription<ProcessSignal> sigint;
  sigint = ProcessSignal.sigint.watch().listen((_) async {
    stdout.writeln('\nStopping…');
    await sigint.cancel();
    await server.close();
    await chihiros?.close();
    await bluetooth?.close();
    await networks.close();
    exit(0);
  });
}

Future<void> _openBrowser(String url) async {
  final command = Platform.isMacOS
      ? 'open'
      : Platform.isWindows
      ? 'explorer'
      : 'xdg-open';
  try {
    await Process.run(command, [url]);
  } on Object {
    // No browser to open: the address is printed above.
  }
}
