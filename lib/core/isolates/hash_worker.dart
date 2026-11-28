import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Cálculo SHA-256 fuera del hilo de UI. El archivo se lee por fragmentos, de
/// modo que un PDF de 1 GB nunca se carga entero en memoria.
abstract final class HashWorker {
  static Future<String> sha256OfFile(String path) {
    return Isolate.run<String>(() async {
      final Digest digest = await sha256.bind(File(path).openRead()).first;
      return digest.toString();
    }, debugName: 'sha256-file');
  }

  static Future<String> sha256OfBytes(Uint8List bytes) {
    return Isolate.run<String>(() => sha256.convert(bytes).toString(),
        debugName: 'sha256-bytes');
  }
}
