import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Escritor mínimo de Office Open XML (SpreadsheetML) — genera `.xlsx`
/// válidos para Excel, LibreOffice y Google Sheets sin dependencias externas
/// más allá del codificador ZIP. Puro Dart: apto para ejecutarse en isolates.
/// Estilos base; su `index` coincide con la posición en `cellXfs`.
enum XlsxStyle { normal, header, title, label, date, dateTime, decimal }

final class XlsxCell {
  const XlsxCell.text(String this.text, {this.style = 0})
      : number = null,
        date = null;

  const XlsxCell.number(num this.number, {this.style = 0})
      : text = null,
        date = null;

  XlsxCell.date(DateTime this.date, {bool withTime = true})
      : text = null,
        number = null,
        style = withTime ? XlsxStyle.dateTime.index : XlsxStyle.date.index;

  const XlsxCell.empty()
      : text = null,
        number = null,
        date = null,
        style = 0;

  final String? text;
  final num? number;
  final DateTime? date;

  /// Índice en `cellXfs`.
  final int style;

  XlsxCell withStyle(int s) {
    if (text != null) {
      return XlsxCell.text(text!, style: s);
    }
    if (number != null) {
      return XlsxCell.number(number!, style: s);
    }
    return this;
  }
}

final class XlsxSheet {
  XlsxSheet(this.name);

  final String name;
  final List<List<XlsxCell>> rows = <List<XlsxCell>>[];
  final Map<int, double> widths = <int, double>{};

  /// Fila (base 0) de cabecera de tabla: se congela y lleva autofiltro.
  int? tableHeaderRow;

  void append(List<XlsxCell> row) => rows.add(row);

  void header(List<String> labels) {
    tableHeaderRow ??= rows.length;
    rows.add(<XlsxCell>[for (final String l in labels) XlsxCell.text(l, style: XlsxStyle.header.index)]);
  }
}

final class XlsxWorkbook {
  XlsxWorkbook({this.title = '', this.author = 'AetherLibra'});

  final String title;
  final String author;
  final List<XlsxSheet> _sheets = <XlsxSheet>[];
  final List<String> _extraFills = <String>[];

  static const int _baseStyles = 7;

  XlsxSheet addSheet(String name) {
    final XlsxSheet s = XlsxSheet(_sheetName(name));
    _sheets.add(s);
    return s;
  }

  /// Estilo de relleno sólido con color `RRGGBB`; devuelve su índice de estilo.
  int fillStyle(String rgbHex) {
    final String hex = rgbHex.replaceFirst('#', '').toUpperCase();
    int i = _extraFills.indexOf(hex);
    if (i < 0) {
      _extraFills.add(hex);
      i = _extraFills.length - 1;
    }
    return _baseStyles + i;
  }

  Uint8List encode() {
    final Archive zip = Archive();
    void add(String path, String xml) => zip.addFile(ArchiveFile.bytes(path, utf8.encode(xml)));

    add('[Content_Types].xml', _contentTypes());
    add('_rels/.rels', _rootRels);
    add('docProps/core.xml', _core());
    add('docProps/app.xml', _app());
    add('xl/workbook.xml', _workbook());
    add('xl/_rels/workbook.xml.rels', _workbookRels());
    add('xl/styles.xml', _styles());
    for (int i = 0; i < _sheets.length; i++) {
      add('xl/worksheets/sheet${i + 1}.xml', _sheetXml(_sheets[i]));
    }
    return ZipEncoder().encodeBytes(zip);
  }

  // ------------------------------------------------------------------ Partes

  String _contentTypes() {
    final StringBuffer b = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">')
      ..write('<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>')
      ..write('<Default Extension="xml" ContentType="application/xml"/>')
      ..write('<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>')
      ..write('<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>')
      ..write('<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>')
      ..write('<Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/>');
    for (int i = 0; i < _sheets.length; i++) {
      b.write('<Override PartName="/xl/worksheets/sheet${i + 1}.xml" '
          'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>');
    }
    b.write('</Types>');
    return b.toString();
  }

  static const String _rootRels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
      '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>'
      '<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/extended-properties" Target="docProps/app.xml"/>'
      '</Relationships>';

  String _core() {
    final String now = '${DateTime.now().toUtc().toIso8601String().split('.').first}Z';
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
        'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" '
        'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">'
        '<dc:title>${_esc(title)}</dc:title><dc:creator>${_esc(author)}</dc:creator>'
        '<dcterms:created xsi:type="dcterms:W3CDTF">$now</dcterms:created>'
        '</cp:coreProperties>';
  }

  String _app() => '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties">'
      '<Application>AetherLibra</Application></Properties>';

  String _workbook() {
    final StringBuffer b = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">')
      ..write('<bookViews><workbookView activeTab="0"/></bookViews><sheets>');
    for (int i = 0; i < _sheets.length; i++) {
      b.write('<sheet name="${_esc(_sheets[i].name)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>');
    }
    b.write('</sheets>');
    // Autofiltros como nombres definidos (requisito de Excel).
    final List<String> names = <String>[];
    for (int i = 0; i < _sheets.length; i++) {
      final String? ref = _filterRef(_sheets[i]);
      if (ref != null) {
        names.add('<definedName name="_xlnm._FilterDatabase" localSheetId="$i" hidden="1">'
            "'${_esc(_sheets[i].name).replaceAll("'", "''")}'!${_absRef(ref)}</definedName>");
      }
    }
    if (names.isNotEmpty) {
      b.write('<definedNames>${names.join()}</definedNames>');
    }
    b.write('</workbook>');
    return b.toString();
  }

  String _workbookRels() {
    final StringBuffer b = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">');
    for (int i = 0; i < _sheets.length; i++) {
      b.write('<Relationship Id="rId${i + 1}" '
          'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" '
          'Target="worksheets/sheet${i + 1}.xml"/>');
    }
    b.write('<Relationship Id="rId${_sheets.length + 1}" '
        'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>');
    b.write('</Relationships>');
    return b.toString();
  }

  String _styles() {
    final StringBuffer b = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
      ..write('<numFmts count="3">'
          '<numFmt numFmtId="164" formatCode="dd/mm/yyyy"/>'
          '<numFmt numFmtId="165" formatCode="dd/mm/yyyy hh:mm"/>'
          '<numFmt numFmtId="166" formatCode="0.0"/>'
          '</numFmts>')
      ..write('<fonts count="4">'
          '<font><sz val="11"/><name val="Calibri"/><family val="2"/></font>'
          '<font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/><family val="2"/></font>'
          '<font><b/><sz val="16"/><color rgb="FF005B63"/><name val="Calibri"/><family val="2"/></font>'
          '<font><b/><sz val="11"/><color rgb="FF37474F"/><name val="Calibri"/><family val="2"/></font>'
          '</fonts>')
      ..write('<fills count="${3 + _extraFills.length}">'
          '<fill><patternFill patternType="none"/></fill>'
          '<fill><patternFill patternType="gray125"/></fill>'
          '<fill><patternFill patternType="solid"><fgColor rgb="FF005B63"/><bgColor indexed="64"/></patternFill></fill>');
    for (final String hex in _extraFills) {
      b.write('<fill><patternFill patternType="solid"><fgColor rgb="FF$hex"/><bgColor indexed="64"/></patternFill></fill>');
    }
    b
      ..write('</fills>')
      ..write('<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>')
      ..write('<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>')
      ..write('<cellXfs count="${_baseStyles + _extraFills.length}">'
          '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
          '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>'
          '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
          '<xf numFmtId="0" fontId="3" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
          '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
          '<xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
          '<xf numFmtId="166" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>');
    for (int i = 0; i < _extraFills.length; i++) {
      b.write('<xf numFmtId="0" fontId="0" fillId="${3 + i}" borderId="0" xfId="0" applyFill="1"/>');
    }
    b
      ..write('</cellXfs>')
      ..write('<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>')
      ..write('</styleSheet>');
    return b.toString();
  }

  String _sheetXml(XlsxSheet s) {
    final StringBuffer b = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">');
    final int? hr = s.tableHeaderRow;
    if (hr != null) {
      b.write('<sheetViews><sheetView workbookViewId="0">'
          '<pane ySplit="${hr + 1}" topLeftCell="A${hr + 2}" activePane="bottomLeft" state="frozen"/>'
          '</sheetView></sheetViews>');
    } else {
      b.write('<sheetViews><sheetView workbookViewId="0"/></sheetViews>');
    }
    b.write('<sheetFormatPr defaultRowHeight="15"/>');
    if (s.widths.isNotEmpty) {
      b.write('<cols>');
      final List<int> keys = s.widths.keys.toList()..sort();
      for (final int c in keys) {
        b.write('<col min="${c + 1}" max="${c + 1}" width="${s.widths[c]!.toStringAsFixed(1)}" customWidth="1"/>');
      }
      b.write('</cols>');
    }
    b.write('<sheetData>');
    for (int r = 0; r < s.rows.length; r++) {
      final List<XlsxCell> row = s.rows[r];
      b.write('<row r="${r + 1}">');
      for (int c = 0; c < row.length; c++) {
        final XlsxCell cell = row[c];
        final String ref = '${columnName(c)}${r + 1}';
        final String st = cell.style == 0 ? '' : ' s="${cell.style}"';
        if (cell.text != null) {
          b.write('<c r="$ref" t="inlineStr"$st><is><t xml:space="preserve">${_esc(cell.text!)}</t></is></c>');
        } else if (cell.number != null) {
          final num n = cell.number!;
          b.write('<c r="$ref"$st><v>${n.isFinite ? n : 0}</v></c>');
        } else if (cell.date != null) {
          b.write('<c r="$ref"$st><v>${excelSerial(cell.date!)}</v></c>');
        } else if (cell.style != 0) {
          b.write('<c r="$ref"$st/>');
        }
      }
      b.write('</row>');
    }
    b.write('</sheetData>');
    final String? filter = _filterRef(s);
    if (filter != null) {
      b.write('<autoFilter ref="$filter"/>');
    }
    b
      ..write('<pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/>')
      ..write('</worksheet>');
    return b.toString();
  }

  // --------------------------------------------------------------- Helpers

  String? _filterRef(XlsxSheet s) {
    final int? hr = s.tableHeaderRow;
    if (hr == null || hr >= s.rows.length) {
      return null;
    }
    final int cols = s.rows[hr].length;
    if (cols == 0) {
      return null;
    }
    return 'A${hr + 1}:${columnName(cols - 1)}${s.rows.length}';
  }

  static String _absRef(String ref) => ref.split(':').map((String p) {
        final Match m = RegExp(r'^([A-Z]+)(\d+)$').firstMatch(p)!;
        return '\$${m[1]}\$${m[2]}';
      }).join(':');

  /// 0 → A, 25 → Z, 26 → AA.
  static String columnName(int index) {
    int n = index + 1;
    final StringBuffer out = StringBuffer();
    final List<String> chars = <String>[];
    while (n > 0) {
      final int rem = (n - 1) % 26;
      chars.insert(0, String.fromCharCode(65 + rem));
      n = (n - 1) ~/ 26;
    }
    out.writeAll(chars);
    return out.toString();
  }

  /// Número de serie de Excel (días desde 1899-12-30), hora local.
  static double excelSerial(DateTime d) {
    final DateTime local = d.toLocal();
    final DateTime asUtc = DateTime.utc(local.year, local.month, local.day, local.hour, local.minute, local.second);
    final Duration diff = asUtc.difference(DateTime.utc(1899, 12, 30));
    return diff.inSeconds / 86400.0;
  }

  static final RegExp _invalidXml = RegExp('[\u0000-\u0008\u000B\u000C\u000E-\u001F￾￿]');

  static String _esc(String s) => s
      .replaceAll(_invalidXml, '')
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  /// Nombres de hoja: ≤ 31 caracteres, sin `[]:*?/\`.
  static String _sheetName(String raw) {
    final String clean = raw.replaceAll(RegExp(r'[\[\]:*?/\\]'), ' ').trim();
    final String n = clean.isEmpty ? 'Hoja' : clean;
    return n.length > 31 ? n.substring(0, 31) : n;
  }
}
