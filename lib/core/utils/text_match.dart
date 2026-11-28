/// Búsqueda tolerante a espacios en blanco, usada para re-localizar
/// subrayados guardados dentro del texto de una página/bloque.
abstract final class TextMatch {
  /// Busca [needle] en [hay] ignorando diferencias de espacios en blanco.
  /// Devuelve el rango `[inicio, fin)` en índices de [hay], o null.
  static (int, int)? findNormalized(String hay, String needle, {int from = 0}) {
    final StringBuffer norm = StringBuffer();
    final List<int> map = <int>[];
    bool lastSpace = false;
    for (int i = from; i < hay.length; i++) {
      final String ch = hay[i];
      final bool space = ch.trim().isEmpty;
      if (space) {
        if (!lastSpace && norm.isNotEmpty) {
          norm.write(' ');
          map.add(i);
        }
        lastSpace = true;
      } else {
        norm.write(ch);
        map.add(i);
        lastSpace = false;
      }
    }
    final String n = needle.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (n.isEmpty) {
      return null;
    }
    final int idx = norm.toString().indexOf(n);
    if (idx < 0) {
      return null;
    }
    return (map[idx], map[idx + n.length - 1] + 1);
  }

  /// Todas las apariciones (sin solapamiento) de [needle] en [hay].
  static List<(int, int)> findAll(String hay, String needle) {
    final List<(int, int)> out = <(int, int)>[];
    int from = 0;
    while (from < hay.length) {
      final (int, int)? r = findNormalized(hay, needle, from: from);
      if (r == null) {
        break;
      }
      out.add(r);
      from = r.$2;
    }
    return out;
  }
}
