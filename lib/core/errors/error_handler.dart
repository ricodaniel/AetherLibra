import 'dart:async';

import 'package:flutter/foundation.dart';

import 'failures.dart';

/// Registro global de errores: captura errores de framework y de zonas
/// asíncronas, los conserva en un búfer circular y los expone a la UI.
final class GlobalErrorHandler {
  GlobalErrorHandler._();

  static final GlobalErrorHandler instance = GlobalErrorHandler._();

  static const int _bufferSize = 100;
  final List<String> _recent = <String>[];
  final StreamController<String> _events = StreamController<String>.broadcast();

  Stream<String> get events => _events.stream;
  List<String> get recent => List<String>.unmodifiable(_recent);

  void install() {
    final FlutterExceptionHandler? previous = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      record(details.exception, details.stack);
      previous?.call(details);
    };
    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      record(error, stack);
      return true;
    };
  }

  void record(Object error, [StackTrace? stack]) {
    final String line = error is Failure ? error.message : error.toString();
    _recent.add('${DateTime.now().toIso8601String()} $line');
    if (_recent.length > _bufferSize) {
      _recent.removeAt(0);
    }
    if (!_events.isClosed) {
      _events.add(line);
    }
    debugPrint('[AetherLibra] $error');
    if (stack != null && kDebugMode) {
      debugPrintStack(stackTrace: stack, maxFrames: 12);
    }
  }
}
