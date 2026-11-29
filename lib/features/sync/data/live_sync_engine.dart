import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import '../../../core/constants/network_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/settings_store.dart';
import '../../../core/errors/error_handler.dart';
import '../../../core/errors/failures.dart';
import '../domain/sync_models.dart';
import 'aether_sync_client.dart';
import 'qr_pairing_service.dart';
import 'sync_service.dart';

enum LiveStatus { off, connecting, live, offline, paused }

final class LiveSyncSnapshot {
  const LiveSyncSnapshot(this.status, {this.peerName = '', this.lastSyncAt, this.message});

  static const LiveSyncSnapshot off = LiveSyncSnapshot(LiveStatus.off);

  final LiveStatus status;
  final String peerName;
  final DateTime? lastSyncAt;
  final String? message;
}

/// Sincronización en tiempo real del celular con el PC emparejado por QR.
///
/// * **Recibir:** long-poll a `GET /changes`; el PC responde en cuanto cambia
///   un progreso, favorito o nota, así que el celular se actualiza al instante.
/// * **Enviar:** cada escritura local de `books`/`annotations` dispara (con un
///   debounce corto) un `POST /sync/push` con sólo lo modificado.
/// * Si aparece un libro que falta en alguno de los dos lados, lanza una
///   sincronización completa (transferencia de archivos verificada).
/// * La conexión siempre la inicia el celular; reconecta con espera
///   exponencial (2 → 30 s) y se pausa en segundo plano para ahorrar batería.
final class LiveSyncEngine {
  LiveSyncEngine({
    required this._service,
    required this._client,
    required this._settings,
    required this._dbChanges,
    this.pushDebounce = const Duration(milliseconds: 1200),
    this.waitSeconds = NetworkConstants.liveWaitSeconds,
  });

  final SyncService _service;
  final AetherSyncClient _client;
  final SettingsStore _settings;
  final Stream<Set<String>> _dbChanges;
  final Duration pushDebounce;
  final int waitSeconds;

  final StreamController<LiveSyncSnapshot> _snapshots = StreamController<LiveSyncSnapshot>.broadcast();
  LiveSyncSnapshot _current = LiveSyncSnapshot.off;

  PairingInfo? _info;
  bool _running = false;
  bool _paused = false;
  int _generation = 0;
  int _cursor = 0;
  int _pushCursor = 0;
  StreamSubscription<Set<String>>? _dbSub;
  Timer? _pushTimer;
  HttpClient? _pollClient;
  Completer<void> _wake = Completer<void>();
  bool _pushing = false;
  bool _pushAgain = false;
  Future<void>? _fullSync;

  Stream<LiveSyncSnapshot> get snapshots => _snapshots.stream;
  LiveSyncSnapshot get current => _current;
  PairingInfo? get pairing => _info;
  bool get isRunning => _running;

  Future<void> start(PairingInfo info) async {
    await stop();
    _info = info;
    _running = true;
    _paused = false;
    _cursor = -1;
    _known.clear();
    _pushCursor = int.tryParse(await _settings.get(SettingsStore.livePushCursorKey) ?? '') ?? -1;
    final int gen = ++_generation;
    _emit(LiveStatus.connecting);
    _dbSub = _dbChanges
        .where((Set<String> t) => t.contains(Tables.books) || t.contains(Tables.annotations))
        .listen((_) => _schedulePush());
    _schedulePush(immediate: true);
    unawaited(_loop(gen));
  }

  Future<void> stop() async {
    _running = false;
    _generation++;
    _pushTimer?.cancel();
    await _dbSub?.cancel();
    _dbSub = null;
    _pollClient?.close(force: true);
    _pollClient = null;
    _wakeUp();
    _emit(LiveStatus.off);
  }

  /// Segundo plano: deja de escuchar (el envío pendiente se hace antes).
  void pause() {
    if (!_running || _paused) {
      return;
    }
    _paused = true;
    _pollClient?.close(force: true);
    _emit(LiveStatus.paused);
  }

  void resume() {
    if (!_running || !_paused) {
      return;
    }
    _paused = false;
    _emit(LiveStatus.connecting);
    _wakeUp();
    _schedulePush(immediate: true);
  }

  /// Envía inmediatamente lo pendiente (p. ej. al salir de la app).
  Future<void> pushNow() {
    _pushTimer?.cancel();
    return _push();
  }

  Future<void> dispose() async {
    await stop();
    await _snapshots.close();
  }

  // ------------------------------------------------------------- Recepción

  Future<void> _loop(int gen) async {
    int backoff = 2;
    while (_running && gen == _generation) {
      if (_paused) {
        await _sleep(null);
        continue;
      }
      try {
        final ({int cursor, SyncManifest manifest}) r = await _client.pullChanges(
          _info!,
          since: _cursor,
          waitSeconds: waitSeconds,
          onClient: (HttpClient c) => _pollClient = c,
        );
        _pollClient = null;
        if (!_running || gen != _generation) {
          break;
        }
        _cursor = r.cursor;
        final SyncDelta delta = await _service.applyRemote(r.manifest);
        _remember(r.manifest);
        if (delta.missingLocally.isNotEmpty) {
          await _runFullSync();
        }
        backoff = 2;
        _emit(LiveStatus.live, lastSyncAt: DateTime.now());
      } on Object catch (e) {
        _pollClient = null;
        if (!_running || gen != _generation) {
          break;
        }
        if (_paused) {
          continue;
        }
        _emit(LiveStatus.offline, message: _describe(e));
        await _sleep(Duration(seconds: backoff));
        backoff = math.min(backoff * 2, 30);
      }
    }
  }

  // ---------------------------------------------------------------- Envío

  void _schedulePush({bool immediate = false}) {
    if (!_running) {
      return;
    }
    _pushTimer?.cancel();
    _pushTimer = Timer(immediate ? Duration.zero : pushDebounce, () => unawaited(_push()));
  }

  Future<void> _push() async {
    final PairingInfo? info = _info;
    if (!_running || info == null) {
      return;
    }
    if (_pushing) {
      _pushAgain = true;
      return;
    }
    _pushing = true;
    try {
      do {
        _pushAgain = false;
        final ({int cursor, SyncManifest manifest}) local = await _service.changesSince(_pushCursor);
        // Lo recién recibido del PC también incrementa la secuencia local:
        // se filtra por huella para no devolvérselo (sin ecos ni bucles).
        final SyncManifest partial = _withoutEchoes(local.manifest);
        if (partial.books.isNotEmpty || partial.annotations.isNotEmpty) {
          final List<String> missing = await _client.pushChanges(info, partial);
          _remember(partial);
          if (missing.isNotEmpty) {
            await _runFullSync();
          }
          if (_current.status != LiveStatus.paused) {
            _emit(LiveStatus.live, lastSyncAt: DateTime.now());
          }
        }
        if (local.cursor != _pushCursor) {
          _pushCursor = local.cursor;
          await _settings.set(SettingsStore.livePushCursorKey, '${local.cursor}');
        }
      } while (_pushAgain && _running);
    } on Object catch (e) {
      // Sin conexión: el cursor no avanza y se reintenta en el próximo cambio
      // o al reconectar.
      if (_running && !_paused) {
        _emit(LiveStatus.offline, message: _describe(e));
      }
    } finally {
      _pushing = false;
    }
  }

  Future<void> _runFullSync() {
    final PairingInfo? info = _info;
    if (info == null) {
      return Future<void>.value();
    }
    return _fullSync ??= () async {
      try {
        await _client.synchronize(info);
      } on Object catch (e, st) {
        GlobalErrorHandler.instance.record(e, st);
      } finally {
        _fullSync = null;
      }
    }();
  }

  // -------------------------------------------------------------- Huellas

  /// Última versión conocida (enviada o recibida) de cada registro.
  final Map<String, String> _known = <String, String>{};

  static String _bookFp(SyncBookRecord b) =>
      '${b.updatedAt}|${b.status}|${b.isFavorite}|${b.currentPage}|${b.scrollOffsetY}|${b.zoomLevel}';

  static String _annFp(SyncAnnotationRecord a) =>
      '${a.updatedAt}|${a.isDeleted}|${a.colorHex}|${a.noteContent}';

  void _remember(SyncManifest m) {
    for (final SyncBookRecord b in m.books) {
      _known['b:${b.fileHash}'] = _bookFp(b);
    }
    for (final SyncAnnotationRecord a in m.annotations) {
      _known['a:${a.id}'] = _annFp(a);
    }
  }

  SyncManifest _withoutEchoes(SyncManifest m) => SyncManifest(
        deviceId: m.deviceId,
        deviceName: m.deviceName,
        platform: m.platform,
        generatedAt: m.generatedAt,
        books: <SyncBookRecord>[
          for (final SyncBookRecord b in m.books)
            if (_known['b:${b.fileHash}'] != _bookFp(b)) b,
        ],
        annotations: <SyncAnnotationRecord>[
          for (final SyncAnnotationRecord a in m.annotations)
            if (_known['a:${a.id}'] != _annFp(a)) a,
        ],
      );

  // -------------------------------------------------------------- Helpers

  Future<void> _sleep(Duration? d) async {
    if (_wake.isCompleted) {
      _wake = Completer<void>();
    }
    await Future.any(<Future<void>>[
      _wake.future,
      if (d != null) Future<void>.delayed(d),
    ]);
  }

  void _wakeUp() {
    if (!_wake.isCompleted) {
      _wake.complete();
    }
  }

  void _emit(LiveStatus s, {DateTime? lastSyncAt, String? message}) {
    _current = LiveSyncSnapshot(
      s,
      peerName: _info?.name ?? '',
      lastSyncAt: lastSyncAt ?? _current.lastSyncAt,
      message: message,
    );
    if (!_snapshots.isClosed) {
      _snapshots.add(_current);
    }
  }

  static String _describe(Object e) {
    if (e is SecurityFailure) {
      return 'El PC rechazó el código. Vuelve a escanear el QR.';
    }
    if (e is Failure) {
      return '${e.message}. Reintentando…';
    }
    return 'Sin conexión con el PC. Reintentando…';
  }
}
