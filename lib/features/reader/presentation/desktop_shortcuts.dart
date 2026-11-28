import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/aether_colors.dart';

/// Acciones del visor accesibles por teclado (Windows).
final class ReaderShortcutActions {
  const ReaderShortcutActions({
    required this.next,
    required this.previous,
    required this.first,
    required this.last,
    required this.zoomIn,
    required this.zoomOut,
    required this.resetZoom,
    required this.toggleHud,
    required this.escape,
    required this.bookmark,
    required this.highlight,
    required this.note,
    required this.tts,
    required this.pomodoro,
    required this.cyclePalette,
    required this.exportExcel,
    required this.annotations,
  });

  final VoidCallback next;
  final VoidCallback previous;
  final VoidCallback first;
  final VoidCallback last;
  final VoidCallback zoomIn;
  final VoidCallback zoomOut;
  final VoidCallback resetZoom;
  final VoidCallback toggleHud;
  final VoidCallback escape;
  final VoidCallback bookmark;
  final VoidCallback highlight;
  final VoidCallback note;
  final VoidCallback tts;
  final VoidCallback pomodoro;
  final VoidCallback cyclePalette;
  final VoidCallback exportExcel;
  final VoidCallback annotations;
}

/// Mapa de atajos del visor. Envuelve al motor con un nodo de foco propio
/// para que las teclas lleguen aunque el documento tenga el foco.
class DesktopShortcuts extends StatelessWidget {
  const DesktopShortcuts({required this.actions, required this.child, super.key});

  final ReaderShortcutActions actions;
  final Widget child;

  static const List<(String, String)> legend = <(String, String)>[
    ('→ / AvPág / Espacio', 'Página siguiente'),
    ('← / RePág / Mayús+Espacio', 'Página anterior'),
    ('Inicio / Fin', 'Primera / última página'),
    ('Ctrl + / Ctrl − / Ctrl 0', 'Zoom / tamaño de letra'),
    ('H', 'Mostrar / ocultar HUD'),
    ('Ctrl+B', 'Marcador'),
    ('Ctrl+M', 'Subrayar selección'),
    ('Ctrl+N', 'Nota'),
    ('Ctrl+L', 'Lista de notas'),
    ('T', 'Lectura en voz alta'),
    ('P', 'Pomodoro'),
    ('F', 'Cambiar perfil cromático'),
    ('Ctrl+E', 'Exportar a Excel'),
    ('Esc', 'Ocultar HUD / salir'),
  ];

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowRight): actions.next,
        const SingleActivator(LogicalKeyboardKey.arrowDown): actions.next,
        const SingleActivator(LogicalKeyboardKey.pageDown): actions.next,
        const SingleActivator(LogicalKeyboardKey.space): actions.next,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): actions.previous,
        const SingleActivator(LogicalKeyboardKey.arrowUp): actions.previous,
        const SingleActivator(LogicalKeyboardKey.pageUp): actions.previous,
        const SingleActivator(LogicalKeyboardKey.space, shift: true): actions.previous,
        const SingleActivator(LogicalKeyboardKey.home): actions.first,
        const SingleActivator(LogicalKeyboardKey.end): actions.last,
        const SingleActivator(LogicalKeyboardKey.equal, control: true): actions.zoomIn,
        const SingleActivator(LogicalKeyboardKey.add, control: true): actions.zoomIn,
        const SingleActivator(LogicalKeyboardKey.numpadAdd, control: true): actions.zoomIn,
        const SingleActivator(LogicalKeyboardKey.minus, control: true): actions.zoomOut,
        const SingleActivator(LogicalKeyboardKey.numpadSubtract, control: true): actions.zoomOut,
        const SingleActivator(LogicalKeyboardKey.digit0, control: true): actions.resetZoom,
        const SingleActivator(LogicalKeyboardKey.keyH): actions.toggleHud,
        const SingleActivator(LogicalKeyboardKey.escape): actions.escape,
        const SingleActivator(LogicalKeyboardKey.keyB, control: true): actions.bookmark,
        const SingleActivator(LogicalKeyboardKey.keyM, control: true): actions.highlight,
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): actions.note,
        const SingleActivator(LogicalKeyboardKey.keyL, control: true): actions.annotations,
        const SingleActivator(LogicalKeyboardKey.keyT): actions.tts,
        const SingleActivator(LogicalKeyboardKey.keyP): actions.pomodoro,
        const SingleActivator(LogicalKeyboardKey.keyF): actions.cyclePalette,
        const SingleActivator(LogicalKeyboardKey.keyE, control: true): actions.exportExcel,
      },
      child: Focus(autofocus: true, child: child),
    );
  }

  static Future<void> showLegend(BuildContext context) => showDialog<void>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: const Text('Atajos de teclado'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (final (String keys, String what) in legend)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: <Widget>[
                        SizedBox(
                          width: 200,
                          child: Text(keys, style: const TextStyle(fontWeight: FontWeight.w700, color: AetherColors.cyan)),
                        ),
                        Expanded(child: Text(what)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          actions: <Widget>[TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cerrar'))],
        ),
      );
}
