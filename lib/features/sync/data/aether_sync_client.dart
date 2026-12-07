import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../../core/constants/network_constants.dart';
import '../../../core/errors/failures.dart';
import '../../../core/utils/path_sanitizer.dart';
import '../domain/sync_models.dart';
import 'qr_pairing_service.dart';
import 'sync_service.dart';

/// Progreso de una sincronización en curso.
final class SyncProgress {
  const SyncProgress(this.stage, {this.detail = '', this.fraction});

  final String stage;
  final String detail;

  /// 0..1 o null si es indeterminado.
  final double? fraction;
}

final class SyncResult {
  SyncResult({required this.peerName});

  final String peerName;
  int booksUpdated = 0;
  int annotationsMerged = 0;
  int downloaded = 0;
  int uploaded = 0;
  final List<String> errors = <String>[];

  String get summary {
    final List<String> parts = <String>[
      '$booksUpdated progreso${booksUpdated == 1 ? '' : 's'} actualizado${booksUpdated == 1 ? '' : 's'}',
      '$annotationsMerged nota${annotationsMerged == 1 ? '' : 's'}',
      '$downloaded recibido${downloaded == 1 ? '' : 's'}',
      '$uploaded enviado${uploaded == 1 ? '' : 's'}',
    ];
    return parts.join(' · ');
  }
}

/// Cliente AetherSync: sincronización bidireccional contra un nodo servidor.
final class AetherSyncClient {
  AetherSyncClient(this._service);

  final SyncService _service;

  HttpClient _newClient() => HttpClient()
    ..connectionTimeout = const Duration(seconds: 8)
    ..idleTimeout = const Duration(seconds: 30);

  Future<Map<String, Object?>> health(PairingInfo info) async {
    final HttpClient http = _newClient();
    try {
      final HttpClientRequest req = await http.getUrl(_uri(info, '/health'));
      final HttpClientResponse res = await req.close().timeout(NetworkConstants.requestTimeout);
      final Map<String, Object?> j = await _decode(res);
      if (j['device_id'] is! String || j['protocol'] is! String) {
        throw const FormatException('Respuesta ajena a AetherSync');
      }
      return j;
    } on SocketException catch (e) {
      throw SyncFailure(
          'No se pudo conectar con ${info.host}:${info.port}. Comprueba que el celular y el PC estén '
          'en la misma red Wi-Fi y que el Firewall de Windows permita AetherSync.',
          e);
    } on TimeoutException catch (e) {
      throw SyncFailure('El PC no respondió a tiempo. Revisa el Firewall de Windows en el PC.', e);
    } on HttpException catch (e) {
      throw SyncFailure(_foreign(info), e);
    } on FormatException catch (e) {
      throw SyncFailure(_foreign(info), e);
    } finally {
      http.close(force: true);
    }
  }

  Future<SyncResult> synchronize(PairingInfo info, {void Function(SyncProgress p)? onProgress}) async {
    if (!QrPairingService.isValidHost(info.host)) {
      throw const SecurityFailure('Sólo se permiten direcciones de red local');
    }
    void report(String stage, {String detail = '', double? fraction}) =>
        onProgress?.call(SyncProgress(stage, detail: detail, fraction: fraction));

    report('Conectando', detail: '${info.host}:${info.port}');
    final Map<String, Object?> h = await health(info);
    final SyncResult result = SyncResult(peerName: (h['device_name'] as String?) ?? info.host);

    final HttpClient http = _newClient();
    try {
      report('Intercambiando manifiestos');
      final SyncManifest local = await _service.buildManifest();
      final HttpClientRequest req = await http.postUrl(_uri(info, '/sync/reconcile'));
      _auth(req, info);
      req.headers.contentType = ContentType.json;
      final List<int> body = utf8.encode(jsonEncode(local.toJson()));
      req.contentLength = body.length;
      req.add(body);
      final ReconcileResponse rec =
          ReconcileResponse.fromJson(await _decode(await req.close().timeout(const Duration(minutes: 2))));

      report('Fusionando progreso y notas');
      final SyncDelta delta = await _service.applyRemote(rec.merged);
      result
        ..booksUpdated = delta.booksToApply.length
        ..annotationsMerged = delta.annotationsToApply.length;

      final Map<String, SyncBookRecord> byHash = <String, SyncBookRecord>{
        for (final SyncBookRecord b in rec.merged.books) b.fileHash: b,
      };
      final List<String> toDownload = <String>[
        for (final SyncBookRecord b in delta.missingLocally) b.fileHash,
      ];
      for (int i = 0; i < toDownload.length; i++) {
        final SyncBookRecord? rec0 = byHash[toDownload[i]];
        final String label = rec0?.title ?? toDownload[i].substring(0, 8);
        try {
          await _download(http, info, toDownload[i], rec0?.fileName ?? '${toDownload[i]}.bin',
              (double f) => report('Recibiendo ${i + 1}/${toDownload.length}', detail: label, fraction: f));
          result.downloaded++;
        } on Object catch (e) {
          result.errors.add('$label: $e');
        }
      }

      for (int i = 0; i < rec.needsUpload.length; i++) {
        final String hash = rec.needsUpload[i];
        try {
          final ({String path, String fileName}) f = await _service.fileForHash(hash);
          await _upload(http, info, hash, f.path, f.fileName,
              (double fr) => report('Enviando ${i + 1}/${rec.needsUpload.length}', detail: f.fileName, fraction: fr));
          result.uploaded++;
        } on Object catch (e) {
          result.errors.add('${hash.substring(0, 8)}: $e');
        }
      }

      if (result.downloaded > 0) {
        // Aplica notas/progreso de los libros recién llegados.
        await _service.applyRemote(rec.merged);
      }
      report('Completado', detail: result.summary, fraction: 1);
      return result;
    } on SocketException catch (e) {
      throw SyncFailure('Conexión interrumpida', e);
    } finally {
      http.close(force: true);
    }
  }

  Future<void> _download(
    HttpClient http,
    PairingInfo info,
    String hash,
    String fallbackName,
    void Function(double) onFraction,
  ) async {
    final HttpClientRequest req = await http.getUrl(_uri(info, '/books/$hash/stream'));
    _auth(req, info);
    final HttpClientResponse res = await req.close().timeout(NetworkConstants.requestTimeout);
    if (res.statusCode != 200) {
      await res.drain<void>();
      throw SyncFailure('HTTP ${res.statusCode} al descargar');
    }
    final String name = PathSanitizer.sanitizeFileName(
      Uri.decodeComponent(res.headers.value(NetworkConstants.fileNameHeader) ?? fallbackName),
      fallback: fallbackName,
    );
    final String tmp = await _service.incomingTempPath(hash);
    final IOSink sink = File(tmp).openWrite();
    final int total = res.contentLength;
    int got = 0;
    try {
      await for (final List<int> chunk in res.timeout(const Duration(seconds: 45))) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) {
          onFraction(got / total);
        }
      }
    } finally {
      await sink.close();
    }
    if (total > 0 && got != total) {
      await File(tmp).delete();
      throw const IntegrityFailure('Descarga incompleta');
    }
    await _service.ingestVerifiedFile(tempPath: tmp, expectedHash: hash, fileName: name);
  }

  Future<void> _upload(
    HttpClient http,
    PairingInfo info,
    String hash,
    String path,
    String fileName,
    void Function(double) onFraction,
  ) async {
    final File file = File(path);
    final int length = await file.length();
    final HttpClientRequest req = await http.postUrl(_uri(info, '/books/upload'));
    _auth(req, info);
    req.headers
      ..contentType = ContentType.binary
      ..set(NetworkConstants.fileHashHeader, hash)
      ..set(NetworkConstants.fileNameHeader, Uri.encodeComponent(fileName));
    req.contentLength = length;
    int sent = 0;
    await req.addStream(file.openRead().map((List<int> c) {
      sent += c.length;
      onFraction(length == 0 ? 1 : sent / length);
      return c;
    }));
    final HttpClientResponse res = await req.close().timeout(const Duration(minutes: 5));
    await _decode(res);
  }

  static String _foreign(PairingInfo info) => 'En ${info.host}:${info.port} responde otro programa, no AetherLibra. '
      'Actualiza AetherLibra en el PC y vuelve a escanear el QR.';

  Uri _uri(PairingInfo info, String path) =>
      info.baseUri.replace(path: '${NetworkConstants.apiPrefix}$path');

  void _auth(HttpClientRequest req, PairingInfo info) => req.headers
    ..set(NetworkConstants.tokenHeader, QrPairingService.normalizeToken(info.token))
    ..set(NetworkConstants.deviceHeader, Uri.encodeComponent(_service.deviceName));

  // ------------------------------------------------------------- En vivo

  /// Long-poll de cambios del servidor posteriores a la secuencia [since]
  /// (`-1` = todo). [onClient] expone el cliente HTTP para poder cancelarlo.
  Future<({int cursor, SyncManifest manifest})> pullChanges(
    PairingInfo info, {
    required int since,
    int waitSeconds = NetworkConstants.liveWaitSeconds,
    void Function(HttpClient client)? onClient,
  }) async {
    final HttpClient http = _newClient();
    onClient?.call(http);
    try {
      final Uri uri = _uri(info, '/changes').replace(
        queryParameters: <String, String>{'since': '$since', 'wait': '$waitSeconds'},
      );
      final HttpClientRequest req = await http.getUrl(uri);
      _auth(req, info);
      final HttpClientResponse res = await req.close().timeout(Duration(seconds: waitSeconds + 15));
      final Map<String, Object?> j = await _decode(res);
      return (
        cursor: (j['cursor'] as num).toInt(),
        manifest: SyncManifest.fromJson(j['manifest'] as Map<String, Object?>),
      );
    } on SocketException catch (e) {
      throw SyncFailure('PC no disponible', e);
    } on TimeoutException catch (e) {
      throw SyncFailure('El PC no respondió', e);
    } on HttpException catch (e) {
      throw SyncFailure('Conexión interrumpida', e);
    } finally {
      http.close(force: true);
    }
  }

  /// Envía cambios locales parciales. Devuelve los hashes de libros que el
  /// servidor no tiene todavía.
  Future<List<String>> pushChanges(PairingInfo info, SyncManifest partial) async {
    final HttpClient http = _newClient();
    try {
      final HttpClientRequest req = await http.postUrl(_uri(info, '/sync/push'));
      _auth(req, info);
      req.headers.contentType = ContentType.json;
      final List<int> body = utf8.encode(jsonEncode(partial.toJson()));
      req.contentLength = body.length;
      req.add(body);
      final Map<String, Object?> j = await _decode(await req.close().timeout(const Duration(seconds: 30)));
      return <String>[for (final Object? h in (j['missing'] as List<Object?>?) ?? const <Object?>[]) h as String];
    } on SocketException catch (e) {
      throw SyncFailure('PC no disponible', e);
    } on TimeoutException catch (e) {
      throw SyncFailure('El PC no respondió', e);
    } finally {
      http.close(force: true);
    }
  }

  Future<Map<String, Object?>> _decode(HttpClientResponse res) async {
    final String text = await utf8.decodeStream(res);
    if (res.statusCode == 401) {
      throw const SecurityFailure('Código de emparejamiento incorrecto');
    }
    if (res.statusCode == 429) {
      throw const SecurityFailure('Demasiados intentos; espera 5 minutos');
    }
    if (res.statusCode >= 400) {
      throw SyncFailure('El servidor respondió HTTP ${res.statusCode}: $text');
    }
    return jsonDecode(text) as Map<String, Object?>;
  }
}
