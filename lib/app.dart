import 'package:material_ui/material_ui.dart';

import 'core/theme/aether_theme.dart';
import 'features/library/presentation/aether_canvas_screen.dart';

class AetherLibraApp extends StatelessWidget {
  const AetherLibraApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AetherLibra',
      debugShowCheckedModeBanner: false,
      theme: AetherTheme.dark(),
      darkTheme: AetherTheme.dark(),
      themeMode: ThemeMode.dark,
      home: const AetherCanvasScreen(),
    );
  }
}
