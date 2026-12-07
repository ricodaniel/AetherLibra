import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

import '../../features/analytics_export/data/analytics_service.dart';
import '../../features/library/data/book_import_service.dart';
import '../../features/library/data/book_title_service.dart';
import '../../features/library/data/cover_service.dart';
import '../../features/library/data/folder_watcher.dart';
import '../../features/library/data/sqlite_library_repository.dart';
import '../../features/library/data/zip_container_loader.dart';
import '../../features/library/domain/book_entity.dart';
import '../../features/library/domain/collection_entity.dart';
import '../../features/library/domain/library_repository.dart';
import '../../features/reader/data/sqlite_reader_repositories.dart';
import '../../features/reader/domain/reader_entities.dart';
import '../../features/sync/data/aether_sync_client.dart';
import '../../features/sync/data/live_sync_engine.dart';
import '../../features/sync/data/qr_pairing_service.dart';
import '../../features/sync/data/sync_service.dart';
import '../database/app_database.dart';
import '../database/settings_store.dart';
import 'app_environment.dart';

/// Raíz de composición: la única parte del sistema que conoce las
/// implementaciones concretas. Se inyecta en `main.dart` vía override.
final Provider<AppEnvironment> appEnvironmentProvider =
    Provider<AppEnvironment>((Ref ref) => throw UnimplementedError('AppEnvironment no inicializado'));

final Provider<AppDatabase> databaseProvider =
    Provider<AppDatabase>((Ref ref) => ref.watch(appEnvironmentProvider).database);

final Provider<SettingsStore> settingsProvider =
    Provider<SettingsStore>((Ref ref) => ref.watch(appEnvironmentProvider).settings);

final Provider<LibraryRepository> libraryRepositoryProvider =
    Provider<LibraryRepository>((Ref ref) => SqliteLibraryRepository(ref.watch(databaseProvider)));

final Provider<AnnotationRepository> annotationRepositoryProvider =
    Provider<AnnotationRepository>((Ref ref) => SqliteAnnotationRepository(ref.watch(databaseProvider)));

final Provider<ProgressRepository> progressRepositoryProvider =
    Provider<ProgressRepository>((Ref ref) => SqliteProgressRepository(ref.watch(databaseProvider)));

final Provider<ZipContainerLoader> zipLoaderProvider =
    Provider<ZipContainerLoader>((Ref ref) => ZipContainerLoader(ref.watch(appEnvironmentProvider)));

final Provider<BookTitleService> titleServiceProvider = Provider<BookTitleService>((Ref ref) => BookTitleService(
      ref.watch(appEnvironmentProvider),
      ref.watch(libraryRepositoryProvider),
      ref.watch(zipLoaderProvider),
    ));

final Provider<CoverService> coverServiceProvider = Provider<CoverService>((Ref ref) => CoverService(
      ref.watch(appEnvironmentProvider),
      ref.watch(libraryRepositoryProvider),
      ref.watch(zipLoaderProvider),
      ref.watch(titleServiceProvider),
    ));

final Provider<BookImportService> importServiceProvider = Provider<BookImportService>((Ref ref) =>
    BookImportService(ref.watch(appEnvironmentProvider), ref.watch(libraryRepositoryProvider),
        ref.watch(coverServiceProvider)));

final Provider<FolderWatcher> folderWatcherProvider = Provider<FolderWatcher>((Ref ref) {
  final FolderWatcher w = FolderWatcher(ref.watch(importServiceProvider));
  ref.onDispose(w.stop);
  return w;
});

final Provider<SyncService> syncServiceProvider = Provider<SyncService>((Ref ref) => SyncService(
      env: ref.watch(appEnvironmentProvider),
      library: ref.watch(libraryRepositoryProvider),
      annotations: ref.watch(annotationRepositoryProvider),
      importer: ref.watch(importServiceProvider),
      loader: ref.watch(zipLoaderProvider),
    ));

final Provider<AetherSyncClient> syncClientProvider =
    Provider<AetherSyncClient>((Ref ref) => AetherSyncClient(ref.watch(syncServiceProvider)));

final Provider<LiveSyncEngine> liveSyncEngineProvider = Provider<LiveSyncEngine>((Ref ref) {
  final LiveSyncEngine engine = LiveSyncEngine(
    service: ref.watch(syncServiceProvider),
    client: ref.watch(syncClientProvider),
    settings: ref.watch(settingsProvider),
    dbChanges: ref.watch(databaseProvider).changes,
  );
  ref.onDispose(engine.dispose);
  return engine;
});

final Provider<QrPairingService> pairingServiceProvider =
    Provider<QrPairingService>((Ref ref) => QrPairingService());

final Provider<AnalyticsService> analyticsServiceProvider = Provider<AnalyticsService>((Ref ref) =>
    AnalyticsService(ref.watch(libraryRepositoryProvider), ref.watch(progressRepositoryProvider),
        ref.watch(annotationRepositoryProvider)));

// ------------------------------------------------------------ Datos reactivos

final StreamProvider<List<BookEntity>> booksProvider =
    StreamProvider<List<BookEntity>>((Ref ref) => ref.watch(libraryRepositoryProvider).watchBooks());

final StreamProvider<List<CollectionEntity>> collectionsProvider =
    StreamProvider<List<CollectionEntity>>((Ref ref) => ref.watch(libraryRepositoryProvider).watchCollections());

/// Libro por id, derivado de la lista reactiva (sin consultas extra).
final ProviderFamily<BookEntity?, String> bookByIdProvider = Provider.family<BookEntity?, String>(
  (Ref ref, String id) {
    final List<BookEntity>? books = ref.watch(booksProvider).value;
    if (books == null) {
      return null;
    }
    for (final BookEntity b in books) {
      if (b.id == id) {
        return b;
      }
    }
    return null;
  },
);

final StreamProviderFamily<List<AnnotationEntity>, String> annotationsForBookProvider =
    StreamProvider.family<List<AnnotationEntity>, String>(
  (Ref ref, String bookId) => ref.watch(annotationRepositoryProvider).watchForBook(bookId),
);

/// Pulso que cambia cada vez que se escribe `reading_logs`.
final StreamProvider<int> readingLogsTickProvider = StreamProvider<int>((Ref ref) async* {
  int tick = 0;
  yield tick;
  await for (final Set<String> t in ref.watch(databaseProvider).changes) {
    if (t.contains(Tables.readingLogs)) {
      yield ++tick;
    }
  }
});

/// Ritmo medio global en segundos por página.
final FutureProvider<double?> globalPaceProvider = FutureProvider<double?>((Ref ref) {
  ref.watch(readingLogsTickProvider);
  return ref.watch(progressRepositoryProvider).averageSecondsPerPage();
});

final FutureProviderFamily<double?, String> bookPaceProvider = FutureProvider.family<double?, String>(
  (Ref ref, String bookId) {
    ref.watch(readingLogsTickProvider);
    return ref.watch(progressRepositoryProvider).averageSecondsPerPage(bookId: bookId);
  },
);
