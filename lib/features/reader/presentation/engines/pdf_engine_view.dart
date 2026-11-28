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
    if (_c.restoreExact) {
      try {
        await _restore();
      } on Object catch (e, st) {
        GlobalErrorHandler.instance.record(e, st);
      }
    }
    if (mounted) {
      setState(() => _ready = true);
      _emit();
    }
  }

  Future<void> _restore() async {
    final int page = (_c.initial.page + 1).clamp(1, _pageCount);
    final Rect layout = _ctrl.layout.pageLayouts[page - 1];
    final double zoom = _c.initial.zoomLevel.clamp(_ctrl.minScale, _ctrl.maxScale);
    final double y = layout.top + _c.initial.scrollOffsetY.clamp(0, 1) * layout.height;
    final double visibleW = _ctrl.viewSize.width / zoom;
    final double x = math.max(0, layout.center.dx - visibleW / 2);
    await _ctrl.goToPosition(documentOffset: Offset(x, y), zoom: zoom);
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
      _c.onPosition(ReadingPosition(
        page: page - 1,
        totalPages: _pageCount,
        scrollOffsetY: frac,
        zoomLevel: _ctrl.currentZoom,
      ));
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
      final (int, int)? range = TextMatch.findNormalized(text.fullText, a.selectedText);
      if (range == null) {
        continue;
      }
      final Paint paint = Paint()
        ..color = _hex(a.colorHex).withValues(alpha: 0.42)
        ..blendMode = BlendMode.multiply;
      for (int i = range.$1; i < range.$2 && i < text.charRects.length; i++) {
        final Rect r = text.charRects[i].toRect(page: page, scaledPageSize: pageRect.size).translate(pageRect.left, pageRect.top);
        canvas.drawRect(r.inflate(0.6), paint);
      }
    }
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
  Future<String?> selectedText() async {
    final PdfTextSelection? s = _selection;
    if (s == null || !s.hasSelectedText) {
      return null;
    }
    final String text = await s.getSelectedText();
    return text.trim().isEmpty ? null : text.trim();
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
    return ColoredBox(
      color: palette.background,
      child: AnimatedOpacity(
        opacity: _ready ? 1 : 0,
        duration: const Duration(milliseconds: 140),
        child: filter == null ? viewer : ColorFiltered(colorFilter: filter, child: viewer),
      ),
    );
  }
}

Color _hex(String hex) {
  final String h = hex.replaceFirst('#', '');
  return Color(int.tryParse(h.length == 6 ? 'FF$h' : h, radix: 16) ?? 0xFFFFE066);
}
