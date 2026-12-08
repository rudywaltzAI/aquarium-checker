/// The Chihiros Bluetooth LE protocol.
///
/// Chihiros devices expose a Nordic UART service: commands are written to
/// its RX characteristic and the device answers on TX. Every command is
/// framed as
///
///     [command, 1, params + 5, msg id high, msg id low, mode, ...params, xor]
///
/// where the last byte is the XOR of every byte after the first. The byte
/// 0x5A (90) marks the start of a frame, so it never appears inside one.
library;

/// The Nordic UART service of Chihiros devices.
const chihirosUartService = '6e400001-b5a3-f393-e0a9-e50e24dcca9e';

/// Commands are written here.
const chihirosUartRx = '6e400002-b5a3-f393-e0a9-e50e24dcca9e';

/// The device notifies its answers here.
const chihirosUartTx = '6e400003-b5a3-f393-e0a9-e50e24dcca9e';

/// The byte that may not appear inside a frame.
const _reserved = 0x5A;

/// What a Chihiros device is, as far as the app is concerned.
enum ChihirosKind {
  light('Light'),
  doser('Dosing pump'),
  co2('CO2 controller'),
  other('Other device');

  const ChihirosKind(this.label);

  final String label;

  static ChihirosKind? fromName(String? name) {
    for (final kind in values) {
      if (kind.name == name) return kind;
    }
    return null;
  }
}

/// A Chihiros model, recognised from the name it advertises over Bluetooth
/// (a model code followed by part of its address, like `DYNWRGB1A2B3C`).
class ChihirosModel {
  const ChihirosModel(this.code, this.name, this.kind, [this.channels]);

  /// The start of the advertised name.
  final String code;
  final String name;
  final ChihirosKind kind;

  /// Names of a light's colour channels, by channel number; null if the
  /// model is not known well enough.
  final List<String>? channels;

  static const _white = ['White'];
  static const _rgb = ['Red', 'Green', 'Blue'];
  static const _rgbw = ['Red', 'Green', 'Blue', 'White'];

  static const known = [
    ChihirosModel('DYNA2N', 'A II', ChihirosKind.light, _white),
    ChihirosModel('DYNA2', 'A II', ChihirosKind.light, _white),
    ChihirosModel('DYNC2N', 'C II', ChihirosKind.light, _white),
    ChihirosModel('DYNCRGP', 'C II RGB', ChihirosKind.light, _rgb),
    ChihirosModel('DYNWRGB', 'WRGB II', ChihirosKind.light, _rgbw),
    ChihirosModel('DYWPRO', 'WRGB II Pro', ChihirosKind.light, _rgbw),
    ChihirosModel('DYU', 'Universal WRGB', ChihirosKind.light, _rgbw),
    ChihirosModel('DYSSD', 'Tiny Terrarium Egg', ChihirosKind.light, [
      'Red',
      'Green',
    ]),
    ChihirosModel('DYZSD', 'Z Light Tiny', ChihirosKind.light, [
      'White',
      'Warm white',
    ]),
    ChihirosModel('DYDOS', 'Dosing pump', ChihirosKind.doser),
  ];

  /// The model whose code starts [advertisedName], else a guess from words
  /// in it, else an unknown Chihiros device.
  static ChihirosModel fromName(String advertisedName) {
    final name = advertisedName.trim().toUpperCase();
    ChihirosModel? best;
    for (final model in known) {
      if (name.startsWith(model.code) &&
          (best == null || model.code.length > best.code.length)) {
        best = model;
      }
    }
    if (best != null) return best;
    final kind = guessKind(name);
    return ChihirosModel(
      '',
      kind == ChihirosKind.other ? 'Chihiros device' : 'Chihiros ${kind.label}',
      kind,
    );
  }

  /// The kind suggested by words in an advertised name.
  static ChihirosKind guessKind(String name) {
    name = name.toUpperCase();
    if (name.contains('DOS')) return ChihirosKind.doser;
    if (name.contains('CO2')) return ChihirosKind.co2;
    if (name.contains('LED') || name.contains('WRGB')) {
      return ChihirosKind.light;
    }
    return ChihirosKind.other;
  }

  /// Whether a Bluetooth device with [advertisedName] looks like a Chihiros
  /// device.
  static bool looksLikeChihiros(String advertisedName) {
    final name = advertisedName.trim().toUpperCase();
    return name.startsWith('DY') || name.contains('CHIHIROS');
  }
}

/// Channel names for a light: the model's, else numbered channels.
List<String> lightChannels(ChihirosModel model) =>
    model.channels ??
    const ['Channel 1', 'Channel 2', 'Channel 3', 'Channel 4'];

/// Builds command frames, numbering each one.
class ChihirosCommands {
  ChihirosCommands([this._messageId = 0]);

  int _messageId;

  /// Sets one colour channel of a light to [level] percent (0 to 100).
  List<int> brightness(int channel, int level) =>
      frame(90, 7, [channel, level.clamp(0, 100)]);

  /// Lets a light follow the schedule saved in it.
  List<int> autoMode() => frame(90, 5, [18, 255, 255]);

  /// Sets the device's clock to [now].
  List<int> setTime(DateTime now) => frame(90, 9, [
    now.year - 2000,
    now.month,
    now.weekday,
    now.hour,
    now.minute,
    now.second,
  ]);

  /// A framed command; parameters equal to the reserved byte are lowered
  /// by one, as the Chihiros app does.
  List<int> frame(int command, int mode, List<int> params) {
    final safe = [for (final p in params) p == _reserved ? p - 1 : p & 0xFF];
    while (true) {
      final id = _nextMessageId();
      final bytes = [
        command,
        1,
        safe.length + 5,
        id >> 8,
        id & 0xFF,
        mode,
        ...safe,
      ];
      final check = checksum(bytes);
      if (check != _reserved) return [...bytes, check];
    }
  }

  int _nextMessageId() {
    do {
      _messageId = (_messageId + 1) & 0xFFFF;
    } while (_messageId == 0 ||
        _messageId >> 8 == _reserved ||
        _messageId & 0xFF == _reserved);
    return _messageId;
  }

  /// XOR of every byte after the first.
  static int checksum(List<int> bytes) {
    var check = 0;
    for (final b in bytes.skip(1)) {
      check ^= b;
    }
    return check;
  }
}
