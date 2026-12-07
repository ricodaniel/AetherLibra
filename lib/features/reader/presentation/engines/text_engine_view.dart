import 'dart:io';

import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/aether_colors.dart';
import '../../../../core/isolates/document_parser_worker.dart';
import '../../../../core/theme/aether_theme.dart';
import '../../../../core/utils/text_match.dart';
import '../../domain/reader_entities.dart';
import '../reader_engine.dart';

/// Motor reflowable para EPUB / TXT / Markdown. Cada sección es una
/// "página"; el desplazamiento dentro de ella se guarda normalizado (0..1) y
/// el zoom se interpreta como escala tipográfica.
class TextEngineView extends StatefulWidget {
  const TextEngineView({required this.document, required this.markdown, required this.config, super.key});

  final ParsedDocument document;
  final bool markdown;
  final ReaderEngineConfig config;

  @override
  State<TextEngineView> createState() => _TextEngineViewState();
}

class _TextEngineViewState extends State<TextEngineView> implements ReaderEngineDelegate {
  final ScrollController _scroll = ScrollController();
  late int _section;
  late double _fontScale;
  bool _positioned = false;
  double _pendingFraction = 0;
  String? _selected;

  ReaderEngineConfig get _c => widget.config;
  List<ParsedSection> get _sections => widget.document.sections;

  @override
  void initState() {
    super.initState();
    _section = _c.initial.page.clamp(0, _sections.length - 1);
    final double z = _c.initial.zoomLevel;
    _fontScale = (z >= 0.6 && z <= 2.6) ? z : 1.0;
    _pendingFraction = _c.restoreExact ? _c.initial.scrollOffsetY.clamp(0, 1) : 0;
    _scroll.addListener(_emit);
    _c.handle.attach(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyPending());
  }

  @override
  void dispose() {
    _c.handle.detach(this);
    _scroll
      ..removeListener(_emit)
      ..dispose();
    super.dispose();
  }

  /// Aplica el desplazamiento pendiente en cuanto existe la métrica real del
  /// contenido; mientras tanto el contenido permanece invisible (sin saltos).
  void _applyPending({int attempt = 0}) {
    if (!mounted) {
      return;
    }
    if (!_scroll.hasClients || !_scroll.position.hasContentDimensions) {
      if (attempt < 30) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _applyPending(attempt: attempt + 1));
      }
      return;
    }
    final double max = _scroll.position.maxScrollExtent;
    _scroll.jumpTo((_pendingFraction * max).clamp(0, max));
    setState(() => _positioned = true);
    _emit();
  }

  void _emit() {
    if (!_positioned || !_scroll.hasClients || !_scroll.position.hasContentDimensions) {
      return;
    }
    final double max = _scroll.position.maxScrollExtent;
    final double frac = max <= 0 ? 1 : (_scroll.offset / max).clamp(0.0, 1.0);
    _c.onPosition(ReadingPosition(
      page: _section,
      totalPages: _sections.length,
      scrollOffsetY: frac,
      zoomLevel: _fontScale,
    ));
  }

  void _showSection(int index, {double fraction = 0}) {
    final int target = index.clamp(0, _sections.length - 1);
    setState(() {
      _section = target;
      _positioned = false;
      _pendingFraction = fraction;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyPending());
  }

  // ------------------------------------------------------------ Delegado

  @override
  int get pageCount => _sections.length;

  @override
  int get currentPage => _section;

  @override
  bool get supportsText => true;

  @override
  Future<void> goToPage(int page) async => _showSection(page);

  @override
  Future<void> nextPage() async {
    if (_scroll.hasClients) {
      final ScrollPosition p = _scroll.position;
      if (p.pixels < p.maxScrollExtent - 4) {
        await _scroll.animateTo((p.pixels + p.viewportDimension * 0.88).clamp(0, p.maxScrollExtent),
            duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
        return;
      }
    }
    if (_section < _sections.length - 1) {
      _showSection(_section + 1);
    }
  }

  @override
  Future<void> previousPage() async {
    if (_scroll.hasClients) {
      final ScrollPosition p = _scroll.position;
      if (p.pixels > 4) {
        await _scroll.animateTo((p.pixels - p.viewportDimension * 0.88).clamp(0, p.maxScrollExtent),
            duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
        return;
      }
    }
    if (_section > 0) {
      _showSection(_section - 1, fraction: 1);
    }
  }

  void _rescale(double scale) {
    final double frac = _scroll.hasClients && _scroll.position.maxScrollExtent > 0
        ? _scroll.offset / _scroll.position.maxScrollExtent
        : 0;
    setState(() {
      _fontScale = scale.clamp(0.7, 2.4);
      _positioned = false;
      _pendingFraction = frac;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyPending());
  }

  @override
  Future<void> zoomIn() async => _rescale(_fontScale + 0.1);

  @override
  Future<void> zoomOut() async => _rescale(_fontScale - 0.1);

  @override
  Future<void> resetZoom() async => _rescale(1);

  @override
  Future<String> pageText(int page) async =>
      page >= 0 && page < _sections.length ? _sections[page].plainText : '';

  @override
  Future<List<SelectedPassage>> selectedPassages() async {
    final String? s = _selected?.trim();
    return (s == null || s.isEmpty) ? const <SelectedPassage>[] : <SelectedPassage>[(page: _section, text: s)];
  }

  @override
  String pageLabel(int page) => page >= 0 && page < _sections.length ? _sections[page].title : '';

  @override
  Widget buildThumbnail(BuildContext context, int page, double width) {
    final ReaderPalette pal = _c.palette;
    return ColoredBox(
      color: pal.background,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('${page + 1}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.accent)),
            const SizedBox(height: 2),
            Expanded(
              child: Text(
                _sections[page].title,
                maxLines: 4,
                overflow: TextOverflow.fade,
                style: TextStyle(fontSize: 7.5, height: 1.15, color: pal.foreground.withValues(alpha: 0.8)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------ Render

  bool? _wasLandscape;

  /// Al girar, el texto se reflowa y el desplazamiento en píxeles deja de
  /// apuntar al mismo párrafo: se conserva la fracción leída y se re-aplica.
  void _handleOrientation(bool landscape) {
    final bool? was = _wasLandscape;
    _wasLandscape = landscape;
    if (was == null || was == landscape || !_positioned) {
      return;
    }
    if (_scroll.hasClients && _scroll.position.hasContentDimensions) {
      final double max = _scroll.position.maxScrollExtent;
      _pendingFraction = max <= 0 ? 0 : (_scroll.offset / max).clamp(0.0, 1.0);
    }
    _positioned = false;
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyPending());
  }

  String get _serif => Platform.isWindows ? 'Georgia' : 'serif';
  String get _mono => Platform.isWindows ? 'Consolas' : 'monospace';

  @override
  Widget build(BuildContext context) {
    final ReaderPalette pal = _c.palette;
    final ParsedSection section = _sections[_section];
    final List<AnnotationEntity> marks = _c.annotations
        .where((AnnotationEntity a) => a.pageNumber == _section && a.kind != AnnotationKind.bookmark && a.selectedText.isNotEmpty)
        .toList();
    final Size view = MediaQuery.sizeOf(context);
    final bool landscape = view.width > view.height;
    // Teléfono girado: la línea de 720 px quedaba como una columna estrecha
    // y lejana. Se agranda la letra y se aprovecha el ancho disponible.
    final bool phoneLandscape = landscape && view.shortestSide < 600;
    _handleOrientation(landscape);
    final double base = 18 * _fontScale * (phoneLandscape ? 1.22 : 1);
    final double columnWidth = phoneLandscape ? view.width : 720;
    final EdgeInsets safe = MediaQuery.paddingOf(context);
    final TextStyle body = TextStyle(
      fontFamily: _serif,
      fontSize: base,
      height: 1.62,
      color: pal.foreground,
      letterSpacing: 0.1,
    );
    final double maxImageH = view.height * (phoneLandscape ? 0.9 : 0.7);

    return ColoredBox(
      color: pal.background,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTapUp: (TapUpDetails d) {
          final Size? s = context.size;
          if (s != null) {
            _c.onTap(d.localPosition, s);
          }
        },
        onHorizontalDragEnd: (DragEndDetails d) {
          final double v = d.primaryVelocity ?? 0;
          if (v < -500) {
            nextPage();
          } else if (v > 500) {
            previousPage();
          }
        },
        child: AnimatedOpacity(
          opacity: _positioned ? 1 : 0,
          duration: const Duration(milliseconds: 120),
          child: SelectionArea(
            onSelectionChanged: (SelectedContent? c) => _selected = c?.plainText,
            contextMenuBuilder: (BuildContext context, SelectableRegionState state) {
              return AdaptiveTextSelectionToolbar.buttonItems(
                anchors: state.contextMenuAnchors,
                buttonItems: <ContextMenuButtonItem>[
                  ...state.contextMenuButtonItems,
                  ContextMenuButtonItem(
                    label: 'Subrayar',
                    onPressed: () {
                      final String? s = _selected?.trim();
                      state.hideToolbar();
                      if (s != null && s.isNotEmpty) {
                        _c.onAnnotateSelection(<SelectedPassage>[(page: _section, text: s)], asNote: false);
                      }
                    },
                  ),
                  ContextMenuButtonItem(
                    label: 'Nota',
                    onPressed: () {
                      final String s = (_selected ?? '').trim();
                      state.hideToolbar();
                      _c.onAnnotateSelection(<SelectedPassage>[(page: _section, text: s)], asNote: true);
                    },
                  ),
                ],
              );
            },
            child: Scrollbar(
              controller: _scroll,
              child: SingleChildScrollView(
                controller: _scroll,
                padding: EdgeInsets.fromLTRB(
                  (phoneLandscape ? 20 : 28) + safe.left,
                  safe.top + (phoneLandscape ? 16 : 36),
                  (phoneLandscape ? 20 : 28) + safe.right,
                  120,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: columnWidth),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Text(
                          '${_section + 1} / ${_sections.length}  ·  ${section.title}',
                          style: TextStyle(fontSize: 12 * _fontScale, color: pal.foreground.withValues(alpha: 0.5), letterSpacing: 1),
                        ),
                        SizedBox(height: 18 * _fontScale),
                        ..._sectionBlocks(section, body, pal, marks, maxImageH),
                        if (section.blocks.isEmpty)
                          Text('(Sección vacía)', style: body.copyWith(color: pal.foreground.withValues(alpha: 0.4))),
                        const SizedBox(height: 40),
                        if (_section < _sections.length - 1)
                          Center(
                            child: TextButton.icon(
                              onPressed: () => _showSection(_section + 1),
                              icon: const Icon(Icons.arrow_downward_rounded),
                              label: Text('Siguiente: ${_sections[_section + 1].title}', overflow: TextOverflow.ellipsis),
                              style: TextButton.styleFrom(foregroundColor: pal.accent),
                            ),
                          )
                        else
                          Center(
                            child: Text('— Fin —', style: body.copyWith(color: pal.foreground.withValues(alpha: 0.45))),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget>? _blocksCache;
  Object? _blocksKey;

  /// Bloques del capítulo memorizados: la búsqueda de subrayados en cada
  /// párrafo sólo se repite si cambian capítulo, notas, tipografía o perfil.
  List<Widget> _sectionBlocks(
    ParsedSection section,
    TextStyle body,
    ReaderPalette pal,
    List<AnnotationEntity> marks,
    double maxImageH,
  ) {
    final Object key = Object.hashAll(<Object?>[
      _section,
      pal,
      body.fontSize,
      maxImageH.round(),
      for (final AnnotationEntity a in marks) ...<Object>[a.id, a.updatedAt, a.colorHex],
    ]);
    final List<Widget>? cached = _blocksCache;
    if (cached != null && key == _blocksKey) {
      return cached;
    }
    _blocksKey = key;
    return _blocksCache = <Widget>[for (final ParsedBlock b in section.blocks) _block(b, body, pal, marks, maxImageH)];
  }

  Widget _block(ParsedBlock b, TextStyle body, ReaderPalette pal, List<AnnotationEntity> marks, double maxImageH) {
    switch (b.type) {
      case ParsedBlockType.heading:
        final double scale = switch (b.level) { 1 => 1.7, 2 => 1.45, 3 => 1.25, _ => 1.1 };
        return Padding(
          padding: EdgeInsets.only(top: body.fontSize! * 0.9, bottom: body.fontSize! * 0.5),
          child: Text.rich(
            _spans(b.text, body.copyWith(fontSize: body.fontSize! * scale, fontWeight: FontWeight.w700, height: 1.25), marks),
          ),
        );
      case ParsedBlockType.paragraph:
        return Padding(
          padding: EdgeInsets.only(bottom: body.fontSize! * 0.85),
          child: Text.rich(_spans(b.text, body, marks), textAlign: TextAlign.justify),
        );
      case ParsedBlockType.listItem:
        return Padding(
          padding: EdgeInsets.only(bottom: body.fontSize! * 0.4, left: body.fontSize!),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('•  ', style: body.copyWith(color: pal.accent)),
              Expanded(child: Text.rich(_spans(b.text, body, marks))),
            ],
          ),
        );
      case ParsedBlockType.quote:
        return Container(
          margin: EdgeInsets.only(bottom: body.fontSize! * 0.85),
          padding: EdgeInsets.only(left: body.fontSize! * 0.9),
          decoration: BoxDecoration(border: Border(left: BorderSide(color: pal.accent.withValues(alpha: 0.6), width: 3))),
          child: Text.rich(_spans(b.text, body.copyWith(fontStyle: FontStyle.italic), marks)),
        );
      case ParsedBlockType.code:
        return Container(
          margin: EdgeInsets.only(bottom: body.fontSize! * 0.85),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: pal.foreground.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(8),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Text(b.text, style: body.copyWith(fontFamily: _mono, fontSize: body.fontSize! * 0.8, height: 1.4)),
          ),
        );
      case ParsedBlockType.image:
        final String? path = b.imagePath;
        if (path == null) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: EdgeInsets.symmetric(vertical: body.fontSize! * 0.6),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxImageH),
            child: Image.file(
              File(path),
              fit: BoxFit.contain,
              cacheWidth: 1400,
              filterQuality: FilterQuality.medium,
              errorBuilder: (BuildContext context, Object e, StackTrace? s) => const SizedBox.shrink(),
            ),
          ),
        );
      case ParsedBlockType.rule:
        return Padding(
          padding: EdgeInsets.symmetric(vertical: body.fontSize!),
          child: Center(child: Text('⁂', style: body.copyWith(color: pal.foreground.withValues(alpha: 0.4)))),
        );
    }
  }

  /// Construye spans con subrayados (y formato inline en Markdown).
  TextSpan _spans(String text, TextStyle style, List<AnnotationEntity> marks) {
    final List<(int, int, Color)> ranges = <(int, int, Color)>[];
    for (final AnnotationEntity a in marks) {
      final Color c = _hex(a.colorHex);
      final String sel = a.selectedText;
      if (sel.length >= 12 && sel.contains(text.trim()) && text.trim().length >= 12) {
        ranges.add((0, text.length, c));
        continue;
      }
      for (final (int s, int e) in TextMatch.findAll(text, sel)) {
        ranges.add((s, e, c));
      }
    }
    if (ranges.isEmpty) {
      return widget.markdown ? _inlineMarkdown(text, style) : TextSpan(text: text, style: style);
    }
    ranges.sort(((int, int, Color) a, (int, int, Color) b) => a.$1.compareTo(b.$1));
    final List<InlineSpan> out = <InlineSpan>[];
    int cursor = 0;
    for (final (int s, int e, Color c) in ranges) {
      if (s < cursor) {
        continue;
      }
      if (s > cursor) {
        out.add(TextSpan(text: text.substring(cursor, s)));
      }
      out.add(TextSpan(
        text: text.substring(s, e),
        style: TextStyle(
          backgroundColor: c.withValues(alpha: _c.palette.isDark ? 0.32 : 0.5),
          color: _c.palette.isDark ? Colors.white : AetherColors.carbon,
        ),
      ));
      cursor = e;
    }
    if (cursor < text.length) {
      out.add(TextSpan(text: text.substring(cursor)));
    }
    return TextSpan(style: style, children: out);
  }

  static final RegExp _inline = RegExp(r'(\*\*[^*]+\*\*|__[^_]+__|\*[^*\s][^*]*\*|_[^_\s][^_]*_|`[^`]+`|\[([^\]]+)\]\([^)]+\))');

  TextSpan _inlineMarkdown(String text, TextStyle style) {
    final List<InlineSpan> out = <InlineSpan>[];
    int cursor = 0;
    for (final RegExpMatch m in _inline.allMatches(text)) {
      if (m.start > cursor) {
        out.add(TextSpan(text: text.substring(cursor, m.start)));
      }
      final String tok = m[0]!;
      if (tok.startsWith('**') || tok.startsWith('__')) {
        out.add(TextSpan(text: tok.substring(2, tok.length - 2), style: const TextStyle(fontWeight: FontWeight.w700)));
      } else if (tok.startsWith('`')) {
        out.add(TextSpan(
          text: tok.substring(1, tok.length - 1),
          style: TextStyle(fontFamily: _mono, backgroundColor: _c.palette.foreground.withValues(alpha: 0.08)),
        ));
      } else if (tok.startsWith('[')) {
        out.add(TextSpan(text: m[2], style: TextStyle(color: _c.palette.accent, decoration: TextDecoration.underline)));
      } else {
        out.add(TextSpan(text: tok.substring(1, tok.length - 1), style: const TextStyle(fontStyle: FontStyle.italic)));
      }
      cursor = m.end;
    }
    if (cursor < text.length) {
      out.add(TextSpan(text: text.substring(cursor)));
    }
    return TextSpan(style: style, children: out);
  }
}

Color _hex(String hex) {
  final String h = hex.replaceFirst('#', '');
  return Color(int.tryParse(h.length == 6 ? 'FF$h' : h, radix: 16) ?? 0xFFFFE066);
}
