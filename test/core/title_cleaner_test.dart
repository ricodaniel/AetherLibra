import 'package:aether_libra/features/library/data/book_title_service.dart';
import 'package:aether_libra/features/library/domain/title_cleaner.dart';
import 'package:test/test.dart';

void main() {
  group('TitleCleaner.fromFileName — sólo el nombre del libro', () {
    test('quita web, fecha y código, y separa palabras pegadas', () {
      expect(TitleCleaner.fromFileName('pdlibros-48leyesdelpoder-240410142145-3bbbcbea.pdf'), '48 Leyes del poder');
      expect(TitleCleaner.fromFileName('pdlibros-48leyesdelpoder-240410142145-3bbbcbea (2).pdf'), '48 Leyes del poder');
    });

    test('separa "Título - Autor" y deja sólo el título', () {
      expect(TitleCleaner.fromFileName('After - Anna Todd (2).pdf'), 'After');
      expect(TitleCleaner.authorFromFileName('After - Anna Todd (2).pdf'), 'Anna Todd');
      expect(TitleCleaner.fromFileName('Gabriel García Márquez - Cien años de soledad.epub'), 'Cien años de soledad');
    });

    test('quita el autor conocido pegado al nombre', () {
      expect(
        TitleCleaner.fromFileName('orgullo-y-prejuicio-jane-austen (2).pdf', knownAuthor: 'Jane Austen'),
        'Orgullo y prejuicio',
      );
    });

    test('quita paréntesis de edición y webs', () {
      expect(TitleCleaner.fromFileName('Dune (Spanish Edition) [z-lib.org].epub'), 'Dune');
    });

    test('no rompe subtítulos que no son un autor', () {
      expect(TitleCleaner.fromFileName('Harry Potter - la piedra filosofal.pdf'), 'Harry Potter - la piedra filosofal');
    });

    test('no parte palabras normales', () {
      expect(TitleCleaner.fromFileName('infidelidad.pdf'), 'Infidelidad');
      expect(TitleCleaner.fromFileName('El modelo.pdf'), 'El modelo');
    });
  });

  group('TitleCleaner.fromMetadata', () {
    test('rechaza títulos que son un capítulo', () {
      expect(TitleCleaner.fromMetadata('Capítulo 1', fileName: 'orgullo-y-prejuicio-jane-austen.pdf'), isNull);
      expect(TitleCleaner.fromMetadata('Chapter IV', fileName: 'x.pdf'), isNull);
    });

    test('quita el autor del título', () {
      expect(
        TitleCleaner.fromMetadata('Orgullo y prejuicio, de Jane Austen', fileName: 'x.pdf', author: 'Jane Austen'),
        'Orgullo y prejuicio',
      );
      expect(TitleCleaner.fromMetadata('After - Anna Todd', fileName: 'x.pdf', author: 'Anna Todd'), 'After');
    });

    test('acepta un título correcto tal cual', () {
      expect(TitleCleaner.fromMetadata('After', fileName: 'After - Anna Todd.pdf', author: 'Anna Todd'), 'After');
    });
  });

  test('autor de metadatos sin edición ni ISBN', () {
    expect(
      TitleCleaner.authorFromMetadata('Robert Greene y Joos Elffers -21a ed.- ISBN 978-950-08-3768-2'),
      'Robert Greene y Joos Elffers',
    );
    expect(TitleCleaner.authorFromMetadata('Jane Austen'), 'Jane Austen');
    expect(TitleCleaner.authorFromMetadata('ISBN 978-950-08-3768-2'), isNull);
    // Autor ya guardado por una versión anterior: se limpia aunque el título
    // ya esté bien; uno limpio (o vacío) no se toca.
    expect(
      BookTitleService.cleanedStoredAuthor('Robert Greene y Joos Elffers -21a ed.- ISBN 978-950-08-3768-2'),
      'Robert Greene y Joos Elffers',
    );
    expect(BookTitleService.cleanedStoredAuthor('Jane Austen'), isNull);
    expect(BookTitleService.cleanedStoredAuthor(''), isNull);
  });

  test('reconoce el título que generaba la versión anterior', () {
    expect(TitleCleaner.previousFromFileName('pdlibros-48leyesdelpoder-240410142145-3bbbcbea.pdf'), '48 Leyesdelpoder');
  });
}
