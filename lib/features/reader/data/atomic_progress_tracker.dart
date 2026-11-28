import 'dart:async';
import 'dart:ui';

import 'package:uuid/uuid.dart';

import '../../../core/constants/aether_metrics.dart';
import '../../../core/errors/error_handler.dart';
import '../../../core/lifecycle/lifecycle_coordinator.dart';
import '../domain/reader_entities.dart';

/// Motor de persistencia milimétrica ("Zero-Loss Resume").
///
/// * Cada cambio de posición se agrupa con un debounce de 150 ms y se escribe
///   en una transacción atómica.
/// * Ante `inactive/hidden/paused/detached` o cierre de ventana, el
///   [LifecycleCoordinator] fuerza un volcado inmediato.
/// * Al cerrar registra la sesión en `reading_logs` (sólo tiempo activo).
final class AtomicProgressTracker {
  AtomicProgressTracker({
    required ProgressRepository repository,
    required this.bookId,
    required ReadingPosition initial,
    this.debounce = AetherMetrics.progressDebounce,
  })  : _repo = repository,
        _last = initial,
        _startPage = initial.page {
    _visited.add(initial.page);
    _active.start();
    LifecycleCoordinator.instance.register(this, flush);
    _lifecycleSub = LifecycleCoordinator.instance.states.listen(_onLifecycle);
  }

  final ProgressRepository _repo;
  final String bookId;
  final Duration debounce;

  final DateTime _startedAt = DateTime.now();
  final Stopwatch _active = Stopwatch();
  final Set<int> _visited = <int>{};
  final int _startPage;
  late final StreamSubscription<AppLifecycleState> _lifecycleSub;

  ReadingPosition _last;
  ReadingPosition? _pending;
  Timer? _timer;
  Future<void> _writing = Future<void>.value();
  bool _closed = false;

  ReadingPosition get position => _pending ?? _last;
  Duration get activeTime => _active.elapsed;

  void update(ReadingPosition next) {
    if (_closed || next == position) {
      return;
    }
    _pending = next;
    _visited.add(next.page);
    _timer?.cancel();
    _timer = Timer(debounce, () => unawaited(flush()));
  }

  /// Escribe inmediatamente la posición pendiente (serializado).
  Future<void> flush() {
    _timer?.cancel();
    final ReadingPosition? p = _pending;
    if (p == null) {
      return _writing;
    }
    _pending = null;
    _writing = _writing.then((_) async {
      try {
        await _repo.savePosition(bookId, p);
        _last = p;
      } on Object catch (e, st) {
        // Reintento en el próximo evento: se conserva la posición.
        _pending ??= p;
        GlobalErrorHandler.instance.record(e, st);
      }
    });
    return _writing;
  }

  void _onLifecycle(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      if (!_active.isRunning) {
        _active.start();
      }
    } else if (s == AppLifecycleState.paused || s == AppLifecycleState.hidden) {
      _active.stop();
    }
  }

  Future<void> close() async {
    if (_closed) {
      return;
    }
    _closed = true;
    await flush();
    _active.stop();
    await _lifecycleSub.cancel();
    LifecycleCoordinator.instance.unregister(this);
    final int seconds = _active.elapsed.inSeconds;
    if (seconds < 10) {
      return;
    }
    try {
      await _repo.addReadingLog(ReadingLogEntry(
        id: const Uuid().v4(),
        bookId: bookId,
        startedAt: _startedAt,
        endedAt: DateTime.now(),
        durationSeconds: seconds,
        pagesRead: (_visited.length - 1).clamp(0, 1 << 20),
        startPage: _startPage,
        endPage: _last.page,
      ));
    } on Object catch (e, st) {
      GlobalErrorHandler.instance.record(e, st);
    }
  }
}
