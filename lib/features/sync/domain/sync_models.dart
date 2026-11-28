import 'package:meta/meta.dart';

/// Estado sincronizable de un libro, identificado globalmente por SHA-256.
@immutable
class SyncBookRecord {
  const SyncBookRecord({
    required this.fileHash,
    required this.title,
    required this.author,
    required this.format,
    required this.fileSize,
    required this.fileName,
    required this.totalPages,
    required this.currentPage,
    required this.scrollOffsetY,
    required this.zoomLevel,
    required this.progressPercent,
    required this.status,
    required this.isFavorite,
    required this.updatedAt,
    this.lastReadAt,
  });

  factory SyncBookRecord.fromJson(Map<String, Object?> j) => SyncBookRecord(
        fileHash: j['file_hash'] as String,
        title: j['title'] as String,
        author: (j['author'] as String?) ?? '',
        format: j['format'] as String,
        fileSize: (j['file_size'] as num).toInt(),
        fileName: (j['file_name'] as String?) ?? 'libro',
        totalPages: ((j['total_pages'] as num?) ?? 0).toInt(),
        currentPage: ((j['current_page'] as num?) ?? 0).toInt(),
        scrollOffsetY: ((j['scroll_offset_y'] as num?) ?? 0).toDouble(),
        zoomLevel: ((j['zoom_level'] as num?) ?? 1).toDouble(),
        progressPercent: ((j['progress_percent'] as num?) ?? 0).toDouble(),
        status: (j['status'] as String?) ?? 'unread',
        isFavorite: (j['is_favorite'] as bool?) ?? false,
        lastReadAt: (j['last_read_at'] as num?)?.toInt(),
        updatedAt: (j['updated_at'] as num).toInt(),
      );

  final String fileHash;
  final String title;
  final String author;
  final String format;
  final int fileSize;
  final String fileName;
  final int totalPages;
  final int currentPage;
  final double scrollOffsetY;
  final double zoomLevel;
  final double progressPercent;
  final String status;
  final bool isFavorite;
  final int? lastReadAt;

  /// Reloj lógico (ms epoch) para Last-Write-Wins.
  final int updatedAt;

  Map<String, Object?> toJson() => <String, Object?>{
        'file_hash': fileHash,
        'title': title,
        'author': author,
        'format': format,
        'file_size': fileSize,
        'file_name': fileName,
        'total_pages': totalPages,
        'current_page': currentPage,
        'scroll_offset_y': scrollOffsetY,
        'zoom_level': zoomLevel,
        'progress_percent': progressPercent,
        'status': status,
        'is_favorite': isFavorite,
        'last_read_at': lastReadAt,
        'updated_at': updatedAt,
      };

  @override
  bool operator ==(Object other) =>
      other is SyncBookRecord &&
      other.fileHash == fileHash &&
      other.updatedAt == updatedAt &&
      other.currentPage == currentPage &&
      other.progressPercent == progressPercent &&
      other.isFavorite == isFavorite &&
      other.status == status;

  @override
  int get hashCode => Object.hash(fileHash, updatedAt, currentPage, progressPercent, isFavorite, status);
}

@immutable
class SyncAnnotationRecord {
  const SyncAnnotationRecord({
    required this.id,
    required this.fileHash,
    required this.kind,
    required this.pageNumber,
    required this.selectedText,
    required this.noteContent,
    required this.colorHex,
    required this.isDeleted,
    required this.createdAt,
    required this.updatedAt,
  });

  factory SyncAnnotationRecord.fromJson(Map<String, Object?> j) => SyncAnnotationRecord(
        id: j['id'] as String,
        fileHash: j['file_hash'] as String,
        kind: j['kind'] as String,
        pageNumber: (j['page_number'] as num).toInt(),
        selectedText: (j['selected_text'] as String?) ?? '',
        noteContent: (j['note_content'] as String?) ?? '',
        colorHex: (j['color_hex'] as String?) ?? '#FFE066',
        isDeleted: (j['is_deleted'] as bool?) ?? false,
        createdAt: (j['created_at'] as num).toInt(),
        updatedAt: (j['updated_at'] as num).toInt(),
      );

  final String id;
  final String fileHash;
  final String kind;
  final int pageNumber;
  final String selectedText;
  final String noteContent;
  final String colorHex;
  final bool isDeleted;
  final int createdAt;
  final int updatedAt;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'file_hash': fileHash,
        'kind': kind,
        'page_number': pageNumber,
        'selected_text': selectedText,
        'note_content': noteContent,
        'color_hex': colorHex,
        'is_deleted': isDeleted,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  @override
  bool operator ==(Object other) =>
      other is SyncAnnotationRecord &&
      other.id == id &&
      other.updatedAt == updatedAt &&
      other.isDeleted == isDeleted &&
      other.noteContent == noteContent;

  @override
  int get hashCode => Object.hash(id, updatedAt, isDeleted, noteContent);
}

/// Manifiesto completo de un nodo.
@immutable
class SyncManifest {
  const SyncManifest({
    required this.deviceId,
    required this.deviceName,
    required this.platform,
    required this.generatedAt,
    required this.books,
    required this.annotations,
  });

  factory SyncManifest.fromJson(Map<String, Object?> j) => SyncManifest(
        deviceId: j['device_id'] as String,
        deviceName: j['device_name'] as String,
        platform: j['platform'] as String,
        generatedAt: (j['generated_at'] as num).toInt(),
        books: <SyncBookRecord>[
          for (final Object? b in j['books'] as List<Object?>)
            SyncBookRecord.fromJson(b as Map<String, Object?>),
        ],
        annotations: <SyncAnnotationRecord>[
          for (final Object? a in (j['annotations'] as List<Object?>?) ?? const <Object?>[])
            SyncAnnotationRecord.fromJson(a as Map<String, Object?>),
        ],
      );

  final String deviceId;
  final String deviceName;
  final String platform;
  final int generatedAt;
  final List<SyncBookRecord> books;
  final List<SyncAnnotationRecord> annotations;

  Map<String, Object?> toJson() => <String, Object?>{
        'device_id': deviceId,
        'device_name': deviceName,
        'platform': platform,
        'generated_at': generatedAt,
        'books': <Object?>[for (final SyncBookRecord b in books) b.toJson()],
        'annotations': <Object?>[for (final SyncAnnotationRecord a in annotations) a.toJson()],
      };
}

/// Respuesta de `POST /sync/reconcile`.
@immutable
class ReconcileResponse {
  const ReconcileResponse({required this.merged, required this.needsUpload, required this.available});

  factory ReconcileResponse.fromJson(Map<String, Object?> j) => ReconcileResponse(
        merged: SyncManifest.fromJson(j['merged'] as Map<String, Object?>),
        needsUpload: <String>[for (final Object? h in j['needs_upload'] as List<Object?>) h as String],
        available: <String>[for (final Object? h in j['available'] as List<Object?>) h as String],
      );

  /// Manifiesto del servidor tras fusionar.
  final SyncManifest merged;

  /// Hashes cuyo archivo el servidor no tiene (el cliente debe subirlos).
  final List<String> needsUpload;

  /// Hashes que el servidor tiene y el cliente no (el cliente puede bajarlos).
  final List<String> available;

  Map<String, Object?> toJson() => <String, Object?>{
        'merged': merged.toJson(),
        'needs_upload': needsUpload,
        'available': available,
      };
}

/// Diferencia calculada entre dos manifiestos.
@immutable
class SyncDelta {
  const SyncDelta({
    required this.booksToApply,
    required this.annotationsToApply,
    required this.missingLocally,
    required this.missingRemotely,
  });

  /// Registros remotos que ganan y deben aplicarse localmente.
  final List<SyncBookRecord> booksToApply;
  final List<SyncAnnotationRecord> annotationsToApply;

  /// Libros presentes sólo en el remoto.
  final List<SyncBookRecord> missingLocally;

  /// Hashes presentes sólo localmente.
  final List<String> missingRemotely;

  bool get isEmpty =>
      booksToApply.isEmpty && annotationsToApply.isEmpty && missingLocally.isEmpty && missingRemotely.isEmpty;
}
