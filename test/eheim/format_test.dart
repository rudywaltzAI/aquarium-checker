import 'package:aquarium_checker/eheim/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('formats the running time in years, hours and minutes', () {
    expect(formatRunningTime(45), '45 min');
    expect(formatRunningTime(125), '2 h 5 min');
    expect(formatRunningTime(365 * 24 * 60), '1 y 0 h 0 min');
    expect(
      formatRunningTime(2 * 365 * 24 * 60 + 2345 * 60 + 12),
      '2 y 2345 h 12 min',
    );
  });

  test('formats a date', () {
    expect(formatDate(DateTime(2027, 1, 14, 9)), '14 Jan 2027');
    expect(formatDate(DateTime(2026, 12, 8)), '8 Dec 2026');
  });
}
