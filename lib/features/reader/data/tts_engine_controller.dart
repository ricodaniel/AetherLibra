import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../../../core/errors/error_handler.dart';

enum TtsState { idle, speaking, paused }

/// Lectura asistida por voz 100 % offline (SAPI en Windows, motor del sistema
/// en Android). Divide el texto en fragmentos seguros y encadena páginas.
final class TtsEngineController extends ChangeNotifier {
  TtsEngineController();

  final FlutterTts _tts = FlutterTts();
  final List<String> _queue = <String>[];
  bool _initialized = false;
  TtsState _state = TtsState.idle;
  double _rate = Platform.isAndroid ? 0.5 : 1.0;

  /// Se invoca cuando termina el texto de la página actual.
  VoidCallback? onPageFinished;

  TtsState get state => _state;
  double get rate => _rate;
  bool get isActive => _state != TtsState.idle;

  static const int _maxChunk = 3500;

  Future<void> _ensureInit() async {
    if (_initialized) {
      return;
    }
    _initialized = true;
    try {
      for (final String lang in <String>['es-ES', 'es-MX', 'es-US', 'es']) {
        final Object? ok = await _tts.isLanguageAvailable(lang);
        if (ok == true || ok == 1) {
          await _tts.setLanguage(lang);
          break;
        }
      }
    } on Object catch (e) {
      GlobalErrorHandler.instance.record(e);
    }
    await _tts.setSpeechRate(_rate);
    await _tts.awaitSpeakCompletion(true);
    _tts.setCompletionHandler(_next);
  }

  Future<void> speak(String text) async {
    await _ensureInit();
    await _tts.stop();
    _queue
      ..clear()
      ..addAll(_chunk(text));
    if (_queue.isEmpty) {
      _setState(TtsState.idle);
      onPageFinished?.call();
      return;
    }
    _setState(TtsState.speaking);
    unawaited(_speakHead());
  }

  Future<void> _speakHead() async {
    if (_queue.isEmpty || _state != TtsState.speaking) {
      return;
    }
    try {
      await _tts.speak(_queue.first);
    } on Object catch (e) {
      GlobalErrorHandler.instance.record(e);
      await stop();
    }
  }

  void _next() {
    if (_state != TtsState.speaking) {
      return;
    }
    if (_queue.isNotEmpty) {
      _queue.removeAt(0);
    }
    if (_queue.isEmpty) {
      onPageFinished?.call();
      return;
    }
    unawaited(_speakHead());
  }

  Future<void> pause() async {
    if (_state != TtsState.speaking) {
      return;
    }
    _setState(TtsState.paused);
    // Windows no soporta pausa nativa fiable: se detiene y se reanuda el
    // fragmento actual.
    await _tts.stop();
  }

  Future<void> resume() async {
    if (_state != TtsState.paused) {
      return;
    }
    _setState(TtsState.speaking);
    await _speakHead();
  }

  Future<void> stop() async {
    _queue.clear();
    _setState(TtsState.idle);
    try {
      await _tts.stop();
    } on Object {
      // El motor puede no estar inicializado.
    }
  }

  Future<void> setRate(double rate) async {
    _rate = rate;
    await _tts.setSpeechRate(rate);
    notifyListeners();
  }

  void _setState(TtsState s) {
    if (_state != s) {
      _state = s;
      notifyListeners();
    }
  }

  static List<String> _chunk(String text) {
    final String clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.isEmpty) {
      return <String>[];
    }
    final List<String> out = <String>[];
    final RegExp sentence = RegExp(r'[^.!?…]+[.!?…]*\s*');
    final StringBuffer buf = StringBuffer();
    for (final Match m in sentence.allMatches(clean)) {
      final String s = m[0]!;
      if (buf.length + s.length > _maxChunk && buf.isNotEmpty) {
        out.add(buf.toString().trim());
        buf.clear();
      }
      if (s.length > _maxChunk) {
        for (int i = 0; i < s.length; i += _maxChunk) {
          out.add(s.substring(i, (i + _maxChunk).clamp(0, s.length)));
        }
      } else {
        buf.write(s);
      }
    }
    if (buf.isNotEmpty) {
      out.add(buf.toString().trim());
    }
    return out;
  }

  @override
  void dispose() {
    unawaited(_tts.stop());
    super.dispose();
  }
}
