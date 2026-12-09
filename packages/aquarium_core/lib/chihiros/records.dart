/// Saved Chihiros devices, as the app and the server keep them.
library;

import 'protocol.dart';

/// A saved Chihiros device as kept between launches.
class ChihirosRecord {
  const ChihirosRecord({
    required this.id,
    required this.advertisedName,
    required this.kind,
    this.customName,
  });

  final String id;
  final String advertisedName;
  final ChihirosKind kind;
  final String? customName;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': advertisedName,
    'kind': kind.name,
    if (customName != null) 'customName': customName,
  };

  static ChihirosRecord? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final name = json['name'];
    if (id is! String || name is! String) return null;
    final customName = json['customName'];
    return ChihirosRecord(
      id: id,
      advertisedName: name,
      kind:
          ChihirosKind.fromName(json['kind'] as String?) ??
          ChihirosModel.fromName(name).kind,
      customName: customName is String ? customName : null,
    );
  }
}

/// Keeps the user's Chihiros devices between launches.
abstract interface class ChihirosStore {
  Future<List<ChihirosRecord>> load();
  Future<void> save(List<ChihirosRecord> devices);
}
