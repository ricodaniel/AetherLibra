import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/constants/aether_colors.dart';
import '../../../../core/constants/aether_metrics.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/di/providers.dart';
import '../../../reader/domain/reader_entities.dart';
import '../../domain/book_entity.dart';
import '../library_actions.dart';
import '../library_state.dart';
import '../widgets/book_cover.dart';

final StreamProvider<List<AnnotationEntity>> _allAnnotationsProvider = StreamProvider<List<AnnotationEntity>>(
  (Ref ref) => ref.watch(databaseProvider).watch(
        <String>{Tables.annotations},
        () => ref.read(annotationRepositoryProvider).getAll(),
      ),
);

/// Importar / Buscar: zona de soltado, carpeta vigilada y búsqueda global en
/// títulos, autores, subrayados y notas.
class ImportSearchSection extends ConsumerStatefulWidget {
  const ImportSearchSection({required this.wide, super.key, this.searchFocus});

  final bool wide;
  final FocusNode? searchFocus;

  @override
  ConsumerState<ImportSearchSection> createState() => _ImportSearchSectionState();
}

class _ImportSearchSectionState extends ConsumerState<ImportSearchSection> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final ImportProgressState progress = ref.watch(importProgressProvider);
    final TextTheme t = Theme.of(context).textTheme;
    final List<BookEntity> books = ref.watch(booksProvider).value ?? const <BookEntity>[];
    final List<AnnotationEntity> anns = ref.watch(_allAnnotationsProvider).value ?? const <AnnotationEntity>[];
    final String q = _query.trim().toLowerCase();
    final Map<String, BookEntity> byId = <String, BookEntity>{for (final BookEntity b in books) b.id: b};
    final List<BookEntity> bookHits = q.isEmpty
        ? const <BookEntity>[]
        : books.where((BookEntity b) => b.title.toLowerCase().contains(q) || b.author.toLowerCase().contains(q)).take(30).toList();
    final List<AnnotationEntity> noteHits = q.isEmpty
        ? const <AnnotationEntity>[]
        : anns
            .where((AnnotationEntity a) => a.selectedText.toLowerCase().contains(q) || a.noteContent.toLowerCase().contains(q))
            .take(40)
            .toList();

    return ListView(
      padding: EdgeInsets.fromLTRB(
          AetherMetrics.gutter, MediaQuery.paddingOf(context).top + 20, AetherMetrics.gutter, AetherMetrics.dockHeight + 48),
      children: <Widget>[
        Text('Importar y buscar', style: t.headlineMedium),
        const SizedBox(height: 4),
        Text('PDF · EPUB · TXT · MD · CBZ · PDF/EPUB dentro de ZIP', style: t.bodySmall),
        const SizedBox(height: 18),
        _DropZone(wide: widget.wide),
        if (progress.active || progress.lastSummary != null) ...<Widget>[
          const SizedBox(height: 14),
          _ImportProgressCard(state: progress),
        ],
        if (Platform.isWindows) ...<Widget>[
          const SizedBox(height: 14),
          const _WatchedFolderCard(),
        ],
        const SizedBox(height: 28),
        Text('Búsqueda global', style: t.titleLarge),
        const SizedBox(height: 10),
        TextField(
          focusNode: widget.searchFocus,
          onChanged: (String v) => setState(() => _query = v),
          decoration: const InputDecoration(
            hintText: 'Títulos, autores, subrayados y notas…',
            prefixIcon: Icon(Icons.manage_search_rounded),
          ),
        ),
        const SizedBox(height: 14),
        if (q.isNotEmpty && bookHits.isEmpty && noteHits.isEmpty)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Center(child: Text('Sin resultados', style: TextStyle(color: AetherColors.textSecondary))),
          ),
        if (bookHits.isNotEmpty) ...<Widget>[
          _Header('Libros', bookHits.length),
          for (final BookEntity b in bookHits)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(vertical: 4),
              leading: BookCover(book: b, width: 34, radius: 4),
              title: Text(b.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(b.author.isEmpty ? b.formatLabel : '${b.author} · ${b.formatLabel}'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => LibraryActions.openBook(context, ref, b),
            ),
        ],
        if (noteHits.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          _Header('Subrayados y notas', noteHits.length),
          for (final AnnotationEntity a in noteHits)
            if (byId[a.bookId] != null)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(vertical: 4),
                leading: Icon(
                  a.kind == AnnotationKind.note ? Icons.sticky_note_2_outlined : Icons.format_color_text_rounded,
                  color: AetherColors.cyan,
                ),
                title: Text(a.selectedText.isNotEmpty ? '“${a.selectedText}”' : a.noteContent,
                    maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text('${byId[a.bookId]!.title} · Pág. ${a.pageNumber + 1}', maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () async {
                  final BookEntity b = byId[a.bookId]!;
                  // Salta a la página de la nota antes de abrir.
                  await ref.read(progressRepositoryProvider).savePosition(
                        b.id,
                        ReadingPosition(page: a.pageNumber, totalPages: b.totalPages, zoomLevel: b.zoomLevel),
                      );
                  if (context.mounted) {
                    await LibraryActions.openBook(context, ref, b.copyWith(currentPage: a.pageNumber));
                  }
                },
              ),
        ],
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.label, this.count);

  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: Text('$label · $count',
          style: const TextStyle(fontSize: 12, letterSpacing: 1.1, color: AetherColors.textSecondary, fontWeight: FontWeight.w700)),
    );
  }
}

class _DropZone extends ConsumerWidget {
  const _DropZone({required this.wide});

  final bool wide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      padding: const EdgeInsets.all(26),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AetherMetrics.radiusL),
        gradient: LinearGradient(
          colors: <Color>[AetherColors.petrol.withValues(alpha: 0.28), AetherColors.tile],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: AetherColors.cyan.withValues(alpha: 0.35), width: 1.2),
      ),
      child: Column(
        children: <Widget>[
          const Icon(Icons.move_to_inbox_rounded, size: 44, color: AetherColors.cyan),
          const SizedBox(height: 12),
          Text(
            Platform.isWindows ? 'Suelta archivos o carpetas en cualquier parte de la ventana' : 'Añade documentos desde tu dispositivo',
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          const SizedBox(height: 6),
          const Text(
            'Se calcula SHA-256 en segundo plano para evitar duplicados.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AetherColors.textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 18),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: <Widget>[
              FilledButton.icon(
                onPressed: () => LibraryActions.importFiles(context, ref),
                icon: const Icon(Icons.file_open_rounded),
                label: const Text('Elegir archivos'),
              ),
              if (Platform.isWindows)
                OutlinedButton.icon(
                  onPressed: () => LibraryActions.importFolder(context, ref),
                  icon: const Icon(Icons.create_new_folder_outlined),
                  label: const Text('Importar carpeta'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ImportProgressCard extends StatelessWidget {
  const _ImportProgressCard({required this.state});

  final ImportProgressState state;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AetherColors.tile,
        borderRadius: BorderRadius.circular(AetherMetrics.radiusM),
        border: Border.all(color: AetherColors.stroke),
      ),
      child: state.active
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('Importando ${state.done + 1} de ${state.total}', style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(state.current, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AetherColors.textSecondary)),
                const SizedBox(height: 10),
                LinearProgressIndicator(value: state.total == 0 ? null : state.done / state.total, borderRadius: BorderRadius.circular(4)),
              ],
            )
          : Row(
              children: <Widget>[
                const Icon(Icons.check_circle_rounded, color: AetherColors.emerald),
                const SizedBox(width: 10),
                Expanded(child: Text(state.lastSummary ?? '')),
              ],
            ),
    );
  }
}

class _WatchedFolderCard extends ConsumerWidget {
  const _WatchedFolderCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final String? folder = ref.watch(watchedFolderProvider).value;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AetherColors.tile,
        borderRadius: BorderRadius.circular(AetherMetrics.radiusM),
        border: Border.all(color: folder == null ? AetherColors.stroke : AetherColors.emerald.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: <Widget>[
          Icon(folder == null ? Icons.folder_off_outlined : Icons.folder_copy_rounded,
              color: folder == null ? AetherColors.textSecondary : AetherColors.emerald),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text('Carpeta vigilada', style: TextStyle(fontWeight: FontWeight.w700)),
                Text(
                  folder ?? 'Importa automáticamente lo que copies a una carpeta.',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AetherColors.textSecondary, fontSize: 13),
                ),
              ],
            ),
          ),
          if (folder != null)
            TextButton(onPressed: () => LibraryActions.stopWatching(ref), child: const Text('Detener'))
          else
            TextButton(onPressed: () => LibraryActions.chooseWatchedFolder(context, ref), child: const Text('Elegir')),
        ],
      ),
    );
  }
}
