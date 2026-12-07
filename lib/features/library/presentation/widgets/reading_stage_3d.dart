import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/aether_colors.dart';
import '../../../../core/di/providers.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../shared/widgets/radial_progress_badge.dart';
import '../../domain/book_entity.dart';
import '../../domain/reading_estimator.dart';
import 'book_cover.dart';
import 'magnetic_button.dart';

/// Escenario 3D "Leyendo Ahora": carrusel con perspectiva suave. El libro
/// central muestra portada HD, anillo radial, página exacta y CTA magnético.
class ReadingStage3D extends ConsumerStatefulWidget {
  const ReadingStage3D({
    required this.books,
    required this.onFocusChanged,
    required this.onOpen,
    super.key,
    this.compact = false,
  });

  final List<BookEntity> books;
  final ValueChanged<BookEntity> onFocusChanged;
  final ValueChanged<BookEntity> onOpen;
  final bool compact;

  @override
  ConsumerState<ReadingStage3D> createState() => _ReadingStage3DState();
}

class _ReadingStage3DState extends ConsumerState<ReadingStage3D> {
  PageController? _controller;
  double _fraction = 0;
  int _index = 0;

  PageController _controllerFor(double fraction) {
    if (_controller == null || _fraction != fraction) {
      final int page = _index;
      _controller?.dispose();
      _fraction = fraction;
      _controller = PageController(viewportFraction: fraction, initialPage: page);
    }
    return _controller!;
  }

  @override
  void didUpdateWidget(ReadingStage3D old) {
    super.didUpdateWidget(old);
    if (_index >= widget.books.length && widget.books.isNotEmpty) {
      _index = widget.books.length - 1;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _go(int delta) {
    final int target = (_index + delta).clamp(0, widget.books.length - 1);
    _controller?.animateToPage(target, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.books.isEmpty) {
      return const SizedBox.shrink();
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final double w = c.maxWidth;
        final double screenH = MediaQuery.sizeOf(context).height;
        final double byWidth = widget.compact ? (w * 0.42).clamp(130, 190) : (w * 0.2).clamp(150, 230);
        // En horizontal la portada se limita por la altura para que la
        // información y el botón "Continuar" queden a la vista.
        final double coverW = screenH < 560 ? (screenH * 0.5 / BookCover.aspect).clamp(96, byWidth) : byWidth;
        final double fraction = ((coverW + 36) / w).clamp(0.2, 0.75);
        final PageController ctrl = _controllerFor(fraction);
        final BookEntity focused = widget.books[_index.clamp(0, widget.books.length - 1)];
        return Column(
          children: <Widget>[
            SizedBox(
              height: coverW * BookCover.aspect + 24,
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  PageView.builder(
                    controller: ctrl,
                    itemCount: widget.books.length,
                    onPageChanged: (int i) {
                      setState(() => _index = i);
                      widget.onFocusChanged(widget.books[i]);
                    },
                    itemBuilder: (BuildContext context, int i) => AnimatedBuilder(
                      animation: ctrl,
                      builder: (BuildContext context, Widget? child) {
                        double page = i.toDouble();
                        if (ctrl.hasClients && ctrl.position.haveDimensions) {
                          page = ctrl.page ?? _index.toDouble();
                        } else {
                          page = _index.toDouble();
                        }
                        final double delta = (i - page).clamp(-2.5, 2.5);
                        final double abs = delta.abs();
                        final Matrix4 m = Matrix4.identity()
                          ..setEntry(3, 2, 0.0014)
                          ..rotateY(delta * -0.62)
                          ..scaleByDouble(1 - math.min(abs, 1.5) * 0.17, 1 - math.min(abs, 1.5) * 0.17, 1, 1);
                        return Opacity(
                          opacity: (1 - abs * 0.38).clamp(0.12, 1),
                          child: Transform(transform: m, alignment: Alignment.center, child: child),
                        );
                      },
                      child: GestureDetector(
                        onTap: () => i == _index ? widget.onOpen(widget.books[i]) : _go(i - _index),
                        child: Center(child: _StageCover(book: widget.books[i], width: coverW, focused: i == _index)),
                      ),
                    ),
                  ),
                  if (!widget.compact && widget.books.length > 1) ...<Widget>[
                    Positioned(left: 0, child: _NavArrow(icon: Icons.chevron_left_rounded, onTap: _index > 0 ? () => _go(-1) : null)),
                    Positioned(
                      right: 0,
                      child: _NavArrow(icon: Icons.chevron_right_rounded, onTap: _index < widget.books.length - 1 ? () => _go(1) : null),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              child: _FocusedInfo(key: ValueKey<String>(focused.id), book: focused, onOpen: () => widget.onOpen(focused)),
            ),
          ],
        );
      },
    );
  }
}

class _StageCover extends StatelessWidget {
  const _StageCover({required this.book, required this.width, required this.focused});

  final BookEntity book;
  final double width;
  final bool focused;

  @override
  Widget build(BuildContext context) {
    final Color accent = book.accentColor != null ? Color(book.accentColor!) : AetherColors.cyan;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        boxShadow: <BoxShadow>[
          BoxShadow(color: Colors.black.withValues(alpha: 0.55), blurRadius: 30, offset: const Offset(0, 18)),
          if (focused) BoxShadow(color: accent.withValues(alpha: 0.45), blurRadius: 46, spreadRadius: -6),
        ],
      ),
      child: Stack(
        children: <Widget>[
          BookCover(book: book, width: width, radius: 14),
          // Reflejo especular sutil.
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.center,
                    colors: <Color>[Colors.white.withValues(alpha: 0.16), Colors.white.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FocusedInfo extends ConsumerWidget {
  const _FocusedInfo({required this.book, required this.onOpen, super.key});

  final BookEntity book;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final double? pace = ref.watch(bookPaceProvider(book.id)).value;
    final Duration left = ReadingEstimator.remaining(book, bookPace: pace);
    final bool started = book.lastReadAt != null;
    final String pages = book.totalPages > 0 ? 'Pág. ${book.currentPage + 1} / ${book.totalPages}' : 'Preparando…';
    final String time = book.totalPages > 0 ? ' • ${Formatters.duration(left, approx: true)} restantes' : '';
    final TextTheme t = Theme.of(context).textTheme;
    // En el celular el título usa un tamaño contenido: con 22 pt ocupaba
    // casi dos líneas completas y desplazaba el botón "Continuar".
    final bool phone = MediaQuery.sizeOf(context).shortestSide < 600;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: <Widget>[
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              RadialProgressBadge(progress: book.progressPercent, size: 54),
              const SizedBox(width: 14),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      book.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: phone
                          ? t.titleMedium?.copyWith(fontSize: 15.5, fontWeight: FontWeight.w700, height: 1.2)
                          : t.titleLarge,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      book.author.isEmpty ? book.formatLabel : '${book.author} · ${book.formatLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.bodySmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$pages$time',
                      style: const TextStyle(
                        color: AetherColors.cyan,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          MagneticButton(
            label: started ? 'Continuar donde lo dejaste' : 'Empezar a leer',
            icon: started ? Icons.play_arrow_rounded : Icons.auto_stories_rounded,
            onPressed: onOpen,
          ),
        ],
      ),
    );
  }
}

class _NavArrow extends StatelessWidget {
  const _NavArrow({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: onTap == null ? 0.2 : 0.9,
      child: Material(
        color: AetherColors.tile.withValues(alpha: 0.8),
        shape: const CircleBorder(side: BorderSide(color: AetherColors.strokeStrong)),
        child: IconButton(onPressed: onTap, icon: Icon(icon)),
      ),
    );
  }
}
