import 'dart:async';
import 'dart:ui';

import 'package:flutter/widgets.dart';

import '../errors/error_handler.dart';

typedef FlushCallback = Future<void> Function();

/// Observador global del ciclo de vida. Ante cualquier evento de riesgo
/// (pérdida de foco en Windows, `paused` en Android, bloqueo de pantalla,
/// cierre de ventana) ejecuta todos los volcados registrados.
final class LifecycleCoordinator {
  LifecycleCoordinator._();

  static final LifecycleCoordinator instance = LifecycleCoordinator._();

  final Map<Object, FlushCallback> _flushers = <Object, FlushCallback>{};
  final StreamController<AppLifecycleState> _states =
      StreamController<AppLifecycleState>.broadcast();
  AppLifecycleListener? _listener;

  Stream<AppLifecycleState> get states => _states.stream;

  void install() {
    _listener ??= AppLifecycleListener(
      onStateChange: (AppLifecycleState state) {
        _states.add(state);
        if (state == AppLifecycleState.inactive ||
            state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached) {
          unawaited(flushAll());
        }
      },
      onExitRequested: () async {
        await flushAll();
        return AppExitResponse.exit;
      },
    );
  }

  void register(Object owner, FlushCallback flush) => _flushers[owner] = flush;

  void unregister(Object owner) => _flushers.remove(owner);

  Future<void> flushAll() async {
    for (final FlushCallback f in List<FlushCallback>.of(_flushers.values)) {
      try {
        await f();
      } on Object catch (e, st) {
        GlobalErrorHandler.instance.record(e, st);
      }
    }
  }
}
