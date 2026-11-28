import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/aether_colors.dart';
import '../../../../core/di/providers.dart';
import '../../domain/book_entity.dart';

/// Portada del libro con caché decodificada al tamaño visible y portada
/// generativa (degradado + tipografía) cuando no existe imagen.
class BookCover extends ConsumerStatefulWidget {
  const BookCover({required this.book, super.key, this.width = 120, this.radius = 10, this.heroTag});

  final BookEntity book;
  final double width;
  final double radius;
  final Object? heroTag;

  static const double aspect = 1.5;

  @override
  ConsumerState<BookCover> createState() => _BookCoverState();
}

class _BookCoverState extends ConsumerState<BookCover> {
  bool _requested = false;

  @override
  void initState() {
    super.initState();
    _ensure();
  }

  @override
  void didUpdateWidget(BookCover old) {
    super.didUpdateWidget(old);
    if (old.book.coverPath != widget.book.coverPath) {
      _requested = false;
      _ensure();
    }
  }

  void _ensure() {
    if (_requested) {
      return;
    }
    final BookEntity b = widget.book;
    final bool missing = b.coverPath != null && !File(b.coverPath!).existsSync();
    if (missing || ref.read(coverServiceProvider).needsCover(b)) {
      _requested = true;
      ref.read(coverServiceProvider).schedule(b);
    } else {
      ref.read(coverServiceProvider).touch(b.coverPath);
    }
  }

  @override
  Widget build(BuildContext context) {
    final BookEntity b = widget.book;
    final double h = widget.width * BookCover.aspect;
    final String? path = b.coverPath;
    final bool hasImage = path != null && File(path).existsSync();
    final int cacheW = (widget.width * MediaQuery.devicePixelRatioOf(context)).round();
    final Widget content = hasImage
        ? Image.file(
            File(path),
            key: ValueKey<String>(path),
            width: widget.width,
            height: h,
            fit: BoxFit.cover,
            cacheWidth: cacheW,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            errorBuilder: (BuildContext context, Object e, StackTrace? s) => _GenerativeCover(book: b),
          )
        : _GenerativeCover(book: b);
    final Widget framed = ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: SizedBox(width: widget.width, height: h, child: content),
    );
    return widget.heroTag == null ? framed : Hero(tag: widget.heroTag!, child: framed);
  }
}

class _GenerativeCover extends StatelessWidget {
  const _GenerativeCover({required this.book});

  final BookEntity book;

  @override
  Widget build(BuildContext context) {
    final int seed = book.fileHash.isEmpty ? 0 : int.parse(book.fileHash.substring(0, 6), radix: 16);
    final Color accent = book.accentColor != null
        ? Color(book.accentColor!)
        : HSLColor.fromAHSL(1, (seed % 360).toDouble(), 0.55, 0.42).toColor();
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final double w = c.maxWidth.isFinite ? c.maxWidth : 120;
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[
                Color.lerp(accent, AetherColors.petrol, 0.35)!,
                Color.lerp(accent, AetherColors.carbon, 0.65)!,
              ],
            ),
          ),
          child: Padding(
            padding: EdgeInsets.all(w * 0.1),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  padding: EdgeInsets.symmetric(horizontal: w * 0.05, vertical: w * 0.02),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    book.format.label,
                    style: TextStyle(fontSize: (w * 0.085).clamp(7, 14), fontWeight: FontWeight.w800, color: Colors.white70, letterSpacing: 1),
                  ),
                ),
                const Spacer(),
                Text(
                  book.title,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: (w * 0.12).clamp(9, 24),
                    height: 1.12,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: -0.3,
                  ),
                ),
                if (book.author.isNotEmpty) ...<Widget>[
                  SizedBox(height: w * 0.04),
                  Text(
                    book.author,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: (w * 0.075).clamp(7, 14), color: Colors.white70),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
