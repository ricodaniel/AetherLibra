import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/aether_colors.dart';
import '../../../../core/constants/aether_metrics.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../shared/widgets/spine_progress_bar.dart';
import '../../../analytics_export/presentation/export_controller.dart';
import '../../domain/book_entity.dart';
import '../library_actions.dart';
import 'book_cover.dart';

/// Color de estado: Ámbar = Favorito, Esmeralda = Terminado, Cian = Leyendo.
Color statusColor(BookEntity b) {
  if (b.isFavorite) {
    return AetherColors.amber;
  }
  return switch (b.status) {
    ReadingStatus.finished => AetherColors.emerald,
    ReadingStatus.reading => AetherColors.cyan,
    ReadingStatus.unread => AetherColors.textMuted,
  };
}

/// Tarjeta inteligente elevada con lomo luminoso y acciones en un toque.
class SmartGlassTile extends ConsumerStatefulWidget {
  const SmartGlassTile({
    required this.book,
    required this.onTap,
    super.key,
    this.selected = false,
    this.onLongPress,
    this.onDoubleTap,
  });

  final BookEntity book;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onDoubleTap;

  @override
  ConsumerState<SmartGlassTile> createState() => _SmartGlassTileState();
}

class _SmartGlassTileState extends ConsumerState<SmartGlassTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final BookEntity b = widget.book;
    final Color accent = statusColor(b);
    final bool lit = b.status != ReadingStatus.unread || b.isFavorite;
    final TextTheme t = Theme.of(context).textTheme;
    final bool phone = MediaQuery.sizeOf(context).shortestSide < 600;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: AetherMetrics.fast,
        curve: Curves.easeOut,
        transform: Matrix4.translationValues(0, _hover ? -2 : 0, 0),
        decoration: BoxDecoration(
          color: _hover || widget.selected ? AetherColors.tileHover : AetherColors.tile,
          borderRadius: BorderRadius.circular(AetherMetrics.radiusM),
          border: Border.all(
            color: widget.selected
                ? AetherColors.cyan
                : (lit ? accent.withValues(alpha: _hover ? 0.7 : 0.38) : AetherColors.stroke),
            width: widget.selected ? 1.5 : 1,
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 18, offset: const Offset(0, 8)),
            if (_hover && lit) BoxShadow(color: accent.withValues(alpha: 0.18), blurRadius: 24),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(AetherMetrics.radiusM),
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            onDoubleTap: widget.onDoubleTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // Lomo físico + miniatura.
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      SpineProgressBar(progress: b.progressPercent, color: accent == AetherColors.textMuted ? AetherColors.cyan : accent),
                      const SizedBox(width: 6),
                      Center(child: BookCover(book: b, width: 66, radius: 8)),
                    ],
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(b.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.titleMedium?.copyWith(height: 1.2, fontSize: phone ? 14 : null)),
                        if (b.author.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(b.author, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
                          ),
                        const Spacer(),
                        Text(
                          '${b.formatLabel} • ${Formatters.bytes(b.fileSize)}',
                          style: const TextStyle(fontSize: 12, color: AetherColors.textSecondary, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: <Widget>[
                            Text(
                              b.status == ReadingStatus.unread
                                  ? (b.totalPages > 0 ? '${b.totalPages} págs.' : 'Nuevo')
                                  : '${Formatters.percent(b.progressPercent)} · Pág. ${b.currentPage + 1}/${b.totalPages}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: lit ? accent : AetherColors.textMuted,
                                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                              ),
                            ),
                            const Spacer(),
                            if (b.lastReadAt != null)
                              Text(Formatters.relative(b.lastReadAt!), style: const TextStyle(fontSize: 11, color: AetherColors.textMuted)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: b.isFavorite ? 'Quitar de favoritos' : 'Favorito',
                        onPressed: () => LibraryActions.toggleFavorite(ref, b),
                        icon: Icon(
                          b.isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
                          color: b.isFavorite ? AetherColors.amber : AetherColors.textSecondary,
                        ),
                      ),
                      BookQuickMenu(book: b),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Menú de acciones rápidas compartido (tarjeta + panel de vista previa).
class BookQuickMenu extends ConsumerWidget {
  const BookQuickMenu({required this.book, super.key});

  final BookEntity book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<String>(
      tooltip: 'Más acciones',
      icon: const Icon(Icons.more_horiz_rounded, color: AetherColors.textSecondary),
      onSelected: (String v) async {
        switch (v) {
          case 'open':
            await LibraryActions.openBook(context, ref, book);
          case 'finished':
            await LibraryActions.setStatus(ref, book, ReadingStatus.finished);
          case 'reading':
            await LibraryActions.setStatus(ref, book, ReadingStatus.reading);
          case 'reset':
            await LibraryActions.setStatus(ref, book, ReadingStatus.unread);
          case 'edit':
            await LibraryActions.editDetails(context, ref, book);
          case 'collections':
            await LibraryActions.manageCollections(context, ref, book);
          case 'xlsx':
            await ExportController.exportExcel(context, ref, bookId: book.id);
          case 'md':
            await ExportController.exportMarkdown(context, ref, bookId: book.id);
          case 'delete':
            await LibraryActions.confirmDelete(context, ref, book);
        }
      },
      itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
        const PopupMenuItem<String>(value: 'open', child: _MenuRow(Icons.menu_book_rounded, 'Abrir')),
        if (book.status != ReadingStatus.finished)
          const PopupMenuItem<String>(value: 'finished', child: _MenuRow(Icons.task_alt_rounded, 'Marcar terminado'))
        else
          const PopupMenuItem<String>(value: 'reading', child: _MenuRow(Icons.auto_stories_rounded, 'Marcar como leyendo')),
        const PopupMenuItem<String>(value: 'reset', child: _MenuRow(Icons.restart_alt_rounded, 'Reiniciar progreso')),
        const PopupMenuItem<String>(value: 'edit', child: _MenuRow(Icons.edit_outlined, 'Editar título y autor')),
        const PopupMenuItem<String>(value: 'collections', child: _MenuRow(Icons.folder_special_outlined, 'Colecciones…')),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(value: 'xlsx', child: _MenuRow(Icons.grid_on_rounded, 'Exportar a Excel (.xlsx)')),
        const PopupMenuItem<String>(value: 'md', child: _MenuRow(Icons.notes_rounded, 'Exportar notas (.md)')),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(value: 'delete', child: _MenuRow(Icons.delete_outline_rounded, 'Quitar de la biblioteca', danger: true)),
      ],
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow(this.icon, this.label, {this.danger = false});

  final IconData icon;
  final String label;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final Color c = danger ? AetherColors.danger : AetherColors.textPrimary;
    return Row(
      children: <Widget>[
        Icon(icon, size: 18, color: c),
        const SizedBox(width: 12),
        Text(label, style: TextStyle(color: c)),
      ],
    );
  }
}
