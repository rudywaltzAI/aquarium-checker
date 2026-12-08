import 'dart:async';

import 'package:aquarium_checker/chihiros/ble.dart';
import 'package:aquarium_checker/chihiros/device.dart';
import 'package:aquarium_checker/chihiros/devices.dart';

const lightId = 'C4:5A:00:11:22:33';
const doserId = 'C4:5A:00:44:55:66';

class FakeLink implements ChihirosLink {
  final written = <List<int>>[];
  final _done = Completer<void>();
  bool closed = false;

  /// The device drops the connection.
  void drop() => _done.complete();

  @override
  Future<void> get done => _done.future;

  @override
  Future<void> write(List<int> bytes) async => written.add(bytes);

  @override
  Future<void> close() async {
    closed = true;
    if (!_done.isCompleted) _done.complete();
  }
}

/// Connects every device to [link], or fails with [error].
class FakeBluetooth {
  FakeBluetooth([FakeLink? link]) : link = link ?? FakeLink();

  FakeLink link;
  Object? error;
  final connected = <String>[];

  Future<ChihirosLink> connect(String id) async {
    connected.add(id);
    if (error case final error?) throw error;
    return link;
  }
}

class FakeScanner implements ChihirosScanner {
  FakeScanner(this.found, {this.error});

  final List<ChihirosAdvert> found;
  final Object? error;
  bool stopped = false;

  @override
  Future<void> scan({
    required void Function(List<ChihirosAdvert> found) onFound,
    Duration duration = Duration.zero,
  }) async {
    if (error case final error?) throw error;
    onFound(found);
  }

  @override
  Future<void> stop() async => stopped = true;
}

class MemoryChihirosStore implements ChihirosStore {
  MemoryChihirosStore([List<ChihirosRecord>? records])
    : records = [...?records];

  List<ChihirosRecord> records;

  @override
  Future<List<ChihirosRecord>> load() async => records;

  @override
  Future<void> save(List<ChihirosRecord> devices) async =>
      records = [...devices];
}
