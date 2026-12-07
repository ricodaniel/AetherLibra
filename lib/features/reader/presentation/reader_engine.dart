import 'package:material_ui/material_ui.dart';

import '../../../core/theme/aether_theme.dart';
import '../domain/reader_entities.dart';

/// Fragmento seleccionado con la página (base 0) donde realmente está. Una
/// selección que cruza páginas en un PDF produce un fragmento por página.
typedef SelectedPassage = ({int page, String text});

/// Contrato que implementa cada motor de render (PDF, reflowable, cómic).
abstract interface class ReaderEngineDelegate {
  int get pageCount;
  int get currentPage;
  bool get supportsText;

  Future<void> goToPage(int page);
  Future<void> nextPage();
  Future<void> previousPage();
  Future<void> zoomIn();
  Future<void> zoomOut();
  Future<void> resetZoom();

  /// Texto plano de una página (TTS / búsqueda).
  Future<String> pageText(int page);

  /// Selección actual del usuario, por página (vacía si no hay).
  Future<List<SelectedPassage>> selectedPassages();

  String pageLabel(int page);
  Widget buildThumbnail(BuildContext context, int page, double width);
}

/// Puente desacoplado entre el `ZenReaderScreen` y el motor activo.
final class ReaderEngineHandle extends ChangeNotifier {
  ReaderEngineDelegate? _delegate;

  bool get isReady => _delegate != null;
  ReaderEngineDelegate? get delegate => _delegate;

  void attach(ReaderEngineDelegate d) {
    _delegate = d;
    notifyListeners();
  }

  void detach(ReaderEngineDelegate d) {
    if (identical(_delegate, d)) {
      _delegate = null;
    }
  }

  int get pageCount => _delegate?.pageCount ?? 0;
  int get currentPage => _delegate?.currentPage ?? 0;
  bool get supportsText => _delegate?.supportsText ?? false;

  Future<void> goToPage(int p) async => _delegate?.goToPage(p.clamp(0, (pageCount - 1).clamp(0, 1 << 30)));
  Future<void> next() async => _delegate?.nextPage();
  Future<void> previous() async => _delegate?.previousPage();
  Future<void> zoomIn() async => _delegate?.zoomIn();
  Future<void> zoomOut() async => _delegate?.zoomOut();
  Future<void> resetZoom() async => _delegate?.resetZoom();
  Future<String> pageText(int p) async => await _delegate?.pageText(p) ?? '';
  Future<List<SelectedPassage>> selectedPassages() async =>
      await _delegate?.selectedPassages() ?? const <SelectedPassage>[];
  String pageLabel(int p) => _delegate?.pageLabel(p) ?? 'Pág. ${p + 1}';
}

/// Parámetros comunes de construcción de un motor.
final class ReaderEngineConfig {
  const ReaderEngineConfig({
    required this.initial,
    required this.restoreExact,
    required this.palette,
    required this.handle,
    required this.onPosition,
    required this.onTap,
    required this.annotations,
    required this.onAnnotateSelection,
  });

  final ReadingPosition initial;

  /// true si existe una posición guardada que debe restaurarse al milímetro.
  final bool restoreExact;
  final ReaderPalette palette;
  final ReaderEngineHandle handle;
  final ValueChanged<ReadingPosition> onPosition;

  /// Toque simple en coordenadas locales del motor.
  final void Function(Offset local, Size size) onTap;
  final List<AnnotationEntity> annotations;

  /// Solicitud de subrayado/nota desde el menú contextual del motor.
  final void Function(List<SelectedPassage> passages, {required bool asNote}) onAnnotateSelection;
}
