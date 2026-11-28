import 'book_entity.dart';
import 'collection_entity.dart';

/// Filtros de vista de la biblioteca.
enum LibraryFilter { all, reading, finished, favorites, unread }

enum LibrarySort { recent, title, author, progress, size, added }

/// Contrato del repositorio de libros. La presentación depende sólo de esto.
abstract interface class LibraryRepository {
  /// Emite la lista completa cada vez que la tabla `books` cambia.
  Stream<List<BookEntity>> watchBooks();

  Future<List<BookEntity>> getBooks();
  Future<BookEntity?> getBook(String id);
  Future<BookEntity?> getBookByHash(String fileHash);

  /// Inserta o reemplaza (por `file_hash`) de forma atómica.
  Future<void> upsertBook(BookEntity book);
  Future<void> deleteBook(String id);
  Future<void> setFavorite(String id, {required bool favorite});
  Future<void> setStatus(String id, ReadingStatus status);
  Future<void> updateCover(String id, {required String coverPath, int? accentColor});
  Future<void> updateMetadata(String id, {String? title, String? author, int? totalPages});

  Stream<List<CollectionEntity>> watchCollections();
  Future<CollectionEntity> createCollection(String name, {String colorHex});
  Future<void> deleteCollection(String id);
  Future<void> addToCollection(String bookId, String collectionId);
  Future<void> removeFromCollection(String bookId, String collectionId);
  Future<Set<String>> bookIdsInCollection(String collectionId);
}
