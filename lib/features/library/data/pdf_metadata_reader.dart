import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:pdfium_dart/pdfium_dart.dart' as pdfium;
import 'package:pdfrx/pdfrx.dart';

import '../../../core/errors/error_handler.dart';

/// Título y autor del diccionario de información del PDF.
final class PdfInfo {
  const PdfInfo({this.title, this.author});

  final String? title;
  final String? author;
}

/// Lee los metadatos del PDF con PDFium (que descifra PDF protegidos sin
/// contraseña de apertura).
///
/// PDFium no es seguro entre hilos: la lectura se ejecuta dentro del mismo
/// isolate de trabajo que usa pdfrx (`PdfrxEntryFunctions.compute`), por lo
/// que nunca se solapa con el renderizado.
abstract final class PdfMetadataReader {
  static Future<PdfInfo> read(String path) async {
    try {
      final List<String?> r = await PdfrxEntryFunctions.instance.compute<String, List<String?>>(_readInWorker, path);
      return PdfInfo(title: r[0], author: r[1]);
    } on Object catch (e, st) {
      GlobalErrorHandler.instance.record(e, st);
      return const PdfInfo();
    }
  }

  static List<String?> _readInWorker(String path) {
    final pdfium.PDFium lib = pdfium.getPdfium(modulePath: Pdfrx.pdfiumModulePath);
    final Pointer<Utf8> nativePath = path.toNativeUtf8();
    final pdfium.FPDF_DOCUMENT doc = lib.FPDF_LoadDocument(nativePath.cast(), nullptr);
    calloc.free(nativePath);
    if (doc == nullptr) {
      return <String?>[null, null];
    }
    try {
      return <String?>[_meta(lib, doc, 'Title'), _meta(lib, doc, 'Author')];
    } finally {
      lib.FPDF_CloseDocument(doc);
    }
  }

  /// `FPDF_GetMetaText` devuelve UTF-16LE con terminador nulo.
  static String? _meta(pdfium.PDFium lib, pdfium.FPDF_DOCUMENT doc, String tag) {
    final Pointer<Utf8> nativeTag = tag.toNativeUtf8();
    try {
      final int len = lib.FPDF_GetMetaText(doc, nativeTag.cast(), nullptr, 0);
      if (len <= 2) {
        return null;
      }
      final Pointer<Uint8> buf = calloc<Uint8>(len);
      try {
        lib.FPDF_GetMetaText(doc, nativeTag.cast(), buf.cast(), len);
        final Uint16List units = buf.cast<Uint16>().asTypedList(len ~/ 2 - 1);
        final String value = String.fromCharCodes(units).trim();
        return value.isEmpty ? null : value;
      } finally {
        calloc.free(buf);
      }
    } finally {
      calloc.free(nativeTag);
    }
  }
}
