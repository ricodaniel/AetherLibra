import 'package:aether_libra/features/sync/domain/conflict_resolver.dart';
import 'package:aether_libra/features/sync/domain/sync_models.dart';
import 'package:flutter_test/flutter_test.dart';

SyncBookRecord _rec(String hash, {int updated = 1000, int page = 0, double progress = 0, bool fav = false}) =>
    SyncBookRecord(
      fileHash: hash,
      title: 'T',
      author: '',
      format: 'pdf',
      fileSize: 1,
      fileName: 'x.pdf',
      totalPages: 100,
      currentPage: page,
      scrollOffsetY: 0,
      zoomLevel: 1,
      progressPercent: progress,
      status: 'reading',
      isFavorite: fav,
      updatedAt: updated,
    );

SyncManifest _manifest(List<SyncBookRecord> books, [List<SyncAnnotationRecord> anns = const <SyncAnnotationRecord>[]]) =>
    SyncManifest(deviceId: 'd', deviceName: 'n', platform: 'test', generatedAt: 0, books: books, annotations: anns);

SyncAnnotationRecord _ann(String id, {int updated = 1, bool deleted = false, String note = ''}) => SyncAnnotationRecord(
      id: id,
      fileHash: 'h1',
      kind: 'note',
      pageNumber: 1,
      selectedText: '',
      noteContent: note,
      colorHex: '#FFE066',
      isDeleted: deleted,
      createdAt: 0,
      updatedAt: updated,
    );

void main() {
  group('ConflictResolver.resolveBook', () {
    test('gana el updated_at más reciente', () {
      final SyncBookRecord a = _rec('h', updated: 10, page: 5);
      final SyncBookRecord b = _rec('h', updated: 20, page: 2);
      expect(ConflictResolver.resolveBook(a, b), same(b));
      expect(ConflictResolver.resolveBook(b, a), same(b));
    });

    test('empate de reloj → mayor progreso (nunca retrocede)', () {
      final SyncBookRecord a = _rec('h', progress: 0.4);
      final SyncBookRecord b = _rec('h', progress: 0.7);
      expect(ConflictResolver.resolveBook(a, b), same(b));
      expect(ConflictResolver.resolveBook(b, a), same(b));
    });

    test('es determinista y conmutativo en empate total', () {
      final SyncBookRecord a = _rec('h', fav: true);
      final SyncBookRecord b = _rec('h');
      expect(ConflictResolver.resolveBook(a, b).isFavorite, ConflictResolver.resolveBook(b, a).isFavorite);
    });
  });

  group('ConflictResolver.resolveAnnotation', () {
    test('la lápida gana en empate', () {
      final SyncAnnotationRecord live = _ann('1');
      final SyncAnnotationRecord dead = _ann('1', deleted: true);
      expect(ConflictResolver.resolveAnnotation(live, dead).isDeleted, isTrue);
      expect(ConflictResolver.resolveAnnotation(dead, live).isDeleted, isTrue);
    });

    test('una edición posterior resucita sobre un borrado anterior', () {
      final SyncAnnotationRecord dead = _ann('1', deleted: true);
      final SyncAnnotationRecord edited = _ann('1', updated: 5, note: 'nuevo');
      expect(ConflictResolver.resolveAnnotation(dead, edited).noteContent, 'nuevo');
    });
  });

  group('ConflictResolver.diff', () {
    test('clasifica aplicar / faltantes en ambos lados', () {
      final SyncManifest local = _manifest(<SyncBookRecord>[_rec('h1', updated: 5), _rec('h2'), _rec('h3', updated: 50)]);
      final SyncManifest remote = _manifest(
        <SyncBookRecord>[_rec('h1', updated: 9, page: 30), _rec('h3', updated: 10), _rec('h4')],
        <SyncAnnotationRecord>[_ann('a1', updated: 3)],
      );
      final SyncDelta d = ConflictResolver.diff(local: local, remote: remote);
      expect(d.booksToApply.map((SyncBookRecord b) => b.fileHash), <String>['h1']);
      expect(d.missingLocally.map((SyncBookRecord b) => b.fileHash), <String>['h4']);
      expect(d.missingRemotely, <String>['h2']);
      expect(d.annotationsToApply.single.id, 'a1');
    });

    test('manifiestos idénticos no generan delta', () {
      final SyncManifest m = _manifest(<SyncBookRecord>[_rec('h1')], <SyncAnnotationRecord>[_ann('a')]);
      expect(ConflictResolver.diff(local: m, remote: m).isEmpty, isTrue);
    });

    test('convergencia: aplicar el diff en ambos sentidos produce el mismo estado', () {
      final SyncManifest a = _manifest(<SyncBookRecord>[_rec('h1', updated: 5, page: 10), _rec('h2', updated: 30, page: 3)]);
      final SyncManifest b = _manifest(<SyncBookRecord>[_rec('h1', updated: 8, page: 2), _rec('h2', updated: 30, page: 7, progress: 0.07)]);
      Map<String, int> merge(SyncManifest self, SyncManifest other) {
        final Map<String, SyncBookRecord> s = <String, SyncBookRecord>{for (final SyncBookRecord r in self.books) r.fileHash: r};
        for (final SyncBookRecord r in ConflictResolver.diff(local: self, remote: other).booksToApply) {
          s[r.fileHash] = r;
        }
        return s.map((String k, SyncBookRecord v) => MapEntry<String, int>(k, v.currentPage));
      }

      expect(merge(a, b), merge(b, a));
      expect(merge(a, b), <String, int>{'h1': 2, 'h2': 7});
    });
  });

  test('serialización JSON de ida y vuelta', () {
    final SyncManifest m = _manifest(<SyncBookRecord>[_rec('h1', page: 7, fav: true)], <SyncAnnotationRecord>[_ann('a', note: 'n')]);
    final SyncManifest back = SyncManifest.fromJson(m.toJson());
    expect(back.books.single, m.books.single);
    expect(back.annotations.single, m.annotations.single);
  });
}
