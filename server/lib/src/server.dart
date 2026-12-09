import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aquarium_core/chihiros/bluetooth.dart';
import 'package:aquarium_core/chihiros/protocol.dart';
import 'package:aquarium_core/eheim/finder.dart';

import 'api.dart';
import 'chihiros/api.dart';
import 'chihiros/devices.dart';
import 'chihiros/helper.dart';
import 'networks.dart';
import 'web_page.dart';

/// Finds EHEIM devices on the local network; replaceable in tests.
typedef Scanner = Future<List<String>> Function();

/// The web server: the page at `/` and a JSON API under `/api`.
///
/// - `GET  /api/state` – every network and device
/// - `GET  /api/flow-history/<mac>` – a filter's hourly flow record
/// - `GET  /api/events` – WebSocket; sends the state after every change
/// - `POST /api/networks` `{"host": …}` – saves a network and connects
/// - `DELETE /api/networks/<host>` – forgets a network
/// - `POST /api/networks/<host>/connect` – connects again now
/// - `POST /api/networks/<host>/devices/<mac>` `{"action": …, "value": …}`
/// - `POST /api/scan` – looks for EHEIM devices on the local network
/// - `POST /api/chihiros/scan` `{"seconds": 10}` – Bluetooth devices nearby
/// - `POST /api/chihiros/devices` `{"id", "name", "kind", "customName"}` –
///   saves a Chihiros device
/// - `DELETE /api/chihiros/devices/<id>` – removes it
/// - `POST /api/chihiros/devices/<id>` `{"action": …, "value": …}`
///
/// Chihiros devices are connected over Bluetooth while at least one page is
/// open (its WebSocket), like the app connects while a device's page is
/// open.
///
/// There is no login: anyone who can reach the server can control the
/// devices. By default it only listens on this computer. Requests from other
/// web sites (a foreign `Origin`) and, when listening only on this computer,
/// for other host names (DNS rebinding) are refused.
class AquariumServer {
  AquariumServer(
    this.networks, {
    Scanner? scanner,
    this.chihiros,
    this.bluetooth,
    this.lan = false,
  }) : _scanner = scanner ?? (() => EheimFinder().find());

  final ServerNetworks networks;
  final Scanner _scanner;

  /// The saved Chihiros devices; null without Bluetooth.
  final ServerChihirosDevices? chihiros;

  /// Shown on the page as the state of Bluetooth.
  final BluetoothHelper? bluetooth;

  /// Whether other devices on the network may connect.
  final bool lan;

  HttpServer? _server;
  final Set<WebSocket> _sockets = {};
  final List<StreamSubscription<void>> _changes = [];
  Timer? _pushTimer;

  /// Starts listening. Use port 0 for any free port.
  Future<HttpServer> start({int port = 8080}) async {
    final server = await HttpServer.bind(
      lan ? InternetAddress.anyIPv4 : InternetAddress.loopbackIPv4,
      port,
    );
    _server = server;
    for (final changes in [
      networks.changes,
      ?chihiros?.changes,
      ?bluetooth?.changes,
    ]) {
      _changes.add(changes.listen((_) => _schedulePush()));
    }
    server.listen((request) => unawaited(_handle(request)));
    return server;
  }

  Future<void> close() async {
    _pushTimer?.cancel();
    for (final subscription in _changes) {
      await subscription.cancel();
    }
    for (final socket in [..._sockets]) {
      await socket.close();
    }
    await _server?.close(force: true);
  }

  /// Sends the state to every page, at most every 100 ms.
  void _schedulePush() {
    _pushTimer ??= Timer(const Duration(milliseconds: 100), () {
      _pushTimer = null;
      final text = jsonEncode(_state());
      for (final socket in _sockets) {
        socket.add(text);
      }
    });
  }

  Map<String, dynamic> _state() => {
    ...stateJson(networks),
    'chihiros': switch (chihiros) {
      final chihiros? => chihirosJson(chihiros, bluetooth),
      null => null,
    },
  };

  /// Chihiros devices stay connected while a page is open.
  void _pagesChanged() => chihiros?.watched = _sockets.isNotEmpty;

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    response.headers
      ..set('Cache-Control', 'no-store')
      ..set('X-Content-Type-Options', 'nosniff')
      ..set('X-Frame-Options', 'DENY');
    try {
      if (!_allowed(request)) {
        return await _json(response, HttpStatus.forbidden, {
          'error': 'Request from another site refused',
        });
      }
      await _route(request);
    } on ChihirosBluetoothException catch (e) {
      await _json(response, HttpStatus.serviceUnavailable, {
        'error': e.message,
      });
    } on CommandException catch (e) {
      await _json(response, HttpStatus.badRequest, {'error': e.message});
    } on ArgumentError catch (e) {
      await _json(response, HttpStatus.badRequest, {'error': '${e.message}'});
    } on FormatException catch (e) {
      await _json(response, HttpStatus.badRequest, {'error': e.message});
    } on Object catch (e) {
      stderr.writeln('Error handling ${request.method} ${request.uri}: $e');
      try {
        await _json(response, HttpStatus.internalServerError, {
          'error': 'Internal error: $e',
        });
      } on Object {
        // The response was already started.
      }
    }
  }

  bool _allowed(HttpRequest request) {
    final host = request.headers.host;
    if (!lan && !const {'localhost', '127.0.0.1', '[::1]'}.contains(host)) {
      return false;
    }
    final origin = request.headers.value('origin');
    if (origin == null) return true;
    final hostHeader = request.headers.value(HttpHeaders.hostHeader);
    return origin == 'http://$hostHeader';
  }

  Future<void> _route(HttpRequest request) async {
    final method = request.method;
    final path = request.uri.pathSegments;
    final response = request.response;

    if (path.isEmpty || (path.length == 1 && path[0] == 'index.html')) {
      if (method != 'GET') return _methodNotAllowed(response);
      response.headers.contentType = ContentType.html;
      final host = request.headers.value(HttpHeaders.hostHeader);
      response.headers.set(
        'Content-Security-Policy',
        "default-src 'self'; style-src 'unsafe-inline'; "
            "script-src 'unsafe-inline'; connect-src 'self' ws://$host",
      );
      response.write(webPage);
      return response.close();
    }
    if (path.first != 'api') return _notFound(response);
    final api = path.sublist(1);

    if (api case ['state']) {
      if (method != 'GET') return _methodNotAllowed(response);
      return _json(response, HttpStatus.ok, _state());
    }
    if (api case ['flow-history', final mac]) {
      if (method != 'GET') return _methodNotAllowed(response);
      await networks.flowHistory.load(mac);
      return _json(
        response,
        HttpStatus.ok,
        flowHistoryJson(networks.flowHistory.samples(mac)),
      );
    }
    if (api case ['events']) {
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        return _json(response, HttpStatus.badRequest, {
          'error': 'WebSocket only',
        });
      }
      final socket = await WebSocketTransformer.upgrade(request);
      _sockets.add(socket);
      _pagesChanged();
      socket.add(jsonEncode(_state()));
      void gone() {
        if (_sockets.remove(socket)) _pagesChanged();
      }

      socket.listen((_) {}, onDone: gone, onError: (Object _) => gone());
      return;
    }

    // Everything else changes something: JSON only, so that a plain form on
    // another site cannot post here.
    if (method != 'POST' && method != 'DELETE') {
      return _methodNotAllowed(response);
    }
    if (method == 'POST' &&
        request.headers.contentType?.mimeType != 'application/json') {
      return _json(response, HttpStatus.unsupportedMediaType, {
        'error': 'Send JSON',
      });
    }

    switch (api) {
      case ['scan'] when method == 'POST':
        await _body(request);
        final hosts = await _scanner();
        return _json(response, HttpStatus.ok, {'hosts': hosts});
      case ['networks'] when method == 'POST':
        final body = await _body(request);
        final host = body['host'];
        if (host is! String) throw ArgumentError('Enter an address');
        final hub = await networks.add(host);
        return _json(response, HttpStatus.ok, networkJson(hub));
      case ['networks', final host] when method == 'DELETE':
        if (!await networks.remove(host)) return _notFound(response);
        return _json(response, HttpStatus.ok, {'removed': host});
      case ['networks', final host, 'connect'] when method == 'POST':
        await _body(request);
        final hub = networks.hubFor(host);
        if (hub == null) return _notFound(response);
        unawaited(hub.connect());
        return _json(response, HttpStatus.ok, networkJson(hub));
      case ['networks', final host, 'devices', final mac] when method == 'POST':
        final body = await _body(request);
        final hub = networks.hubFor(host);
        if (hub == null) return _notFound(response);
        final action = body['action'];
        if (action is! String) throw ArgumentError('Missing "action"');
        runCommand(hub, mac, action, body['value']);
        return _json(response, HttpStatus.ok, {'ok': true});
    }
    if (api case ['chihiros', ...final rest]) {
      final chihiros = this.chihiros;
      if (chihiros == null) return _notFound(response);
      return _chihirosRoute(request, chihiros, rest);
    }
    return _notFound(response);
  }

  Future<void> _chihirosRoute(
    HttpRequest request,
    ServerChihirosDevices chihiros,
    List<String> path,
  ) async {
    final method = request.method;
    final response = request.response;
    switch (path) {
      case ['scan'] when method == 'POST':
        final body = await _body(request);
        final seconds = body['seconds'];
        final duration = Duration(
          seconds: seconds is int ? seconds.clamp(2, 30) : 10,
        );
        final found = await scanChihiros(chihiros.scanner, duration: duration);
        return _json(response, HttpStatus.ok, {
          'devices': [for (final advert in found) advertJson(advert, chihiros)],
        });
      case ['devices'] when method == 'POST':
        final body = await _body(request);
        final id = body['id'];
        final name = body['name'];
        if (id is! String || id.isEmpty || name is! String) {
          throw ArgumentError('Missing "id" or "name"');
        }
        final kindName = body['kind'];
        final kind = kindName == null
            ? ChihirosModel.fromName(name).kind
            : ChihirosKind.fromName(kindName is String ? kindName : null);
        if (kind == null) throw ArgumentError('Unknown device type $kindName');
        final customName = body['customName'];
        final device = await chihiros.add(
          id: id,
          advertisedName: name,
          kind: kind,
          customName: customName is String ? customName : null,
        );
        return _json(response, HttpStatus.ok, chihirosDeviceJson(device));
      case ['devices', final id] when method == 'DELETE':
        final device = chihiros.device(id);
        if (device == null) return _notFound(response);
        await chihiros.remove(device);
        return _json(response, HttpStatus.ok, {'removed': id});
      case ['devices', final id] when method == 'POST':
        final body = await _body(request);
        final device = chihiros.device(id);
        if (device == null) return _notFound(response);
        final action = body['action'];
        if (action is! String) throw ArgumentError('Missing "action"');
        await runChihirosCommand(chihiros, device, action, body['value']);
        return _json(response, HttpStatus.ok, {'ok': true});
    }
    return _notFound(response);
  }

  static Future<Map<String, dynamic>> _body(HttpRequest request) async {
    final text = await utf8.decoder.bind(request).join();
    if (text.trim().isEmpty) return const {};
    final json = jsonDecode(text);
    if (json is! Map<String, dynamic>) {
      throw const FormatException('Expected a JSON object');
    }
    return json;
  }

  static Future<void> _json(
    HttpResponse response,
    int status,
    Object? body,
  ) async {
    response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    await response.close();
  }

  static Future<void> _notFound(HttpResponse response) =>
      _json(response, HttpStatus.notFound, {'error': 'Not found'});

  static Future<void> _methodNotAllowed(HttpResponse response) => _json(
    response,
    HttpStatus.methodNotAllowed,
    {'error': 'Method not allowed'},
  );
}
