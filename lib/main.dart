import 'package:material_ui/material_ui.dart';

import 'devices.dart';

void main() {
  runApp(const AquariumCheckerApp());
}

class AquariumCheckerApp extends StatelessWidget {
  const AquariumCheckerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Aquarium Checker',
      theme: ThemeData(colorSchemeSeed: Colors.teal),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Aquarium Checker')),
      body: ListView(
        children: [
          for (final brand in DeviceBrand.values)
            ListTile(
              leading: const Icon(Icons.water),
              title: Text(brand.displayName),
              subtitle: Text('Connects over ${brand.connection.label}'),
            ),
        ],
      ),
    );
  }
}
