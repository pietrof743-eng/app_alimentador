import 'package:flutter/material.dart';

import 'screens/tela_descoberta.dart';

void main() {
  runApp(const AlimentadorApp());
}

class AlimentadorApp extends StatelessWidget {
  const AlimentadorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Alimentador',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
      ),
      home: const TelaDescoberta(),
    );
  }
}
