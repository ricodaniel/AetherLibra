import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../domain/reader_entities.dart';
import '../reader_engine.dart';

/// Motor de cómic (CBZ): páginas a pantalla completa con zoom por gesto.
/// Precarga N-1 / N+1 y libera de la caché de imágenes todo lo que quede a
/// más de dos páginas, manteniendo la memoria constante en cómics enormes.
class ComicEngineView extends StatefulWidget {
  const ComicEngineView({required this.pages, required this.config, super.key});

  final List<String> pages;
  final ReaderEngineConfig config;

  @override
  State<ComicEngineView> createState() => _ComicEngineViewState();
}

class _ComicEngineViewState extends State<ComicEngineView> implements ReaderEngineDelegate {
  late final PageController _pc;
  final TransformationController _tc = TransformationController();
  late int _page;
  bool _zoomed = false;
  final Set<int> _warm = <int>{};
  int _decodeWidth = 1600;

  ReaderEngineConfig get _c => widget.config;

  @override
  void initState() {
    super.initState();
    _page = _c.initial.page.clamp(0, widget.pages.length - 1);
    _pc = PageController(initialPage: _page);
    _c.handle.attach(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final double z = _c.initial.zoomLevel;
      if (_c.restoreExact && z > 1.01 && z < 6) {
        final Size s = context.size ?? Size.zero;
        _tc.value = Matrix4.identity()
          ..translateByDouble(-s.width * (z - 1) / 2, -s.height * (z - 1) * _c.initial.scrollOffsetY, 0, 1)
          ..scaleByDouble(z, z, 1, 1);
        setState(() => _zoomed = true);
      }
      _preload(_page);
      _emit();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final Size s = MediaQuery.sizeOf(context);
    _decodeWidth = (s.width * MediaQuery.devicePixelRatioOf(context)).clamp(800, 2600).round();
  }

  @override
  void dispose() {
    _c.handle.detach(this);
    for (final int i in _warm) {
      _provider(i).evict();
    }
    _pc.dispose();
    _tc.dispose();
    super.dispose();
  }

  ImageProvider<Object> _provider(int i) => ResizeImage(FileImage(File(widget.pages[i])), width: _decodeWidth);

  void _preload(int center) {
    for (final int n in <int>[center - 1, center + 1, center]) {
      if (n >= 0 && n < widget.pages.length && _warm.add(n)) {
        precacheImage(_provider(n), context);
      }
    }
    for (final int n in _warm.where((int n) => (n - center).abs() > 2).toList()) {
      _provider(n).evict();
      _warm.remove(n);
    }
  }

  void _emit() {
    final double scale = _tc.value.getMaxScaleOnAxis();
    final Size s = context.size ?? const Size(1, 1);
    final double ty = -_tc.value.getTranslation().y;
    final double frac = scale <= 1.01 || s.height <= 0 ? 0 : (ty / (s.height * (scale - 1))).clamp(0.0, 1.0);
    _c.onPosition(ReadingPosition(page: _page, totalPages: widget.pages.length, scrollOffsetY: frac, zoomLevel: scale));
  }

  @override
  int get pageCount => widget.pages.length;

  @override
  int get currentPage => _page;

  @override
  bool get supportsText => false;

  @override
  Future<void> goToPage(int page) async {
    if (_pc.hasClients) {
      _pc.jumpToPage(page.clamp(0, widget.pages.length - 1));
    }
  }

  @override
  Future<void> nextPage() async {
    if (_page < widget.pages.length - 1) {
      await _pc.nextPage(duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
    }
  }

  @override
  Future<void> previousPage() async {
    if (_page > 0) {
      await _pc.previousPage(duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
    }
  }

  void _setScale(double z) {
    final Size s = context.size ?? Size.zero;
    final double scale = z.clamp(1, 5);
    _tc.value = Matrix4.identity()
      ..translateByDouble(-s.width * (scale - 1) / 2, -s.height * (scale - 1) / 2, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
    setState(() => _zoomed = scale > 1.01);
    _emit();
  }

  @override
  Future<void> zoomIn() async => _setScale(_tc.value.getMaxScaleOnAxis() + 0.5);

  @override
  Future<void> zoomOut() async => _setScale(_tc.value.getMaxScaleOnAxis() - 0.5);

  @override
  Future<void> resetZoom() async => _setScale(1);

  @override
  Future<String> pageText(int page) async => '';

  @override
  Future<List<SelectedPassage>> selectedPassages() async => const <SelectedPassage>[];

  @override
  String pageLabel(int page) => 'Pág. ${page + 1}';

  @override
  Widget buildThumbnail(BuildContext context, int page, double width) => Image(
        image: ResizeImage(FileImage(File(widget.pages[page])), width: (width * 2).round()),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (BuildContext context, Object e, StackTrace? s) => const SizedBox.shrink(),
      );

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: _c.palette.isDark ? Colors.black : _c.palette.background,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTapUp: (TapUpDetails d) {
          final Size? s = context.size;
          if (s != null) {
            _c.onTap(d.localPosition, s);
          }
        },
        onDoubleTap: () => _setScale(_zoomed ? 1 : 2.2),
        child: PageView.builder(
          controller: _pc,
          physics: _zoomed ? const NeverScrollableScrollPhysics() : const PageScrollPhysics(),
          itemCount: widget.pages.length,
          onPageChanged: (int i) {
            setState(() {
              _page = i;
              _zoomed = false;
            });
            _tc.value = Matrix4.identity();
            _preload(i);
            _emit();
          },
          itemBuilder: (BuildContext context, int i) {
            final Size view = MediaQuery.sizeOf(context);
            if (view.width > view.height) {
              // Horizontal: la viñeta ocupa todo el ancho y se recorre en
              // vertical, en lugar de quedar como una miniatura centrada.
              final ColorFilter? f = _c.palette.documentFilter;
              final Widget wide = Image(
                image: _provider(i),
                width: view.width,
                fit: BoxFit.fitWidth,
                filterQuality: FilterQuality.medium,
                gaplessPlayback: true,
                errorBuilder: (BuildContext context, Object e, StackTrace? s) =>
                    const Center(child: Icon(Icons.broken_image_outlined, size: 48)),
              );
              return SingleChildScrollView(
                child: f == null || _c.palette.isDark ? wide : ColorFiltered(colorFilter: f, child: wide),
              );
            }
            final Widget image = Image(
              image: _provider(i),
              fit: BoxFit.contain,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
              errorBuilder: (BuildContext context, Object e, StackTrace? s) =>
                  const Center(child: Icon(Icons.broken_image_outlined, size: 48)),
            );
            final ColorFilter? filter = _c.palette.documentFilter;
            final Widget content = filter == null || _c.palette.isDark ? image : ColorFiltered(colorFilter: filter, child: image);
            return InteractiveViewer(
              transformationController: i == _page ? _tc : null,
              minScale: 1,
              maxScale: 5,
              onInteractionEnd: (ScaleEndDetails _) {
                setState(() => _zoomed = _tc.value.getMaxScaleOnAxis() > 1.01);
                _emit();
              },
              child: Center(child: content),
            );
          },
        ),
      ),
    );
  }
}
