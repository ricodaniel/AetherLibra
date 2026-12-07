import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../core/constants/aether_colors.dart';
import '../../../core/di/app_environment.dart';
import '../../../core/di/providers.dart';
import '../../../core/errors/error_handler.dart';
import '../../../core/isolates/document_parser_worker.dart';
import '../../../core/theme/aether_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/widgets/glass_surface.dart';
import '../../analytics_export/presentation/export_controller.dart';
import '../../library/domain/book_entity.dart';
import '../../library/domain/reading_estimator.dart';
import '../data/atomic_progress_tracker.dart';
import '../data/tts_engine_controller.dart';
import '../domain/reader_entities.dart';
import 'annotations_sheet.dart';
import 'desktop_shortcuts.dart';
import 'engines/comic_engine_view.dart';
import 'engines/pdf_engine_view.dart';
import 'engines/text_engine_view.dart';
import 'gesture_overlay.dart';
import 'pomodoro_pill.dart';
import 'reader_engine.dart';
import 'reader_preferences.dart';
import 'thumbnail_scrubber.dart';

/// Visor inmersivo "Zen HUD": oculta toda la interfaz; un toque central
/// despliega el HUD flotante con herramientas.
class ZenReaderScreen extends ConsumerStatefulWidget {
  const ZenReaderScreen({required this.bookId, super.key});

  final String bookId;

  @override
  ConsumerState<ZenReaderScreen> createState() => _ZenReaderScreenState();
}

sealed class _Loaded {
  const _Loaded();
}

final class _LoadedPdf extends _Loaded {
  const _LoadedPdf(this.path);
  final String path;
}

final class _LoadedText extends _Loaded {
  const _LoadedText(this.doc, {required this.markdown});
  final ParsedDocument doc;
  final bool markdown;
}

final class _LoadedComic extends _Loaded {
  const _LoadedComic(this.pages);
  final List<String> pages;
}

class _ZenReaderScreenState extends ConsumerState<ZenReaderScreen> {
  final ReaderEngineHandle _handle = ReaderEngineHandle();
  final TtsEngineController _tts = TtsEngineController();
  final ValueNotifier<ReadingPosition?> _position = ValueNotifier<ReadingPosition?>(null);

  BookEntity? _book;
  _Loaded? _loaded;
  Object? _error;
  AtomicProgressTracker? _tracker;
  bool _hud = false;
  double _dim = 0;
  Widget? _engineWidget;
  Object? _engineKey;

  @override
  void initState() {
    super.initState();
    _tts.addListener(_onTts);
    unawaited(_open());
    unawaited(WakelockPlus.enable().catchError((Object _) {}));
  }

  Future<void> _open() async {
    try {
      final BookEntity? book = await ref.read(libraryRepositoryProvider).getBook(widget.bookId);
      if (book == null) {
        throw StateError('Libro no encontrado');
      }
      final AppEnvironment env = ref.read(appEnvironmentProvider);
      _Loaded loaded;
      switch (book.format) {
        case BookFormat.pdf:
          loaded = _LoadedPdf(await ref.read(zipLoaderProvider).resolveReadablePath(book));
        case BookFormat.cbz:
          loaded = _LoadedComic(await ref.read(zipLoaderProvider).resolveComicPages(book));
        case BookFormat.epub:
        case BookFormat.txt:
        case BookFormat.md:
          final String path = await ref.read(zipLoaderProvider).resolveReadablePath(book);
          final ParsedDocument doc = await DocumentParserWorker.parse(
            path: path,
            format: book.format.id,
            cacheDir: env.documentCacheDir(book.fileHash).path,
            fallbackTitle: book.title,
          );
          loaded = _LoadedText(doc, markdown: book.format == BookFormat.md);
      }
      final ReadingPosition initial = ReadingPosition(
        page: book.currentPage,
        totalPages: book.totalPages,
        scrollOffsetY: book.scrollOffsetY,
        zoomLevel: book.zoomLevel,
      );
      _tracker = AtomicProgressTracker(
        repository: ref.read(progressRepositoryProvider),
        bookId: book.id,
        initial: initial,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _book = book;
        _loaded = loaded;
        _position.value = initial;
      });
      _applySystemUi();
    } on Object catch (e, st) {
      GlobalErrorHandler.instance.record(e, st);
      if (mounted) {
        setState(() => _error = e);
      }
    }
  }

  @override
  void dispose() {
    _tts
      ..removeListener(_onTts)
      ..dispose();
    unawaited(_tracker?.close());
    unawaited(WakelockPlus.disable().catchError((Object _) {}));
    if (Platform.isAndroid) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
    _position.dispose();
    _handle.dispose();
    super.dispose();
  }

  void _applySystemUi() {
    if (!Platform.isAndroid) {
      return;
    }
    unawaited(SystemChrome.setEnabledSystemUIMode(_hud ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky));
  }

  void _onTts() => setState(() {});

  void _onPosition(ReadingPosition p) {
    _position.value = p;
    _tracker?.update(p);
  }

  void _onTap(Offset local, Size size) {
    switch (GestureOverlay.resolve(local, size)) {
      case TapZone.previous:
        unawaited(_handle.previous());
      case TapZone.next:
        unawaited(_handle.next());
      case TapZone.center:
        _toggleHud();
    }
  }

  void _toggleHud() {
    setState(() => _hud = !_hud);
    _applySystemUi();
  }

  int get _page => _position.value?.page ?? 0;

  // ------------------------------------------------------------ Acciones

  Future<void> _toggleBookmark() async {
    final BookEntity? b = _book;
    if (b == null) {
      return;
    }
    final List<AnnotationEntity> anns = ref.read(annotationsForBookProvider(b.id)).value ?? const <AnnotationEntity>[];
    final AnnotationEntity? existing =
        anns.where((AnnotationEntity a) => a.kind == AnnotationKind.bookmark && a.pageNumber == _page).firstOrNull;
    if (existing != null) {
      await ref.read(annotationRepositoryProvider).softDelete(existing.id);
      _toast('Marcador eliminado');
      return;
    }
    final DateTime now = DateTime.now();
    await ref.read(annotationRepositoryProvider).upsert(AnnotationEntity(
          id: const Uuid().v4(),
          bookId: b.id,
          pageNumber: _page,
          kind: AnnotationKind.bookmark,
          selectedText: _handle.pageLabel(_page),
          colorHex: '#FFB547',
          createdAt: now,
          updatedAt: now,
        ));
    _toast('Página marcada');
  }

  /// Guarda el subrayado/nota en la base de datos local. Cada fragmento va
  /// en la página donde está su texto, así se vuelve a pintar al reabrir el
  /// libro y viaja al otro dispositivo por AetherSync (las anotaciones se
  /// sincronizan en vivo con su página y su color).
  Future<void> _annotate(List<SelectedPassage> passages, {required bool asNote}) async {
    final BookEntity? b = _book;
    if (b == null) {
      return;
    }
    final List<SelectedPassage> parts =
        passages.where((SelectedPassage p) => p.text.trim().isNotEmpty).toList(growable: false);
    String note = '';
    if (asNote) {
      final String quoted = parts.map((SelectedPassage p) => p.text).join(' ');
      final String? res = await showNoteEditor(context, quoted: quoted);
      if (res == null || (res.isEmpty && quoted.isEmpty)) {
        return;
      }
      note = res;
    } else if (parts.isEmpty) {
      _toast('Mantén pulsado el texto para seleccionarlo y elige "Subrayar"');
      return;
    }
    final DateTime now = DateTime.now();
    final String color = colorToHex(AetherColors.highlightPalette[ref.read(highlightColorProvider)]);
    final AnnotationRepository repo = ref.read(annotationRepositoryProvider);
    if (parts.isEmpty) {
      // Nota suelta sin texto seleccionado: en la página actual.
      await repo.upsert(AnnotationEntity(
        id: const Uuid().v4(),
        bookId: b.id,
        pageNumber: _page,
        kind: AnnotationKind.note,
        noteContent: note,
        colorHex: color,
        createdAt: now,
        updatedAt: now,
      ));
    }
    for (int i = 0; i < parts.length; i++) {
      // Una nota que cruza páginas: el texto de la nota va en el primer
      // fragmento y el resto queda subrayado con el mismo color.
      final bool isNote = asNote && i == 0;
      await repo.upsert(AnnotationEntity(
        id: const Uuid().v4(),
        bookId: b.id,
        pageNumber: parts[i].page,
        kind: isNote ? AnnotationKind.note : AnnotationKind.highlight,
        selectedText: parts[i].text,
        noteContent: isNote ? note : '',
        colorHex: color,
        createdAt: now,
        updatedAt: now,
      ));
    }
    _toast(asNote ? 'Nota guardada' : 'Subrayado guardado');
  }

  Future<void> _highlightSelection() async => _annotate(await _handle.selectedPassages(), asNote: false);

  Future<void> _noteSelection() async => _annotate(await _handle.selectedPassages(), asNote: true);

  Future<void> _toggleTts() async {
    if (!_handle.supportsText) {
      _toast('Este formato no contiene texto para leer en voz alta');
      return;
    }
    switch (_tts.state) {
      case TtsState.speaking:
        await _tts.pause();
      case TtsState.paused:
        await _tts.resume();
      case TtsState.idle:
        _tts.onPageFinished = () async {
          final int next = _page + 1;
          if (next >= _handle.pageCount || !mounted) {
            await _tts.stop();
            return;
          }
          await _handle.goToPage(next);
          await _tts.speak(await _handle.pageText(next));
        };
        await _tts.speak(await _handle.pageText(_page));
    }
  }

  void _toast(String msg) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(milliseconds: 1600)));
  }

  void _openAnnotations() {
    final BookEntity? b = _book;
    if (b != null) {
      unawaited(AnnotationsSheet.show(context, bookId: b.id, onJump: _handle.goToPage));
    }
  }

  Future<void> _exit() async {
    await _tracker?.flush();
    if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  ReaderShortcutActions get _shortcuts => ReaderShortcutActions(
        next: () => unawaited(_handle.next()),
        previous: () => unawaited(_handle.previous()),
        first: () => unawaited(_handle.goToPage(0)),
        last: () => unawaited(_handle.goToPage(_handle.pageCount - 1)),
        zoomIn: () => unawaited(_handle.zoomIn()),
        zoomOut: () => unawaited(_handle.zoomOut()),
        resetZoom: () => unawaited(_handle.resetZoom()),
        toggleHud: _toggleHud,
        escape: () => _hud ? _toggleHud() : unawaited(_exit()),
        bookmark: () => unawaited(_toggleBookmark()),
        highlight: () => unawaited(_highlightSelection()),
        note: () => unawaited(_noteSelection()),
        tts: () => unawaited(_toggleTts()),
        pomodoro: ref.read(pomodoroProvider.notifier).toggle,
        cyclePalette: ref.read(readerPaletteProvider.notifier).cycle,
        exportExcel: () => unawaited(ExportController.exportExcel(context, ref, bookId: widget.bookId)),
        annotations: _openAnnotations,
      );

  // ---------------------------------------------------------------- Build

  @override
  Widget build(BuildContext context) {
    final ReaderPalette palette = ref.watch(readerPaletteProvider);
    final BookEntity? book = _book;
    final _Loaded? loaded = _loaded;
    final List<AnnotationEntity> annotations = ref.watch(annotationsForBookProvider(widget.bookId)).value ?? const <AnnotationEntity>[];

    Widget body;
    if (_error != null) {
      body = _ErrorState(error: _error!, onBack: () => Navigator.of(context).maybePop());
    } else if (book == null || loaded == null || _position.value == null) {
      body = Center(child: SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 2.4, color: palette.accent)));
    } else {
      final ReaderEngineConfig config = ReaderEngineConfig(
        initial: ReadingPosition(
          page: book.currentPage,
          totalPages: book.totalPages,
          scrollOffsetY: book.scrollOffsetY,
          zoomLevel: book.zoomLevel,
        ),
        restoreExact: book.lastReadAt != null,
        palette: palette,
        handle: _handle,
        onPosition: _onPosition,
        onTap: _onTap,
        annotations: annotations,
        onAnnotateSelection: (List<SelectedPassage> p, {required bool asNote}) => unawaited(_annotate(p, asNote: asNote)),
      );
      // El motor sólo se reconstruye si cambian el perfil cromático o las
      // anotaciones. Mostrar el HUD, mover el brillo o el TTS reutilizan la
      // misma instancia y Flutter omite todo el subárbol del documento (en
      // PDF, además, evita que pdfrx recalcule la disposición de páginas).
      final Object engineKey = Object.hash(palette, identityHashCode(annotations));
      final Widget engine = (_engineKey == engineKey ? _engineWidget : null) ??
          (_engineWidget = switch (loaded) {
            _LoadedPdf(:final String path) => PdfEngineView(path: path, config: config),
            _LoadedText(:final ParsedDocument doc, :final bool markdown) =>
              TextEngineView(document: doc, markdown: markdown, config: config),
            _LoadedComic(:final List<String> pages) => ComicEngineView(pages: pages, config: config),
          });
      _engineKey = engineKey;
      body = DesktopShortcuts(
        actions: _shortcuts,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: GestureOverlay(
                dim: _dim,
                onDimChanged: (double v) => setState(() => _dim = v),
                child: engine,
              ),
            ),
            _TopHud(
              visible: _hud,
              book: book,
              position: _position,
              handle: _handle,
              annotations: annotations,
              tts: _tts,
              onBack: _exit,
              onBookmark: _toggleBookmark,
              onTts: _toggleTts,
              onAnnotations: _openAnnotations,
            ),
            _BottomHud(
              visible: _hud,
              book: book,
              position: _position,
              handle: _handle,
              dim: _dim,
              onDim: (double v) => setState(() => _dim = v),
              onHighlight: _highlightSelection,
              onNote: _noteSelection,
            ),
            Positioned(
              right: 16,
              top: MediaQuery.paddingOf(context).top + (_hud ? 84 : 12),
              child: const PomodoroPill(),
            ),
          ],
        ),
      );
    }

    return PopScope<Object?>(
      onPopInvokedWithResult: (bool didPop, Object? _) => unawaited(_tracker?.flush()),
      child: Scaffold(backgroundColor: palette.background, body: body),
    );
  }
}

// ======================================================================= HUD

class _TopHud extends ConsumerWidget {
  const _TopHud({
    required this.visible,
    required this.book,
    required this.position,
    required this.handle,
    required this.annotations,
    required this.tts,
    required this.onBack,
    required this.onBookmark,
    required this.onTts,
    required this.onAnnotations,
  });

  final bool visible;
  final BookEntity book;
  final ValueNotifier<ReadingPosition?> position;
  final ReaderEngineHandle handle;
  final List<AnnotationEntity> annotations;
  final TtsEngineController tts;
  final VoidCallback onBack;
  final VoidCallback onBookmark;
  final VoidCallback onTts;
  final VoidCallback onAnnotations;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final double top = MediaQuery.paddingOf(context).top;
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      left: 12,
      right: 12,
      top: visible ? top + 10 : -120,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: visible ? 1 : 0,
        child: IgnorePointer(
          ignoring: !visible,
          child: GlassSurface(
            radius: 22,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: ValueListenableBuilder<ReadingPosition?>(
              valueListenable: position,
              builder: (BuildContext context, ReadingPosition? p, Widget? _) {
                final int page = p?.page ?? 0;
                final bool marked = annotations.any((AnnotationEntity a) => a.kind == AnnotationKind.bookmark && a.pageNumber == page);
                return Row(
                  children: <Widget>[
                    IconButton(tooltip: 'Volver (Esc)', onPressed: onBack, icon: const Icon(Icons.arrow_back_rounded)),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(book.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text(
                            handle.pageLabel(page),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: AetherColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Marcador (Ctrl+B)',
                      onPressed: onBookmark,
                      icon: Icon(marked ? Icons.bookmark_rounded : Icons.bookmark_add_outlined,
                          color: marked ? AetherColors.amber : null),
                    ),
                    IconButton(
                      tooltip: 'Lectura en voz alta (T)',
                      onPressed: onTts,
                      icon: Icon(
                        switch (tts.state) {
                          TtsState.speaking => Icons.pause_circle_rounded,
                          TtsState.paused => Icons.play_circle_rounded,
                          TtsState.idle => Icons.record_voice_over_outlined,
                        },
                        color: tts.isActive ? AetherColors.cyan : null,
                      ),
                    ),
                    if (tts.isActive)
                      IconButton(tooltip: 'Detener voz', onPressed: tts.stop, icon: const Icon(Icons.stop_circle_outlined)),
                    IconButton(
                      tooltip: 'Pomodoro (P)',
                      onPressed: ref.read(pomodoroProvider.notifier).toggle,
                      icon: Icon(Icons.timer_outlined,
                          color: ref.watch(pomodoroProvider).phase == PomodoroPhase.idle ? null : AetherColors.amber),
                    ),
                    IconButton(tooltip: 'Notas (Ctrl+L)', onPressed: onAnnotations, icon: const Icon(Icons.format_list_bulleted_rounded)),
                    PopupMenuButton<String>(
                      tooltip: 'Más',
                      icon: const Icon(Icons.more_vert_rounded),
                      onSelected: (String v) async {
                        switch (v) {
                          case 'xlsx':
                            await ExportController.exportExcel(context, ref, bookId: book.id);
                          case 'md':
                            await ExportController.exportMarkdown(context, ref, bookId: book.id);
                          case 'keys':
                            await DesktopShortcuts.showLegend(context);
                          case 'rate':
                            await tts.setRate(_nextRate(tts.rate));
                        }
                      },
                      itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
                        const PopupMenuItem<String>(value: 'xlsx', child: Text('Exportar a Excel (.xlsx)')),
                        const PopupMenuItem<String>(value: 'md', child: Text('Exportar notas (.md)')),
                        PopupMenuItem<String>(value: 'rate', child: Text('Velocidad de voz: ${_rateLabel(tts.rate)}')),
                        if (!Platform.isAndroid) const PopupMenuItem<String>(value: 'keys', child: Text('Atajos de teclado')),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  static List<double> get _rates => Platform.isAndroid ? <double>[0.35, 0.5, 0.65, 0.8] : <double>[0.7, 1.0, 1.3, 1.6];

  static double _nextRate(double r) {
    final List<double> rs = _rates;
    final int i = rs.indexWhere((double x) => (x - r).abs() < 0.01);
    return rs[(i + 1) % rs.length];
  }

  static String _rateLabel(double r) {
    final List<double> rs = _rates;
    final int i = rs.indexWhere((double x) => (x - r).abs() < 0.01);
    return <String>['Lenta', 'Normal', 'Rápida', 'Muy rápida'][i < 0 ? 1 : i];
  }
}

class _BottomHud extends ConsumerWidget {
  const _BottomHud({
    required this.visible,
    required this.book,
    required this.position,
    required this.handle,
    required this.dim,
    required this.onDim,
    required this.onHighlight,
    required this.onNote,
  });

  final bool visible;
  final BookEntity book;
  final ValueNotifier<ReadingPosition?> position;
  final ReaderEngineHandle handle;
  final double dim;
  final ValueChanged<double> onDim;
  final VoidCallback onHighlight;
  final VoidCallback onNote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final double bottom = MediaQuery.paddingOf(context).bottom;
    final ReaderPalette palette = ref.watch(readerPaletteProvider);
    final int hlIndex = ref.watch(highlightColorProvider);
    final double? pace = ref.watch(bookPaceProvider(book.id)).value;
    return AnimatedPositioned(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      left: 12,
      right: 12,
      bottom: visible ? bottom + 12 : -260,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: visible ? 1 : 0,
        child: IgnorePointer(
          ignoring: !visible,
          child: GlassSurface(
            radius: 24,
            padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
            child: ValueListenableBuilder<ReadingPosition?>(
              valueListenable: position,
              builder: (BuildContext context, ReadingPosition? p, Widget? _) {
                final int page = p?.page ?? 0;
                final int total = handle.pageCount > 0 ? handle.pageCount : (p?.totalPages ?? 0);
                final BookEntity live = book.copyWith(currentPage: page, totalPages: total, scrollOffsetY: p?.scrollOffsetY ?? 0);
                final Duration left = ReadingEstimator.remaining(live, bookPace: pace);
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        children: <Widget>[
                          Text(
                            'Pág. ${page + 1} / $total',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                            ),
                          ),
                          Text('  •  ${Formatters.duration(left, approx: true)} restantes',
                              style: const TextStyle(color: AetherColors.cyan, fontWeight: FontWeight.w600)),
                          const Spacer(),
                          Text(Formatters.percent(p?.progress ?? 0), style: const TextStyle(color: AetherColors.textSecondary)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    ThumbnailScrubber(handle: handle, current: page, count: total),
                    const SizedBox(height: 2),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: <Widget>[
                          for (final ReaderPalette rp in ReaderPalette.values)
                            _PaletteDot(
                              palette: rp,
                              selected: rp == palette,
                              onTap: () => ref.read(readerPaletteProvider.notifier).set(rp),
                            ),
                          const _Sep(),
                          for (int i = 0; i < AetherColors.highlightPalette.length; i++)
                            _ColorDot(
                              color: AetherColors.highlightPalette[i],
                              selected: i == hlIndex,
                              onTap: () => ref.read(highlightColorProvider.notifier).select(i),
                            ),
                          TextButton.icon(
                            onPressed: onHighlight,
                            icon: const Icon(Icons.border_color_rounded, size: 18),
                            label: const Text('Subrayar'),
                          ),
                          TextButton.icon(
                            onPressed: onNote,
                            icon: const Icon(Icons.sticky_note_2_outlined, size: 18),
                            label: const Text('Nota'),
                          ),
                          const _Sep(),
                          IconButton(tooltip: 'Alejar (Ctrl −)', onPressed: handle.zoomOut, icon: const Icon(Icons.zoom_out_rounded)),
                          IconButton(tooltip: 'Ajustar (Ctrl 0)', onPressed: handle.resetZoom, icon: const Icon(Icons.fit_screen_rounded)),
                          IconButton(tooltip: 'Acercar (Ctrl +)', onPressed: handle.zoomIn, icon: const Icon(Icons.zoom_in_rounded)),
                          if (!Platform.isAndroid) ...<Widget>[
                            const _Sep(),
                            const Icon(Icons.brightness_6_rounded, size: 18, color: AetherColors.textSecondary),
                            SizedBox(
                              width: 130,
                              child: Slider(value: 0.85 - dim.clamp(0, 0.85), max: 0.85, onChanged: (double v) => onDim(0.85 - v)),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _Sep extends StatelessWidget {
  const _Sep();

  @override
  Widget build(BuildContext context) =>
      Container(width: 1, height: 22, margin: const EdgeInsets.symmetric(horizontal: 8), color: AetherColors.stroke);
}

class _PaletteDot extends StatelessWidget {
  const _PaletteDot({required this.palette, required this.selected, required this.onTap});

  final ReaderPalette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: palette.label,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          margin: const EdgeInsets.symmetric(horizontal: 4),
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: palette.background,
            shape: BoxShape.circle,
            border: Border.all(color: selected ? AetherColors.cyan : AetherColors.strokeStrong, width: selected ? 2.4 : 1),
          ),
          child: Text('Aa', style: TextStyle(color: palette.foreground, fontSize: 11, fontWeight: FontWeight.w800)),
        ),
      ),
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({required this.color, required this.selected, required this.onTap});

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        margin: const EdgeInsets.symmetric(horizontal: 3),
        width: selected ? 24 : 20,
        height: selected ? 24 : 20,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: selected ? Colors.white : Colors.transparent, width: 2),
          boxShadow: selected ? <BoxShadow>[BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 10)] : null,
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.error, required this.onBack});

  final Object error;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.error_outline_rounded, size: 48, color: AetherColors.danger),
            const SizedBox(height: 14),
            const Text('No se pudo abrir el documento', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text('$error', textAlign: TextAlign.center, style: const TextStyle(color: AetherColors.textSecondary)),
            const SizedBox(height: 18),
            FilledButton(onPressed: onBack, child: const Text('Volver')),
          ],
        ),
      ),
    );
  }
}
