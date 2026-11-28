/// Formateadores con convención hispana (coma decimal).
abstract final class Formatters {
  static const List<String> _units = <String>['B', 'kB', 'MB', 'GB', 'TB'];

  /// `2203008` → `2,1 MB`; `47104` → `46 kB`.
  static String bytes(int bytes) {
    if (bytes <= 0) {
      return '0 B';
    }
    double value = bytes.toDouble();
    int unit = 0;
    while (value >= 1024 && unit < _units.length - 1) {
      value /= 1024;
      unit++;
    }
    final String number = (unit == 0 || value >= 100)
        ? value.round().toString()
        : (value >= 10 ? value.round().toString() : value.toStringAsFixed(1));
    return '${number.replaceAll('.', ',')} ${_units[unit]}';
  }

  /// Duración compacta: `~18 min`, `~2 h 05 min`.
  static String duration(Duration d, {bool approx = false}) {
    final String prefix = approx ? '~' : '';
    final int minutes = d.inMinutes;
    if (minutes < 1) {
      return '$prefix${d.inSeconds} s';
    }
    if (minutes < 60) {
      return '$prefix$minutes min';
    }
    final int h = d.inHours;
    final int m = minutes % 60;
    return '$prefix$h h ${m.toString().padLeft(2, '0')} min';
  }

  /// Temporizador `mm:ss`.
  static String clock(Duration d) {
    final int m = d.inMinutes;
    final int s = d.inSeconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  static String percent(double fraction) =>
      '${(fraction.clamp(0, 1) * 100).round()} %';

  static String date(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  static String dateTime(DateTime d) =>
      '${date(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  /// Fecha relativa breve para la biblioteca.
  static String relative(DateTime d, {DateTime? now}) {
    final Duration diff = (now ?? DateTime.now()).difference(d);
    if (diff.inMinutes < 1) {
      return 'ahora';
    }
    if (diff.inMinutes < 60) {
      return 'hace ${diff.inMinutes} min';
    }
    if (diff.inHours < 24) {
      return 'hace ${diff.inHours} h';
    }
    if (diff.inDays < 7) {
      return 'hace ${diff.inDays} d';
    }
    return date(d);
  }
}
