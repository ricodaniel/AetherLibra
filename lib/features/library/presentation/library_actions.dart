import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/aether_colors.dart';
import '../../../core/database/settings_store.dart';
import '../../../core/di/providers.dart';
import '../../../core/errors/error_handler.dart';
import '../../reader/presentation/zen_reader_screen.dart';
import '../data/book_import_service.dart';
import '../domain/book_entity.dart';
import '../domain/collection_entity.dart';
import 'library_state.dart';

/// Casos de uso invocados desde la UI (importar, abrir, organizar, borrar).
abstract final class LibraryActions {
  static const List<String> _pickerExtensions = <String>['pdf', 'epub', 'txt', 'md', 'markdown', 'cbz', 'zip'];

  static Future<void> importFiles(BuildContext context, WidgetRef ref) async {
    final List<PlatformFile> picked = await FilePicker.pickFiles(
      dialogTitle: 'Importar documentos',
      type: FileType.custom,
      allowedExtensions: _pickerExtensions,
    );
    final List<String> paths = <String>[for (final PlatformFile f in picked) ?f.path];
    if (paths.isEmpty || !context.mounted) {
      return;
    }
    await importPaths(context, ref, paths);
  }

  /// Carpeta elegida como ruta de sistema (sólo URIs `file:`; en Android SAF
  /// devuelve `content:` y no es una ruta legible).
  static Future<String?> _pickDirectory(String title) async {
    final Uri? uri = await FilePicker.pickDirectory(dialogTitle: title);
    if (uri == null) {
      return null;
    }
    if (uri.scheme == 'file') {
      return uri.toFilePath();
    }
    if (uri.scheme.isEmpty) {
      return uri.path;
    }
    return null;
  }

  static Future<void> importFolder(BuildContext context, WidgetRef ref) async {
    final String? dir = await _pickDirectory('Importar carpeta completa');
    if (dir == null || !context.mounted) {
      return;
    }
    await importPaths(context, ref, <String>[dir]);
  }

  static Future<void> importPaths(BuildContext context, WidgetRef ref, List<String> paths) async {
    final ImportProgressNotifier progress = ref.read(importProgressProvider.notifier);
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final ImportReport report = await ref.read(importServiceProvider).importPaths(
            paths,
            onProgress: progress.update,
          );
      progress.finish(report.summary);
      messenger?.showSnackBar(SnackBar(content: Text(report.summary)));
    } on Object catch (e, st) {
      GlobalErrorHandler.instance.record(e, st);
      progress.finish('Error al importar');
      messenger?.showSnackBar(SnackBar(content: Text('Error al importar: $e')));
    }
  }

  /// Vigilancia automática de carpeta (Windows).
  static Future<void> chooseWatchedFolder(BuildContext context, WidgetRef ref) async {
    final String? dir = await _pickDirectory('Carpeta a vigilar');
    if (dir == null) {
      return;
    }
    await ref.read(settingsProvider).set(SettingsStore.watchedFolderKey, dir);
    await ref.read(folderWatcherProvider).start(dir);
    ref.invalidate(watchedFolderProvider);
  }

  static Future<void> stopWatching(WidgetRef ref) async {
    await ref.read(settingsProvider).set(SettingsStore.watchedFolderKey, null);
    await ref.read(folderWatcherProvider).stop();
    ref.invalidate(watchedFolderProvider);
  }

  static Future<void> openBook(BuildContext context, WidgetRef ref, BookEntity book) async {
    if (!File(book.filePath).existsSync()) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('No se encuentra el archivo de "${book.title}". Vuelve a importarlo.')),
      );
      return;
    }
    ref.read(selectedBookIdProvider.notifier).select(book.id);
    await Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 360),
        reverseTransitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (BuildContext context, Animation<double> a, Animation<double> b) => ZenReaderScreen(bookId: book.id),
        transitionsBuilder: (BuildContext context, Animation<double> a, Animation<double> b, Widget child) {
          final CurvedAnimation curve = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: curve,
            child: ScaleTransition(scale: Tween<double>(begin: 0.97, end: 1).animate(curve), child: child),
          );
        },
      ),
    );
  }

  static Future<void> toggleFavorite(WidgetRef ref, BookEntity b) =>
      ref.read(libraryRepositoryProvider).setFavorite(b.id, favorite: !b.isFavorite);

  static Future<void> setStatus(WidgetRef ref, BookEntity b, ReadingStatus s) =>
      ref.read(libraryRepositoryProvider).setStatus(b.id, s);

  static Future<void> confirmDelete(BuildContext context, WidgetRef ref, BookEntity b) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Quitar de la biblioteca'),
        content: Text('"${b.title}" se quitará de AetherLibra junto con sus notas y progreso.\n\n'
            'El archivo original en disco no se borra.'),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AetherColors.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Quitar'),
          ),
        ],
      ),
    );
    if (ok != true) {
      return;
    }
    if (ref.read(selectedBookIdProvider) == b.id) {
      ref.read(selectedBookIdProvider.notifier).select(null);
    }
    await ref.read(libraryRepositoryProvider).deleteBook(b.id);
    unawaited(ref.read(zipLoaderProvider).evict(b.fileHash));
  }

  /// Edición manual de título y autor.
  static Future<void> editDetails(BuildContext context, WidgetRef ref, BookEntity b) async {
    final TextEditingController title = TextEditingController(text: b.title);
    final TextEditingController author = TextEditingController(text: b.author);
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Editar título y autor'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextField(
                controller: title,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Título'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: author,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Autor (opcional)'),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Guardar')),
        ],
      ),
    );
    final String newTitle = title.text.trim();
    final String newAuthor = author.text.trim();
    title.dispose();
    author.dispose();
    if (ok != true || newTitle.isEmpty) {
      return;
    }
    await ref.read(libraryRepositoryProvider).updateMetadata(b.id, title: newTitle, author: newAuthor);
  }

  static Future<void> manageCollections(BuildContext context, WidgetRef ref, BookEntity b) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext context) => _CollectionsSheet(book: b),
    );
  }
}

/// Carpeta vigilada actual.
final FutureProvider<String?> watchedFolderProvider = FutureProvider<String?>(
  (Ref ref) => ref.watch(settingsProvider).get(SettingsStore.watchedFolderKey),
);

class _CollectionsSheet extends ConsumerStatefulWidget {
  const _CollectionsSheet({required this.book});

  final BookEntity book;

  @override
  ConsumerState<_CollectionsSheet> createState() => _CollectionsSheetState();
}

class _CollectionsSheetState extends ConsumerState<_CollectionsSheet> {
  final TextEditingController _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final String n = _name.text.trim();
    if (n.isEmpty) {
      return;
    }
    try {
      final CollectionEntity c = await ref.read(libraryRepositoryProvider).createCollection(n);
      await ref.read(libraryRepositoryProvider).addToCollection(widget.book.id, c.id);
      _name.clear();
    } on Object {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Ya existe una colección con ese nombre')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<CollectionEntity> cols = ref.watch(collectionsProvider).value ?? const <CollectionEntity>[];
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Colecciones', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(widget.book.title, style: Theme.of(context).textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 16),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 320),
            child: ListView(
              shrinkWrap: true,
              children: <Widget>[
                for (final CollectionEntity c in cols)
                  _CollectionTile(collection: c, bookId: widget.book.id),
                if (cols.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('Aún no hay colecciones. Crea la primera:', style: TextStyle(color: AetherColors.textSecondary)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _name,
                  decoration: const InputDecoration(hintText: 'Nueva colección…', prefixIcon: Icon(Icons.add_rounded)),
                  onSubmitted: (_) => _create(),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton(onPressed: _create, child: const Text('Crear')),
            ],
          ),
        ],
      ),
    );
  }
}

class _CollectionTile extends ConsumerWidget {
  const _CollectionTile({required this.collection, required this.bookId});

  final CollectionEntity collection;
  final String bookId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool member = ref.watch(collectionMembersProvider(collection.id)).value?.contains(bookId) ?? false;
    return CheckboxListTile(
      value: member,
      activeColor: AetherColors.cyan,
      checkColor: AetherColors.carbon,
      contentPadding: EdgeInsets.zero,
      title: Text(collection.name),
      subtitle: Text('${collection.bookCount} libro${collection.bookCount == 1 ? '' : 's'}'),
      secondary: IconButton(
        tooltip: 'Eliminar colección',
        icon: const Icon(Icons.delete_outline_rounded, size: 20),
        onPressed: () => ref.read(libraryRepositoryProvider).deleteCollection(collection.id),
      ),
      onChanged: (bool? v) => v == true
          ? ref.read(libraryRepositoryProvider).addToCollection(bookId, collection.id)
          : ref.read(libraryRepositoryProvider).removeFromCollection(bookId, collection.id),
    );
  }
}
