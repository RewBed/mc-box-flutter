import 'package:flutter/material.dart';

import 'screens/discovery_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const McBoxApp());
}

class McBoxApp extends StatelessWidget {
  const McBoxApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MC Box',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1B6FA8)),
        useMaterial3: true,
      ),
      home: const DiscoveryScreen(),
    );
  }
}
