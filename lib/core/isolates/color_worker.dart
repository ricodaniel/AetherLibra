import 'dart:isolate';
import 'dart:typed_data';

/// Extracción del color dominante a partir de píxeles crudos, en un isolate.
abstract final class ColorWorker {
  /// [pixels] en RGBA8888 (o BGRA si [bgra] es true). Devuelve ARGB.
  static Future<int> dominantColor(Uint8List pixels, {bool bgra = false}) {
    return Isolate.run<int>(() => computeDominant(pixels, bgra: bgra),
        debugName: 'dominant-color');
  }

  /// Histograma cuantizado (4 bits por canal) ponderado por saturación, para
  /// evitar que fondos blancos/negros dominen el resultado.
  static int computeDominant(Uint8List pixels, {bool bgra = false}) {
    final Map<int, double> buckets = <int, double>{};
    final Map<int, List<int>> sums = <int, List<int>>{};
    for (int i = 0; i + 3 < pixels.length; i += 4) {
      final int a = pixels[i + 3];
      if (a < 128) {
        continue;
      }
      final int r = bgra ? pixels[i + 2] : pixels[i];
      final int g = pixels[i + 1];
      final int b = bgra ? pixels[i] : pixels[i + 2];
      final int maxC = r > g ? (r > b ? r : b) : (g > b ? g : b);
      final int minC = r < g ? (r < b ? r : b) : (g < b ? g : b);
      final double sat = maxC == 0 ? 0 : (maxC - minC) / maxC;
      final double lum = maxC / 255;
      final double weight = 0.15 + sat * (lum > 0.12 && lum < 0.97 ? 1 : 0.2);
      final int key = ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4);
      buckets[key] = (buckets[key] ?? 0) + weight;
      final List<int> s = sums.putIfAbsent(key, () => <int>[0, 0, 0, 0]);
      s[0] += r;
      s[1] += g;
      s[2] += b;
      s[3] += 1;
    }
    if (buckets.isEmpty) {
      return 0xFF005B63;
    }
    int bestKey = buckets.keys.first;
    double best = -1;
    buckets.forEach((int k, double v) {
      if (v > best) {
        best = v;
        bestKey = k;
      }
    });
    final List<int> s = sums[bestKey]!;
    final int r = s[0] ~/ s[3];
    final int g = s[1] ~/ s[3];
    final int b = s[2] ~/ s[3];
    return 0xFF000000 | (r << 16) | (g << 8) | b;
  }
}
