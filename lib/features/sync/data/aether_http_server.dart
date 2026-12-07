import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';

import '../../../core/constants/network_constants.dart';
import '../../../core/errors/error_handler.dart';
import '../../../core/errors/failures.dart';
import '../../../core/utils/path_sanitizer.dart';
import '../domain/sync_models.dart';
import 'qr_pairing_service.dart';
import 'sync_service.dart';

/// Evento legible para el registro en vivo del Hub.
final class SyncServerEvent {
  SyncServerEvent(this.message, {this.isError = false}) : at = DateTime.now();

  final DateTime at;
  final String message;
  final bool isError;
}

/// Nodo servidor AetherSync (Shelf) sobre la LAN (puerto 47615 o reserva).
///
/// Seguridad:
/// * Token efímero obligatorio (comparación en tiempo constante) salvo
///   `/health`; bloqueo temporal por IP tras intentos fallidos.
/// * Los parámetros `:hash` se validan como SHA-256 y los archivos se
///   resuelven desde la BD, nunca desde rutas recibidas → sin Path Traversal.
/// * Nombres de subida saneados y confinados a la biblioteca; límites de
///   tamaño de cuerpo.
final class AetherHttpServer {
  AetherHttpServer({required this._service, required String token, this.port = NetworkConstants.syncPort})
      : _token = QrPairingService.normalizeToken(token);

  final SyncService _service;
  final String _token;
  final int port;

  HttpServer? _server;
  final StreamController<SyncServerEvent> _events = StreamController<SyncServerEvent>.broadcast();
  final Map<String, ({int count, DateTime since})> _failures = <String, ({int count, DateTime since})>{};

  static const int _maxJsonBytes = 48 * 1024 * 1024;
  static const int _maxFailures = 12;

  Stream<SyncServerEvent> get events => _events.stream;
  bool get isRunning => _server != null;
  String get token => _token;

  Future<void> start() async {
    if (_server != null) {
      return;
    }
    final Handler handler = const Pipeline()
        .addMiddleware(_errorBoundary())
        .addMiddleware(_auth())
        .addHandler(_router().call);
    _server = await shelf_io.serve(handler, InternetAddress.anyIPv4, port, shared: false)
      ..autoCompress = false
      ..idleTimeout = const Duration(seconds: 60);
    _log('Servidor AetherSync activo en el puerto $port');
  }

  /// Comprueba que quien responde en `host:port` es **este** servidor.
  ///
  /// En Windows, otro programa enlazado a la IP concreta (p. ej.
  /// `192.168.1.6:8765`) tiene prioridad sobre nuestro enlace a `0.0.0.0`:
  /// el `bind` funciona pero el celular acabaría hablando con el otro
  /// programa. Devuelve `false` si responde otro, `null` si no se pudo
  /// comprobar (sin respuesta: se da por bueno).
  Future<bool?> answersOn(String host) async {
    final HttpClient http = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final HttpClientRequest req =
          await http.getUrl(Uri(scheme: 'http', host: host, port: port, path: '${NetworkConstants.apiPrefix}/health'));
      final HttpClientResponse res = await req.close().timeout(const Duration(seconds: 4));
      final String text = await utf8.decodeStream(res).timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) {
        return false;
      }
      final Object? j = jsonDecode(text);
      return j is Map<String, Object?> && j['device_id'] == _service.deviceId;
    } on SocketException catch (e) {
      // Conexión cortada por el otro extremo → respondió otro programa.
      // Cualquier otro fallo de socket no permite concluir nada.
      return _isReset(e) ? false : null;
    } on TimeoutException {
      return null;
    } on Object {
      // Cabeceras inválidas, conexión cortada, JSON ajeno → es otro programa.
      return false;
    } finally {
      http.close(force: true);
    }
  }

  static bool _isReset(SocketException e) {
    final int? code = e.osError?.errorCode;
    // 10053/10054 = WSAECONNABORTED/WSAECONNRESET (Windows), 104 = ECONNRESET.
    return code == 10053 || code == 10054 || code == 104;
  }

  Future<void> stop() async {
    final HttpServer? s = _server;
    _server = null;
    if (s != null) {
      await s.close(force: true);
      _log('Servidor detenido');
    }
  }

  Future<void> dispose() async {
    await stop();
    await _events.close();
  }

  void _log(String m, {bool error = false}) {
    if (!_events.isClosed) {
      _events.add(SyncServerEvent(m, isError: error));
    }
  }

  // ------------------------------------------------------------ Middleware

  Middleware _errorBoundary() => (Handler inner) => (Request req) async {
        try {
          return await inner(req);
        } on SecurityFailure catch (e) {
          _log('Bloqueado: ${e.message}', error: true);
          return _json(<String, Object?>{'error': 'forbidden'}, status: 403);
        } on IntegrityFailure catch (e) {
          _log(e.message, error: true);
          return _json(<String, Object?>{'error': 'integrity', 'message': e.message}, status: 422);
        } on Failure catch (e) {
          _log(e.message, error: true);
          return _json(<String, Object?>{'error': 'failure', 'message': e.message}, status: 400);
        } on FormatException catch (e) {
          return _json(<String, Object?>{'error': 'bad_request', 'message': e.message}, status: 400);
        } on Object catch (e, st) {
          GlobalErrorHandler.instance.record(e, st);
          _log('Error interno: $e', error: true);
          return _json(<String, Object?>{'error': 'internal'}, status: 500);
        }
      };

  Middleware _auth() => (Handler inner) => (Request req) async {
        if (req.url.path == 'api/v1/health') {
          return inner(req);
        }
        final String ip = _remoteIp(req);
        final ({int count, DateTime since})? f = _failures[ip];
        if (f != null && f.count >= _maxFailures && DateTime.now().difference(f.since).inMinutes < 5) {
          return _json(<String, Object?>{'error': 'too_many_attempts'}, status: 429);
        }
        final String provided = QrPairingService.normalizeToken(req.headers[NetworkConstants.tokenHeader] ?? '');
        if (!_constantTimeEquals(provided, _token)) {
          final ({int count, DateTime since}) prev = (f == null || DateTime.now().difference(f.since).inMinutes >= 5)
              ? (count: 0, since: DateTime.now())
              : f;
          _failures[ip] = (count: prev.count + 1, since: prev.since);
          _log('Token inválido desde $ip', error: true);
          return _json(<String, Object?>{'error': 'unauthorized'}, status: 401);
        }
        _failures.remove(ip);
        return inner(req);
      };

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) {
      return false;
    }
    int diff = 0;
    for (int i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  static String _remoteIp(Request req) {
    final Object? info = req.context['shelf.io.connection_info'];
    return info is HttpConnectionInfo ? info.remoteAddress.address : 'desconocida';
  }

  // ---------------------------------------------------------------- Routes

  Router _router() {
    final Router r = Router(notFoundHandler: (Request _) => _json(<String, Object?>{'error': 'not_found'}, status: 404));
    const String api = NetworkConstants.apiPrefix;

    r.get('$api/health', (Request req) {
      return _json(<String, Object?>{
        'device_name': _service.deviceName,
        'device_id': _service.deviceId,
        'platform': _service.platform,
        'version': NetworkConstants.appVersion,
        'protocol': NetworkConstants.protocolVersion,
      });
    });

    r.get('$api/manifest', (Request req) async {
      final SyncManifest m = await _service.buildManifest();
      _log('Manifiesto enviado a ${_remoteIp(req)} (${m.books.length} libros)');
      return _json(m.toJson());
    });

    r.get('$api/books/<hash>/stream', (Request req, String hash) async {
      if (!PathSanitizer.isSha256(hash)) {
        throw const SecurityFailure('Hash inválido');
      }
      final ({String path, String fileName}) f = await _service.fileForHash(hash);
      final File file = File(f.path);
      final int length = await file.length();
      _log('Enviando "${f.fileName}" (${(length / 1048576).toStringAsFixed(1)} MB)');
      return Response.ok(
        file.openRead(),
        headers: <String, String>{
          HttpHeaders.contentTypeHeader: 'application/octet-stream',
          HttpHeaders.contentLengthHeader: '$length',
          NetworkConstants.fileNameHeader: Uri.encodeComponent(f.fileName),
          NetworkConstants.fileHashHeader: hash,
        },
        context: <String, Object>{'shelf.io.buffer_output': false},
      );
    });

    r.post('$api/books/upload', (Request req) async {
      final String hash = (req.headers[NetworkConstants.fileHashHeader] ?? '').toLowerCase();
      if (!PathSanitizer.isSha256(hash)) {
        throw const SecurityFailure('Hash de subida inválido');
      }
      final String rawName = Uri.decodeComponent(req.headers[NetworkConstants.fileNameHeader] ?? 'libro');
      final String fileName = PathSanitizer.sanitizeFileName(rawName, fallback: '$hash.bin');
      final int? declared = req.contentLength;
      if (declared != null && declared > NetworkConstants.maxUploadBytes) {
        return _json(<String, Object?>{'error': 'too_large'}, status: 413);
      }
      if (await _service.hasBook(hash)) {
        await req.read().drain<void>();
        return _json(<String, Object?>{'status': 'duplicate'});
      }
      final String tmp = await _service.incomingTempPath(hash);
      final IOSink sink = File(tmp).openWrite();
      int received = 0;
      try {
        await for (final List<int> chunk in req.read()) {
          received += chunk.length;
          if (received > NetworkConstants.maxUploadBytes) {
            throw const SecurityFailure('Subida excede el límite');
          }
          sink.add(chunk);
        }
      } finally {
        await sink.close();
      }
      if (declared != null && declared != received) {
        await File(tmp).delete();
        throw const IntegrityFailure('Transferencia incompleta');
      }
      await _service.ingestVerifiedFile(tempPath: tmp, expectedHash: hash, fileName: fileName);
      _log('Recibido "$fileName" (verificado SHA-256)');
      return _json(<String, Object?>{'status': 'stored'}, status: 201);
    });

    // Long-poll en tiempo real: responde al instante si hay cambios posteriores
    // a `since`; si no, mantiene la petición abierta hasta que ocurra uno.
    r.get('$api/changes', (Request req) async {
      _touchClient(req);
      final int since = int.tryParse(req.url.queryParameters['since'] ?? '') ?? -1;
      final int wait = (int.tryParse(req.url.queryParameters['wait'] ?? '') ?? 0)
          .clamp(0, NetworkConstants.liveWaitSeconds);
      ({int cursor, SyncManifest manifest}) r = await _service.changesSince(since);
      if (r.manifest.books.isEmpty && r.manifest.annotations.isEmpty && wait > 0) {
        await _service.waitForChange(Duration(seconds: wait));
        // Agrupa ráfagas (p. ej. guardados de posición al desplazarse) en una
        // sola respuesta en lugar de despertar al celular por cada una.
        await Future<void>.delayed(const Duration(milliseconds: 350));
        r = await _service.changesSince(since);
      }
      return _json(<String, Object?>{'cursor': r.cursor, 'manifest': r.manifest.toJson()});
    });

    r.post('$api/sync/push', (Request req) async {
      _touchClient(req);
      final String body = await _readBounded(req, _maxJsonBytes);
      final SyncManifest partial = SyncManifest.fromJson(jsonDecode(body) as Map<String, Object?>);
      final List<String> missing = await _service.applyPush(partial);
      return _json(<String, Object?>{'missing': missing});
    });

    r.post('$api/sync/reconcile', (Request req) async {
      final String body = await _readBounded(req, _maxJsonBytes);
      final SyncManifest remote = SyncManifest.fromJson(jsonDecode(body) as Map<String, Object?>);
      final ReconcileResponse res = await _service.reconcile(remote);
      _log('Reconciliado con "${remote.deviceName}": '
          '${res.needsUpload.length} por recibir, ${res.available.length} disponibles');
      return _json(res.toJson());
    });

    return r;
  }

  /// Dispositivos que mantienen sincronización en vivo y su último contacto.
  Map<String, DateTime> get liveClients => Map<String, DateTime>.unmodifiable(_liveClients);
  final Map<String, DateTime> _liveClients = <String, DateTime>{};

  void _touchClient(Request req) {
    final String raw = req.headers[NetworkConstants.deviceHeader] ?? _remoteIp(req);
    String name;
    try {
      name = Uri.decodeComponent(raw);
    } on ArgumentError {
      name = raw;
    }
    name = name.replaceAll(RegExp(r'[\x00-\x1F]'), '');
    final String key = name.length > 60 ? name.substring(0, 60) : name;
    if (!_liveClients.containsKey(key)) {
      _log('Conectado en vivo: $key');
    }
    _liveClients[key] = DateTime.now();
  }

  static Future<String> _readBounded(Request req, int max) async {
    final BytesBuilder buf = BytesBuilder(copy: false);
    await for (final List<int> chunk in req.read()) {
      buf.add(chunk);
      if (buf.length > max) {
        throw const SecurityFailure('Cuerpo demasiado grande');
      }
    }
    return utf8.decode(buf.takeBytes());
  }

  static Response _json(Object body, {int status = 200}) => Response(
        status,
        body: jsonEncode(body),
        headers: <String, String>{HttpHeaders.contentTypeHeader: 'application/json; charset=utf-8'},
      );
}
