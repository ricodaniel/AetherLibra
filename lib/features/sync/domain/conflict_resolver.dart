import 'sync_models.dart';

/// Resolución determinista de conflictos (Last-Write-Wins).
///
/// Ambos nodos ejecutan exactamente la misma función sobre los mismos datos y
/// convergen al mismo resultado, sin coordinación:
/// 1. Gana el `updated_at` mayor.
/// 2. Empate → gana el mayor progreso (nunca se "retrocede" lectura).
/// 3. Empate → orden lexicográfico estable de la serialización.
abstract final class ConflictResolver {
  static SyncBookRecord resolveBook(SyncBookRecord a, SyncBookRecord b) {
    assert(a.fileHash == b.fileHash, 'Sólo se comparan versiones del mismo archivo');
    if (a.updatedAt != b.updatedAt) {
      return a.updatedAt > b.updatedAt ? a : b;
    }
    if (a.progressPercent != b.progressPercent) {
      return a.progressPercent > b.progressPercent ? a : b;
    }
    if (a.currentPage != b.currentPage) {
      return a.currentPage > b.currentPage ? a : b;
    }
    // Desempate final sobre el estado sincronizable únicamente: metadatos
    // derivados (nº de páginas, nombre de archivo) no generan conflictos.
    final int cmp = _stateKey(a).compareTo(_stateKey(b));
    return cmp >= 0 ? a : b;
  }

  static String _stateKey(SyncBookRecord r) =>
      '${r.status}|${r.isFavorite ? 1 : 0}|${r.scrollOffsetY.toStringAsFixed(6)}|'
      '${r.zoomLevel.toStringAsFixed(6)}|${r.lastReadAt ?? 0}';

  static SyncAnnotationRecord resolveAnnotation(SyncAnnotationRecord a, SyncAnnotationRecord b) {
    if (a.updatedAt != b.updatedAt) {
      return a.updatedAt > b.updatedAt ? a : b;
    }
    // Las lápidas ganan en empate: un borrado no "resucita".
    if (a.isDeleted != b.isDeleted) {
      return a.isDeleted ? a : b;
    }
    return a.noteContent.compareTo(b.noteContent) >= 0 ? a : b;
  }

  /// Calcula qué debe aplicar el nodo local a partir del manifiesto remoto.
  static SyncDelta diff({required SyncManifest local, required SyncManifest remote}) {
    final Map<String, SyncBookRecord> localBooks = <String, SyncBookRecord>{
      for (final SyncBookRecord b in local.books) b.fileHash: b,
    };
    final Map<String, SyncBookRecord> remoteBooks = <String, SyncBookRecord>{
      for (final SyncBookRecord b in remote.books) b.fileHash: b,
    };

    final List<SyncBookRecord> apply = <SyncBookRecord>[];
    final List<SyncBookRecord> missingLocally = <SyncBookRecord>[];
    remoteBooks.forEach((String hash, SyncBookRecord r) {
      final SyncBookRecord? l = localBooks[hash];
      if (l == null) {
        missingLocally.add(r);
      } else if (!identical(resolveBook(l, r), l)) {
        apply.add(r);
      }
    });
    final List<String> missingRemotely = <String>[
      for (final String h in localBooks.keys)
        if (!remoteBooks.containsKey(h)) h,
    ]..sort();

    final Map<String, SyncAnnotationRecord> localAnn = <String, SyncAnnotationRecord>{
      for (final SyncAnnotationRecord a in local.annotations) a.id: a,
    };
    final List<SyncAnnotationRecord> annApply = <SyncAnnotationRecord>[];
    for (final SyncAnnotationRecord r in remote.annotations) {
      final SyncAnnotationRecord? l = localAnn[r.id];
      if (l == null || !identical(resolveAnnotation(l, r), l)) {
        annApply.add(r);
      }
    }

    missingLocally.sort((SyncBookRecord a, SyncBookRecord b) => a.fileHash.compareTo(b.fileHash));
    return SyncDelta(
      booksToApply: apply,
      annotationsToApply: annApply,
      missingLocally: missingLocally,
      missingRemotely: missingRemotely,
    );
  }
}
