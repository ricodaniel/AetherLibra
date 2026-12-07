import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/aether_colors.dart';
import '../../../../core/constants/aether_metrics.dart';
import '../../../../core/di/providers.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../shared/widgets/radial_progress_badge.dart';
import '../../../reader/domain/reader_entities.dart';
import '../../domain/book_entity.dart';
import '../../domain/reading_estimator.dart';
import '../library_actions.dart';
import 'ambient_cover_aura.dart';
import 'book_cover.dart';
import 'magnetic_button.dart';
import 'smart_glass_tile.dart';

/// Vista previa instantánea (panel derecho en Windows, hoja en Android).
class BookPreviewPanel extends ConsumerWidget {
  const BookPreviewPanel({required this.bookId, super.key, this.onClose});

  final String? bookId;
  final VoidCallback? onClose;

  static Future<void> showAsSheet(BuildContext context, String bookId) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (BuildContext context) => FractionallySizedBox(
          heightFactor: 0.88,
          child: BookPreviewPanel(bookId: bookId, onClose: () => Navigator.of(context).pop()),
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final BookEntity? book = bookId == null ? null : ref.watch(bookByIdProvider(bookId!));
    if (book == null) {
      return const _EmptyPreview();
    }
    final double? pace = ref.watch(bookPaceProvider(book.id)).value;
    final List<AnnotationEntity> notes = ref.watch(annotationsForBookProvider(book.id)).value ?? const <AnnotationEntity>[];
    final TextTheme t = Theme.of(context).textTheme;
    final Color accent = book.accentColor != null ? Color(book.accentColor!) : AetherColors.petrol;
    final Duration left = ReadingEstimator.remaining(book, bookPace: pace);

    return ClipRRect(
      borderRadius: BorderRadius.circular(AetherMetrics.radiusXL),
      child: AmbientCoverAura(
        accent: accent,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 28),
          children: <Widget>[
            Row(
              children: <Widget>[
                const Text('VISTA PREVIA', style: TextStyle(fontSize: 11, letterSpacing: 1.6, color: AetherColors.textSecondary, fontWeight: FontWeight.w700)),
                const Spacer(),
                BookQuickMenu(book: book),
                if (onClose != null) IconButton(onPressed: onClose, icon: const Icon(Icons.close_rounded)),
              ],
            ),
            const SizedBox(height: 8),
            Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: <BoxShadow>[
                    BoxShadow(color: accent.withValues(alpha: 0.45), blurRadius: 50, spreadRadius: -8),
                    const BoxShadow(color: Color(0x88000000), blurRadius: 30, offset: Offset(0, 18)),
                  ],
                ),
                child: BookCover(book: book, width: 176, radius: 16, heroTag: 'cover-${book.id}'),
              ),
            ),
            const SizedBox(height: 22),
            Text(
              book.title,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: MediaQuery.sizeOf(context).shortestSide < 600
                  ? t.titleLarge?.copyWith(fontSize: 18, height: 1.25)
                  : t.headlineSmall,
              textAlign: TextAlign.center,
            ),
            if (book.author.isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text(book.author, style: t.bodyMedium?.copyWith(color: AetherColors.textSecondary), textAlign: TextAlign.center),
            ],
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                _Pill('${book.formatLabel} • ${Formatters.bytes(book.fileSize)}', AetherColors.textSecondary),
                _Pill(book.status.label, statusColor(book)),
                if (book.isFavorite) const _Pill('Favorito', AetherColors.amber),
              ],
            ),
            const SizedBox(height: 22),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AetherColors.carbon.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(AetherMetrics.radiusM),
                border: Border.all(color: AetherColors.stroke),
              ),
              child: Row(
                children: <Widget>[
                  RadialProgressBadge(progress: book.progressPercent, size: 64),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          book.totalPages > 0 ? 'Pág. ${book.currentPage + 1} / ${book.totalPages}' : 'Analizando documento…',
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                        ),
                        const SizedBox(height: 2),
                        if (book.totalPages > 0)
                          Text('${Formatters.duration(left, approx: true)} restantes',
                              style: const TextStyle(color: AetherColors.cyan, fontWeight: FontWeight.w600)),
                        if (book.lastReadAt != null)
                          Text('Última lectura ${Formatters.relative(book.lastReadAt!)}', style: t.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Center(
              child: MagneticButton(
                label: book.lastReadAt != null ? 'Continuar donde lo dejaste' : 'Empezar a leer',
                onPressed: () => LibraryActions.openBook(context, ref, book),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                _ActionIcon(
                  icon: book.isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
                  label: 'Favorito',
                  color: book.isFavorite ? AetherColors.amber : null,
                  onTap: () => LibraryActions.toggleFavorite(ref, book),
                ),
                _ActionIcon(
                  icon: Icons.task_alt_rounded,
                  label: 'Terminado',
                  color: book.status == ReadingStatus.finished ? AetherColors.emerald : null,
                  onTap: () => LibraryActions.setStatus(
                    ref,
                    book,
                    book.status == ReadingStatus.finished ? ReadingStatus.reading : ReadingStatus.finished,
                  ),
                ),
                _ActionIcon(
                  icon: Icons.folder_special_outlined,
                  label: 'Colección',
                  onTap: () => LibraryActions.manageCollections(context, ref, book),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Row(
              children: <Widget>[
                Text('Notas y subrayados', style: t.titleMedium),
                const SizedBox(width: 8),
                Text('${notes.length}', style: const TextStyle(color: AetherColors.cyan, fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 8),
            if (notes.isEmpty)
              const Text('Sin anotaciones todavía.', style: TextStyle(color: AetherColors.textMuted))
            else
              for (final AnnotationEntity a in notes.reversed.take(5)) _NoteRow(annotation: a),
            const SizedBox(height: 20),
            _Detail('Añadido', Formatters.dateTime(book.addedAt)),
            _Detail('Ubicación', book.archiveInternalPath == null ? book.filePath : '${book.filePath} › ${book.archiveInternalPath}'),
            _Detail('SHA-256', '${book.fileHash.substring(0, 16)}…'),
          ],
        ),
      ),
    );
  }
}

class _EmptyPreview extends StatelessWidget {
  const _EmptyPreview();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AetherColors.carbonRaised,
        borderRadius: BorderRadius.circular(AetherMetrics.radiusXL),
        border: Border.all(color: AetherColors.stroke),
      ),
      padding: const EdgeInsets.all(32),
      child: const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.chrome_reader_mode_outlined, size: 48, color: AetherColors.textMuted),
            SizedBox(height: 14),
            Text('Selecciona un libro', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            SizedBox(height: 6),
            Text('Su vista previa, progreso exacto y notas aparecerán aquí.',
                textAlign: TextAlign.center, style: TextStyle(color: AetherColors.textSecondary)),
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.label, this.color);

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }
}

class _ActionIcon extends StatelessWidget {
  const _ActionIcon({required this.icon, required this.label, required this.onTap, this.color});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(AetherMetrics.radiusM),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            children: <Widget>[
              Icon(icon, color: color ?? AetherColors.textSecondary),
              const SizedBox(height: 4),
              Text(label, style: const TextStyle(fontSize: 11, color: AetherColors.textSecondary)),
            ],
          ),
        ),
      ),
    );
  }
}

class _NoteRow extends StatelessWidget {
  const _NoteRow({required this.annotation});

  final AnnotationEntity annotation;

  @override
  Widget build(BuildContext context) {
    final Color c = _hex(annotation.colorHex);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AetherColors.carbon.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(AetherMetrics.radiusS),
        border: Border(left: BorderSide(color: c, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Pág. ${annotation.pageNumber + 1}', style: const TextStyle(fontSize: 11, color: AetherColors.textMuted)),
          if (annotation.selectedText.isNotEmpty)
            Text('“${annotation.selectedText}”', maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontStyle: FontStyle.italic)),
          if (annotation.noteContent.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(annotation.noteContent, style: const TextStyle(color: AetherColors.textSecondary)),
            ),
          if (annotation.kind == AnnotationKind.bookmark)
            const Text('Marcador', style: TextStyle(color: AetherColors.amber, fontSize: 12)),
        ],
      ),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(width: 84, child: Text(label, style: const TextStyle(fontSize: 12, color: AetherColors.textMuted))),
          Expanded(child: SelectableText(value, style: const TextStyle(fontSize: 12, color: AetherColors.textSecondary))),
        ],
      ),
    );
  }
}

Color _hex(String hex) {
  final String h = hex.replaceFirst('#', '');
  return Color(int.tryParse(h.length == 6 ? 'FF$h' : h, radix: 16) ?? 0xFFFFE066);
}
