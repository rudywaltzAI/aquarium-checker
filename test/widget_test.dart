import 'package:aquarium_checker/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('home page lists the supported brands', (tester) async {
    await tester.pumpWidget(const AquariumCheckerApp());

    expect(find.text('Aquarium Checker'), findsOneWidget);
    expect(find.text('Chihiros'), findsOneWidget);
    expect(find.text('EHEIM'), findsOneWidget);
    expect(find.text('EHEIM professionel 5e 350'), findsOneWidget);
  });
}
