import 'package:aquarium_checker/chihiros/protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ChihirosCommands', () {
    test('frames a brightness command with a checksum', () {
      final bytes = ChihirosCommands().brightness(3, 80);
      expect(bytes.sublist(0, 8), [90, 1, 7, 0, 1, 7, 3, 80]);
      expect(bytes.last, ChihirosCommands.checksum(bytes.sublist(0, 8)));
      expect(bytes.last, 1 ^ 7 ^ 0 ^ 1 ^ 7 ^ 3 ^ 80);
    });

    test('numbers each command', () {
      final commands = ChihirosCommands();
      expect(commands.autoMode()[4], 1);
      expect(commands.autoMode()[4], 2);
    });

    test('never puts 0x5A inside a frame', () {
      final commands = ChihirosCommands(0x58);
      for (var i = 0; i < 600; i++) {
        final bytes = commands.brightness(i % 4, i % 101);
        expect(bytes.skip(1), isNot(contains(0x5A)), reason: '$bytes');
      }
      expect(ChihirosCommands().brightness(0, 90)[7], 89);
    });

    test('sets the time', () {
      final bytes = ChihirosCommands().setTime(DateTime(2026, 12, 8, 7, 5, 9));
      expect(bytes.sublist(5, 12), [9, 26, 12, 2, 7, 5, 9]);
    });

    test('switches to the schedule', () {
      expect(ChihirosCommands().autoMode().sublist(5, 9), [5, 18, 255, 255]);
    });
  });

  group('ChihirosModel', () {
    test('recognises lights by their advertised name', () {
      final wrgb = ChihirosModel.fromName('DYNWRGB1A2B3C');
      expect(wrgb.name, 'WRGB II');
      expect(wrgb.kind, ChihirosKind.light);
      expect(wrgb.channels, ['Red', 'Green', 'Blue', 'White']);
      expect(ChihirosModel.fromName('DYNA2N0011').name, 'A II');
      expect(ChihirosModel.fromName('DYU600AABB').name, 'Universal WRGB');
    });

    test('guesses other devices', () {
      expect(ChihirosModel.fromName('DYDOSED2A1').kind, ChihirosKind.doser);
      expect(ChihirosModel.fromName('DYCO2X').kind, ChihirosKind.co2);
      final unknown = ChihirosModel.fromName('DYXYZ123');
      expect(unknown.kind, ChihirosKind.other);
      expect(lightChannels(unknown), hasLength(4));
    });

    test('tells Chihiros names from others', () {
      expect(ChihirosModel.looksLikeChihiros('DYNC2N1234'), isTrue);
      expect(ChihirosModel.looksLikeChihiros('Chihiros Doser'), isTrue);
      expect(ChihirosModel.looksLikeChihiros('Pixel Buds'), isFalse);
    });
  });
}
