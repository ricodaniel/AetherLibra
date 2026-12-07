import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/aether_colors.dart';
import '../../../core/constants/aether_metrics.dart';
import '../../../core/database/settings_store.dart';
import '../../../core/di/providers.dart';
import '../../sync/presentation/aether_sync_hub_screen.dart';
import '../../sync/presentation/sync_controllers.dart';
import '../data/book_import_service.dart';
import 'library_actions.dart';
import 'library_state.dart';
import 'sections/import_search_section.dart';
import 'sections/library_section.dart';
import 'sections/now_reading_section.dart';
import 'widgets/book_preview_panel.dart';
import 'widgets/floating_command_dock.dart';

/// Pantalla raíz "Aether Canvas".
///
/// * `< 900 px` → Navegación espacial de una mano (contenido + dock inferior).
/// * `> 900 px` → Espacio dividido multi-panel con vista previa instantánea.
class AetherCanvasScreen extends ConsumerStatefulWidget {
  const AetherCanvasScreen({super.key});

  @override
  ConsumerState<AetherCanvasScreen> createState() => _AetherCanvasScreenState();
}

class _AetherCanvasScreenState extends ConsumerState<AetherCanvasScreen> {
  final FocusNode _librarySearch = FocusNode(debugLabel: 'library-search');
  final FocusNode _globalSearch = FocusNode(debugLabel: 'global-search');
  StreamSubscription<ImportReport>? _watchSub;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    unawaited(_startServices());
  }

  Future<void> _startServices() async {
    // LRU de portadas al arrancar (isolate).
    unawaited(ref.read(coverServiceProvider).enforceCacheBudget());
    // Una sola vez: títulos legibles para los libros importados antes.
    unawaited(ref.read(titleServiceProvider).refreshLibraryOnce(ref.read(settingsProvider)));
    if (Platform.isAndroid) {
      // Celular emparejado: sincronización en vivo con el PC desde el arranque.
      unawaited(ref.read(liveSyncProvider.notifier).startIfPaired());
      return;
    }
    if (!Platform.isWindows) {
      return;
    }
    // PC: el servidor AetherSync vuelve a levantarse si estaba activo.
    unawaited(ref.read(syncServerProvider.notifier).startIfEnabled());
    final String? folder = await ref.read(settingsProvider).get(SettingsStore.watchedFolderKey);
    _watchSub = ref.read(folderWatcherProvider).reports.listen((ImportReport r) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('Carpeta vigilada: ${r.summary}')));
      }
    });
    if (folder != null && Directory(folder).existsSync()) {
      await ref.read(folderWatcherProvider).start(folder, initialScan: true);
    }
  }

  @override
  void dispose() {
    unawaited(_watchSub?.cancel());
    _librarySearch.dispose();
    _globalSearch.dispose();
    super.dispose();
  }

  void _select(CanvasSection s) => ref.read(canvasSectionProvider.notifier).select(s);

  Map<ShortcutActivator, VoidCallback> get _shortcuts => <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.digit1, control: true): () => _select(CanvasSection.nowReading),
        const SingleActivator(LogicalKeyboardKey.digit2, control: true): () => _select(CanvasSection.library),
        const SingleActivator(LogicalKeyboardKey.digit3, control: true): () => _select(CanvasSection.sync),
        const SingleActivator(LogicalKeyboardKey.digit4, control: true): () => _select(CanvasSection.importSearch),
        const SingleActivator(LogicalKeyboardKey.keyO, control: true): () => LibraryActions.importFiles(context, ref),
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
          _select(CanvasSection.library);
          WidgetsBinding.instance.addPostFrameCallback((_) => _librarySearch.requestFocus());
        },
        const SingleActivator(LogicalKeyboardKey.keyF, control: true, shift: true): () {
          _select(CanvasSection.importSearch);
          WidgetsBinding.instance.addPostFrameCallback((_) => _globalSearch.requestFocus());
        },
      };

  @override
  Widget build(BuildContext context) {
    final CanvasSection section = ref.watch(canvasSectionProvider);
    final ImportProgressState importing = ref.watch(importProgressProvider);
    Widget body = LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        // Un teléfono girado supera los 900 px de ancho pero no tiene alto
        // para el Split-View: sólo se activa con espacio real en ambos ejes.
        final bool wide = c.maxWidth > AetherMetrics.splitViewBreakpoint && c.maxHeight > 560;
        final Widget sections = IndexedStack(
          index: section.index,
          children: <Widget>[
            NowReadingSection(wide: wide),
            LibrarySection(wide: wide, searchFocus: _librarySearch),
            const AetherSyncHubScreen(),
            ImportSearchSection(wide: wide, searchFocus: _globalSearch),
          ],
        );
        final Widget main = Stack(
          children: <Widget>[
            Positioned.fill(child: sections),
            Positioned(
              left: 0,
              right: 0,
              bottom: 18 + MediaQuery.paddingOf(context).bottom,
              child: Center(
                child: FloatingCommandDock(selected: section, onSelected: _select, wide: wide),
              ),
            ),
            if (importing.active)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: LinearProgressIndicator(
                  value: importing.total == 0 ? null : importing.done / importing.total,
                  minHeight: 3,
                ),
              ),
          ],
        );
        if (!wide) {
          return main;
        }
        final String? selected = ref.watch(selectedBookIdProvider);
        return Row(
          children: <Widget>[
            Expanded(child: main),
            AnimatedContainer(
              duration: AetherMetrics.medium,
              curve: Curves.easeOutCubic,
              width: section == CanvasSection.sync ? 0 : AetherMetrics.previewPanelWidth,
              child: section == CanvasSection.sync
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(0, 14, 14, 14),
                      child: BookPreviewPanel(
                        key: ValueKey<String?>(selected),
                        bookId: selected,
                        onClose: selected == null ? null : () => ref.read(selectedBookIdProvider.notifier).select(null),
                      ),
                    ),
            ),
          ],
        );
      },
    );

    if (Platform.isWindows) {
      body = DropTarget(
        onDragEntered: (_) => setState(() => _dragging = true),
        onDragExited: (_) => setState(() => _dragging = false),
        onDragDone: (DropDoneDetails d) {
          setState(() => _dragging = false);
          final List<String> paths = <String>[for (final DropItem f in d.files) f.path];
          if (paths.isNotEmpty) {
            unawaited(LibraryActions.importPaths(context, ref, paths));
          }
        },
        child: Stack(
          children: <Widget>[
            Positioned.fill(child: body),
            if (_dragging) const Positioned.fill(child: IgnorePointer(child: _DropOverlay())),
          ],
        ),
      );
    }

    return CallbackShortcuts(
      bindings: _shortcuts,
      child: Focus(
        autofocus: true,
        child: Scaffold(backgroundColor: AetherColors.carbon, body: body),
      ),
    );
  }
}

class _DropOverlay extends StatelessWidget {
  const _DropOverlay();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AetherColors.petrol.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(AetherMetrics.radiusXL),
        border: Border.all(color: AetherColors.cyan, width: 2),
      ),
      child: const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.file_download_rounded, size: 64, color: AetherColors.cyan),
            SizedBox(height: 12),
            Text('Suelta para importar', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          ],
        ),
      ),
    );
  }
}
