import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../../core/constants/aether_colors.dart';
import '../../../../core/errors/error_handler.dart';
import '../../../../core/theme/aether_theme.dart';
import '../../../../core/utils/text_match.dart';
import '../../domain/reader_entities.dart';
import '../reader_engine.dart';

/// Motor PDF sobre pdfrx (PDFium). Virtualiza páginas, cachea sólo las
/// visibles y vecinas, y restaura página + desplazamiento + zoom exactos.
class PdfEngineView extends StatefulWidget {
  const PdfEngineView({required this.path, required this.config, super.key});

  final String path;
  final ReaderEngineConfig config;

  @override
  State<PdfEngineView> createState() => _PdfEngineViewState();
}

class _PdfEngineViewState extends State<PdfEngineView> implements ReaderEngineDelegate {
  final PdfViewerController _ctrl = PdfViewerController();
  PdfTextSelection? _selection;
  PdfDocument? _doc;
  bool _ready = false;
  int _pageCount = 0;
  final Map<int, PdfPageText> _texts = <int, PdfPageText>{};
  final Set<int> _loadingTexts = <int>{};
  ReadingPosition? _lastPos;
  bool? _wasLandscape;

  ReaderEngineConfig get _c => widget.config;

  @override
  void initState() {
    super.initState();
    _pageCount = _c.initial.totalPages;
    _c.handle.attach(this);
    _ctrl.addListener(_emit);
  }

  @override
  void didUpdateWidget(PdfEngineView old) {
    super.didUpdateWidget(old);
    if (!identical(old.config.handle, _c.handle)) {
      old.config.handle.detach(this);
      _c.handle.attach(this);
    }
  }

  @override
  void dispose() {
    _ctrl.removeListener(_emit);
    _c.handle.detach(this);
    super.dispose();
  }

  Future<void> _onReady(PdfDocument doc, PdfViewerController controller) async {
    _doc = doc;
    _pageCount = doc.pages.length;
    try {
      if (_c.restoreExact) {
        await _restore();
      } else if (_isLandscape) {
        // En horizontal, "página completa" deja el texto diminuto: se ajusta
        // al ancho para que la lectura sea cómoda desde el primer frame.
        await _fitWidth(page: _c.initial.page, fraction: 0);
      }
    } on Object catch (e, st) {
      GlobalErrorHandler.instance.record(e, st);
    }
    if (mounted) {
      setState(() => _ready = true);
      _emit();
    }
  }

  bool get _isLandscape {
    try {
      final Size s = _ctrl.viewSize;
      return s.width > s.height;
    } on Object {
      return false;
    }
  }

  /// Zoom que hace que la página ocupe el ancho útil de la vista.
  double _fitWidthZoom(int page) {
    final Rect layout = _ctrl.layout.pageLayouts[page.clamp(0, _pageCount - 1)];
    return ((_ctrl.viewSize.width * 0.985) / layout.width).clamp(_ctrl.minScale, _ctrl.maxScale);
  }

  Future<void> _goTo({required int page, required double fraction, required double zoom}) async {
    final int p = page.clamp(0, _pageCount - 1);
    final Rect layout = _ctrl.layout.pageLayouts[p];
    final double y = layout.top + fraction.clamp(0, 1) * layout.height;
    final double visibleW = _ctrl.viewSize.width / zoom;
    final double x = math.max(0, layout.center.dx - visibleW / 2);
    await _ctrl.goToPosition(documentOffset: Offset(x, y), zoom: zoom);
  }

  Future<void> _fitWidth({required int page, required double fraction}) =>
      _goTo(page: page, fraction: fraction, zoom: _fitWidthZoom(page));

  Future<void> _restore() async {
    final int page = _c.initial.page.clamp(0, _pageCount - 1);
    double zoom = _c.initial.zoomLevel.clamp(_ctrl.minScale, _ctrl.maxScale);
    // Un zoom guardado en vertical se ve "lejano" en horizontal: nunca se
    // restaura por debajo del ajuste al ancho cuando el dispositivo está girado.
    if (_isLandscape) {
      zoom = math.max(zoom, _fitWidthZoom(page));
    }
    await _goTo(page: page, fraction: _c.initial.scrollOffsetY, zoom: zoom);
  }

  /// Re-encuadre tras girar el dispositivo o redimensionar la ventana,
  /// conservando página y desplazamiento exactos.
  void _onOrientationChanged() {
    final ReadingPosition? last = _lastPos;
    if (!_ready || last == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 60));
      if (!mounted || !_ctrl.isReady) {
        return;
      }
      try {
        await _fitWidth(page: last.page, fraction: last.scrollOffsetY);
      } on Object catch (e, st) {
        GlobalErrorHandler.instance.record(e, st);
      }
    });
  }

  void _emit() {
    if (!_ready || !_ctrl.isReady) {
      return;
    }
    try {
      final int page = (_ctrl.pageNumber ?? 1).clamp(1, _pageCount);
      final Rect layout = _ctrl.layout.pageLayouts[page - 1];
      final Rect visible = _ctrl.visibleRect;
      final double frac = layout.height <= 0 ? 0 : ((visible.top - layout.top) / layout.height).clamp(0.0, 1.0);
      final ReadingPosition pos = ReadingPosition(
        page: page - 1,
        totalPages: _pageCount,
        scrollOffsetY: frac,
        zoomLevel: _ctrl.currentZoom,
      );
      _lastPos = pos;
      _c.onPosition(pos);
    } on Object {
      // Layout aún no disponible: se reintenta en el próximo cambio.
    }
  }

  // ------------------------------------------------------------ Subrayados

  void _ensureText(PdfPage page) {
    final int n = page.pageNumber;
    if (_texts.containsKey(n) || _loadingTexts.contains(n)) {
      return;
    }
    _loadingTexts.add(n);
    page.loadStructuredText().then((PdfPageText t) {
      _texts[n] = t;
      _loadingTexts.remove(n);
      if (mounted) {
        setState(() {});
      }
    }, onError: (Object _) {
      _loadingTexts.remove(n);
    });
  }

  void _paintHighlights(Canvas canvas, Rect pageRect, PdfPage page) {
    final List<AnnotationEntity> anns = _c.annotations
        .where((AnnotationEntity a) =>
            a.pageNumber == page.pageNumber - 1 && a.kind != AnnotationKind.bookmark && a.selectedText.isNotEmpty)
        .toList();
    if (anns.isEmpty) {
      return;
    }
    final PdfPageText? text = _texts[page.pageNumber];
    if (text == null) {
      _ensureText(page);
      return;
    }
    for (final AnnotationEntity a in anns) {
      final List<Rect> lines = _highlightGeometry(a, text, page);
      if (lines.isEmpty) {
        continue;
      }
      final Paint paint = Paint()
        ..color = _hex(a.colorHex).withValues(alpha: 0.42)
        ..blendMode = BlendMode.multiply;
      // Por fotograma sólo se escalan unos pocos rectángulos (uno por línea),
      // con el mismo factor uniforme que usa pdfrx (alto vista / alto página).
      final double s = pageRect.height / page.height;
      for (final Rect n in lines) {
        canvas.drawRect(
          Rect.fromLTRB(
            pageRect.left + n.left * s,
            pageRect.top + n.top * s,
            pageRect.left + n.right * s,
            pageRect.top + n.bottom * s,
          ).inflate(0.6),
          paint,
        );
      }
    }
  }

  /// Rectángulos (en puntos de la página, origen arriba-izquierda) de un
  /// subrayado, fusionados por línea. Se calcula una única vez por subrayado y versión:
  /// antes se recorría el texto completo de la página en cada fotograma, lo
  /// que volvía el visor muy lento al acumular subrayados.
  final Map<String, List<Rect>> _geometryCache = <String, List<Rect>>{};

  List<Rect> _highlightGeometry(AnnotationEntity a, PdfPageText text, PdfPage page) {
    final String key = '${a.id}|${a.updatedAt.millisecondsSinceEpoch}|${page.pageNumber}';
    final List<Rect>? cached = _geometryCache[key];
    if (cached != null) {
      return cached;
    }
    final List<Rect> out = <Rect>[];
    final (int, int)? range = TextMatch.findNormalized(text.fullText, a.selectedText);
    if (range != null) {
      Rect? line;
      for (int i = range.$1; i < range.$2 && i < text.charRects.length; i++) {
        final Rect r = text.charRects[i].toRect(page: page);
        if (r.width <= 0 || r.height <= 0) {
          continue;
        }
        final Rect? cur = line;
        final bool sameLine = cur != null &&
            (r.center.dy - cur.center.dy).abs() < cur.height * 0.6 &&
            r.left <= cur.right + cur.height * 1.5;
        if (sameLine) {
          line = cur.expandToInclude(r);
        } else {
          if (cur != null) {
            out.add(cur);
          }
          line = r;
        }
      }
      if (line != null) {
        out.add(line);
      }
    }
    if (_geometryCache.length > 400) {
      _geometryCache.clear();
    }
    return _geometryCache[key] = out;
  }

  // ------------------------------------------------------------ Delegado

  @override
  int get pageCount => _pageCount;

  @override
  int get currentPage => ((_ctrl.isReady ? _ctrl.pageNumber : null) ?? (_c.initial.page + 1)) - 1;

  @override
  bool get supportsText => true;

  @override
  Future<void> goToPage(int page) async {
    if (!_ctrl.isReady) {
      return;
    }
    await _ctrl.goToPage(pageNumber: page + 1, anchor: PdfPageAnchor.top);
  }

  @override
  Future<void> nextPage() => goToPage((currentPage + 1).clamp(0, _pageCount - 1));

  @override
  Future<void> previousPage() => goToPage((currentPage - 1).clamp(0, _pageCount - 1));

  @override
  Future<void> zoomIn() async => _ctrl.isReady ? _ctrl.zoomUp() : null;

  @override
  Future<void> zoomOut() async => _ctrl.isReady ? _ctrl.zoomDown() : null;

  @override
  Future<void> resetZoom() async {
    if (_ctrl.isReady) {
      await _ctrl.goTo(_ctrl.calcMatrixFitWidthForPage(pageNumber: currentPage + 1));
    }
  }

  @override
  Future<String> pageText(int page) async {
    final PdfDocument? d = _doc;
    if (d == null || page < 0 || page >= d.pages.length) {
      return '';
    }
    final PdfPageRawText? t = await d.pages[page].loadText();
    return t?.fullText ?? '';
  }

  @override
  Future<List<SelectedPassage>> selectedPassages() async {
    final PdfTextSelection? s = _selection;
    if (s == null || !s.hasSelectedText) {
      return const <SelectedPassage>[];
    }
    return _passagesOf(await s.getSelectedTextRanges());
  }

  /// Agrupa la selección por página: cada subrayado se guarda en la página
  /// donde está el texto (no en la que ocupa la parte alta de la pantalla).
  static List<SelectedPassage> _passagesOf(List<PdfPageTextRange> ranges) {
    final Map<int, StringBuffer> byPage = <int, StringBuffer>{};
    for (final PdfPageTextRange r in ranges) {
      byPage.putIfAbsent(r.pageNumber - 1, StringBuffer.new).write(r.text);
    }
    final List<int> pages = byPage.keys.toList()..sort();
    return <SelectedPassage>[
      for (final int p in pages)
        if (byPage[p].toString().trim().isNotEmpty) (page: p, text: byPage[p].toString().trim()),
    ];
  }

  /// Botones "Subrayar" y "Nota" en el menú de selección del PDF. En el
  /// celular es la única forma fiable: tocar la pantalla para abrir el HUD
  /// borraba la selección antes de poder subrayarla.
  void _addAnnotateItems(PdfViewerContextMenuBuilderParams params, List<ContextMenuButtonItem> items) {
    final PdfTextSelectionDelegate sel = params.textSelectionDelegate;
    if (!params.isTextSelectionEnabled || !sel.hasSelectedText) {
      return;
    }
    Future<void> annotate({required bool asNote}) async {
      final List<SelectedPassage> passages = _passagesOf(await sel.getSelectedTextRanges());
      params.dismissContextMenu();
      await sel.clearTextSelection();
      if (passages.isNotEmpty) {
        _c.onAnnotateSelection(passages, asNote: asNote);
      }
    }

    items
      ..add(ContextMenuButtonItem(label: 'Subrayar', onPressed: () => unawaited(annotate(asNote: false))))
      ..add(ContextMenuButtonItem(label: 'Nota', onPressed: () => unawaited(annotate(asNote: true))));
  }

  @override
  String pageLabel(int page) => 'Pág. ${page + 1}';

  @override
  Widget buildThumbnail(BuildContext context, int page, double width) {
    final PdfDocument? d = _doc;
    if (d == null) {
      return const ColoredBox(color: AetherColors.carbonRaised);
    }
    return PdfPageView(document: d, pageNumber: page + 1, maximumDpi: 36, backgroundColor: Colors.white);
  }

  @override
  Widget build(BuildContext context) {
    final ReaderPalette palette = _c.palette;
    final Widget viewer = PdfViewer.file(
      widget.path,
      controller: _ctrl,
      initialPageNumber: (_c.initial.page + 1).clamp(1, 1 << 20),
      params: PdfViewerParams(
        // El fondo se pinta en "día" y el ColorFilter lo lleva al perfil activo.
        backgroundColor: ReaderPalette.day.background,
        enableKeyboardNavigation: false,
        onViewerReady: _onReady,
        onPageChanged: (int? _) => _emit(),
        onInteractionEnd: (ScaleEndDetails _) => _emit(),
        textSelectionParams: PdfTextSelectionParams(
          onTextSelectionChange: (PdfTextSelection s) => _selection = s,
        ),
        customizeContextMenuItems: _addAnnotateItems,
        pagePaintCallbacks: <PdfViewerPagePaintCallback>[_paintHighlights],
        pageDropShadow: const BoxShadow(color: Color(0x33000000), blurRadius: 10, offset: Offset(0, 3)),
        onGeneralTap: (BuildContext ctx, PdfViewerController c, PdfViewerGeneralTapHandlerDetails d) {
          if (d.type == PdfViewerGeneralTapType.tap) {
            final Size? size = context.size;
            if (size != null) {
              _c.onTap(d.localPosition, size);
            }
          }
          return false;
        },
        loadingBannerBuilder: (BuildContext context, int bytes, int? total) => const SizedBox.shrink(),
        errorBannerBuilder: (BuildContext context, Object error, StackTrace? st, PdfDocumentRef ref) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('No se pudo abrir el PDF:\n$error', textAlign: TextAlign.center, style: const TextStyle(color: Colors.black87)),
          ),
        ),
      ),
    );
    final ColorFilter? filter = palette.documentFilter;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final bool landscape = c.maxWidth > c.maxHeight;
        if (_wasLandscape != null && _wasLandscape != landscape) {
          _onOrientationChanged();
        }
        _wasLandscape = landscape;
        return ColoredBox(
          color: palette.background,
          child: AnimatedOpacity(
            opacity: _ready ? 1 : 0,
            duration: const Duration(milliseconds: 140),
            child: filter == null ? viewer : ColorFiltered(colorFilter: filter, child: viewer),
          ),
        );
      },
    );
  }
}

Color _hex(String hex) {
  final String h = hex.replaceFirst('#', '');
  return Color(int.tryParse(h.length == 6 ? 'FF$h' : h, radix: 16) ?? 0xFFFFE066);
}
