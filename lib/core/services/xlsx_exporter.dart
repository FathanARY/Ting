import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../models/currency.dart';
import '../utils/money_formatter.dart';

/// Row model passed to [XlsxExporter] for clean multi-currency spreadsheet output.
class XlsxTransactionRow {
  const XlsxTransactionRow({
    required this.dateLabel,
    required this.timeLabel,
    required this.typeLabel,
    required this.merchant,
    required this.amountMinor,
    required this.currency,
    required this.amountBaseMinor,
    required this.isExpense,
    required this.categoryName,
    required this.sourceApp,
    required this.captureLabel,
    required this.note,
  });

  final String dateLabel;
  final String timeLabel;
  final String typeLabel;
  final String merchant;

  /// Original transaction amount in integer minor units of [currency].
  final int amountMinor;
  final String currency;

  /// Effective amount converted into the export workbook's Base Currency (minor units).
  final int amountBaseMinor;
  final bool isExpense;
  final String categoryName;
  final String sourceApp;
  final String captureLabel;
  final String note;
}

/// Pure-Dart spec-compliant Excel (`.xlsx` / OOXML) workbook writer with zero
/// third-party package dependencies. Produces two clean sheets:
///   1. `Transactions` — styled bold header, frozen top row, `Amount`, `Currency`,
///      and `Amount (<BASE>)` columns.
///   2. `Summary` — period label, base currency, totals, net cashflow, monthly fixed bills.
class XlsxExporter {
  const XlsxExporter._();

  static Uint8List buildTransactionsWorkbook({
    required List<XlsxTransactionRow> rows,
    required String periodLabel,
    required int totalExpenseBaseMinor,
    required int totalIncomeBaseMinor,
    required int monthlySubscriptionsBaseMinor,
    required String exportedAtLabel,
    String baseCurrency = CurrencyRegistry.defaultCode,
  }) {
    final normBase = CurrencyRegistry.normalizeCode(baseCurrency);
    final baseSpec = CurrencyRegistry.of(normBase);

    final txSheetXml = _buildTransactionsSheetXml(rows, baseSpec);
    final summarySheetXml = _buildSummarySheetXml(
      periodLabel: periodLabel,
      baseSpec: baseSpec,
      transactionCount: rows.length,
      totalExpenseBaseMinor: totalExpenseBaseMinor,
      totalIncomeBaseMinor: totalIncomeBaseMinor,
      netCashflowBaseMinor: totalIncomeBaseMinor - totalExpenseBaseMinor,
      monthlySubscriptionsBaseMinor: monthlySubscriptionsBaseMinor,
      exportedAtLabel: exportedAtLabel,
    );

    final zip = _SimpleZipBuilder()
      ..addUtf8('[Content_Types].xml', _contentTypesXml)
      ..addUtf8('_rels/.rels', _rootRelsXml)
      ..addUtf8('xl/workbook.xml', _workbookXml)
      ..addUtf8('xl/_rels/workbook.xml.rels', _workbookRelsXml)
      ..addUtf8('xl/styles.xml', _buildStylesXml(baseSpec))
      ..addUtf8('xl/worksheets/sheet1.xml', txSheetXml)
      ..addUtf8('xl/worksheets/sheet2.xml', summarySheetXml);
    return zip.build();
  }

  static String _buildTransactionsSheetXml(
    List<XlsxTransactionRow> rows,
    CurrencySpec baseSpec,
  ) {
    final b = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write(
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">',
      )
      ..write(
        '<sheetViews><sheetView workbookViewId="0">'
        '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/>'
        '</sheetView></sheetViews>',
      )
      ..write(
        '<cols>'
        '<col min="1" max="1" width="13" customWidth="1"/>'
        '<col min="2" max="2" width="8" customWidth="1"/>'
        '<col min="3" max="3" width="11" customWidth="1"/>'
        '<col min="4" max="4" width="28" customWidth="1"/>'
        '<col min="5" max="5" width="16" customWidth="1"/>'
        '<col min="6" max="6" width="11" customWidth="1"/>'
        '<col min="7" max="7" width="18" customWidth="1"/>'
        '<col min="8" max="8" width="18" customWidth="1"/>'
        '<col min="9" max="9" width="14" customWidth="1"/>'
        '<col min="10" max="10" width="16" customWidth="1"/>'
        '<col min="11" max="11" width="28" customWidth="1"/>'
        '</cols>',
      )
      ..write('<sheetData>');

    final headers = [
      'Date',
      'Time',
      'Type',
      'Merchant',
      'Amount',
      'Currency',
      'Amount (${baseSpec.code})',
      'Category',
      'Source',
      'Capture',
      'Note',
    ];
    b.write('<row r="1">');
    for (var col = 0; col < headers.length; col++) {
      b.write(_inlineStringCell(_colRef(col, 1), headers[col], styleIndex: 1));
    }
    b.write('</row>');

    for (var i = 0; i < rows.length; i++) {
      final rowNum = i + 2;
      final row = rows[i];
      final origSpec = CurrencyRegistry.of(row.currency);
      final signedOrig = row.isExpense ? -row.amountMinor : row.amountMinor;
      final signedBase =
          row.isExpense ? -row.amountBaseMinor : row.amountBaseMinor;

      b
        ..write('<row r="$rowNum">')
        ..write(_inlineStringCell(_colRef(0, rowNum), row.dateLabel))
        ..write(_inlineStringCell(_colRef(1, rowNum), row.timeLabel))
        ..write(_inlineStringCell(_colRef(2, rowNum), row.typeLabel))
        ..write(_inlineStringCell(_colRef(3, rowNum), row.merchant))
        ..write(
          _minorNumericCell(
            _colRef(4, rowNum),
            signedOrig,
            origSpec,
            styleIndex: origSpec.hasDecimals ? 4 : 3,
          ),
        )
        ..write(_inlineStringCell(_colRef(5, rowNum), origSpec.code))
        ..write(
          _minorNumericCell(
            _colRef(6, rowNum),
            signedBase,
            baseSpec,
            styleIndex: 2,
          ),
        )
        ..write(_inlineStringCell(_colRef(7, rowNum), row.categoryName))
        ..write(_inlineStringCell(_colRef(8, rowNum), row.sourceApp))
        ..write(_inlineStringCell(_colRef(9, rowNum), row.captureLabel))
        ..write(_inlineStringCell(_colRef(10, rowNum), row.note))
        ..write('</row>');
    }

    b
      ..write('</sheetData>')
      ..write('<autoFilter ref="A1:K${rows.length + 1}"/>')
      ..write('</worksheet>');
    return b.toString();
  }

  static String _buildSummarySheetXml({
    required String periodLabel,
    required CurrencySpec baseSpec,
    required int transactionCount,
    required int totalExpenseBaseMinor,
    required int totalIncomeBaseMinor,
    required int netCashflowBaseMinor,
    required int monthlySubscriptionsBaseMinor,
    required String exportedAtLabel,
  }) {
    final code = baseSpec.code;
    final b = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write(
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">',
      )
      ..write(
        '<cols>'
        '<col min="1" max="1" width="32" customWidth="1"/>'
        '<col min="2" max="2" width="22" customWidth="1"/>'
        '</cols>',
      )
      ..write('<sheetData>')
      ..write('<row r="1">')
      ..write(_inlineStringCell('A1', 'Ting! Summary', styleIndex: 1))
      ..write(_inlineStringCell('B1', 'Value', styleIndex: 1))
      ..write('</row>')
      ..write('<row r="2">')
      ..write(_inlineStringCell('A2', 'Period'))
      ..write(_inlineStringCell('B2', periodLabel))
      ..write('</row>')
      ..write('<row r="3">')
      ..write(_inlineStringCell('A3', 'Base Currency'))
      ..write(_inlineStringCell('B3', code))
      ..write('</row>')
      ..write('<row r="4">')
      ..write(_inlineStringCell('A4', 'Transactions'))
      ..write(_intCell('B4', transactionCount))
      ..write('</row>')
      ..write('<row r="5">')
      ..write(_inlineStringCell('A5', 'Total Expense ($code)'))
      ..write(
        _minorNumericCell('B5', totalExpenseBaseMinor, baseSpec, styleIndex: 2),
      )
      ..write('</row>')
      ..write('<row r="6">')
      ..write(_inlineStringCell('A6', 'Total Income ($code)'))
      ..write(
        _minorNumericCell('B6', totalIncomeBaseMinor, baseSpec, styleIndex: 2),
      )
      ..write('</row>')
      ..write('<row r="7">')
      ..write(_inlineStringCell('A7', 'Net Cashflow ($code)'))
      ..write(
        _minorNumericCell('B7', netCashflowBaseMinor, baseSpec, styleIndex: 2),
      )
      ..write('</row>')
      ..write('<row r="8">')
      ..write(_inlineStringCell('A8', 'Monthly Fixed Subscriptions ($code)'))
      ..write(
        _minorNumericCell(
          'B8',
          monthlySubscriptionsBaseMinor,
          baseSpec,
          styleIndex: 2,
        ),
      )
      ..write('</row>')
      ..write('<row r="9">')
      ..write(_inlineStringCell('A9', 'Exported At'))
      ..write(_inlineStringCell('B9', exportedAtLabel))
      ..write('</row>')
      ..write('</sheetData></worksheet>');
    return b.toString();
  }

  static String _buildStylesXml(CurrencySpec baseSpec) {
    final sym = xmlEscape(baseSpec.prefixWithSpacing);
    final baseFmtCode = baseSpec.hasDecimals
        ? '&quot;$sym&quot;#,##0.00;&quot;-$sym&quot;#,##0.00;&quot;$sym&quot;0.00'
        : '&quot;$sym&quot;#,##0;&quot;-$sym&quot;#,##0;&quot;$sym&quot;0';

    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<numFmts count="3">'
        '<numFmt numFmtId="164" formatCode="$baseFmtCode"/>'
        '<numFmt numFmtId="165" formatCode="#,##0;-#,##0;0"/>'
        '<numFmt numFmtId="166" formatCode="#,##0.00;-#,##0.00;0.00"/>'
        '</numFmts>'
        '<fonts count="2">'
        '<font><sz val="11"/><name val="Calibri"/></font>'
        '<font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>'
        '</fonts>'
        '<fills count="3">'
        '<fill><patternFill patternType="none"/></fill>'
        '<fill><patternFill patternType="gray125"/></fill>'
        '<fill><patternFill patternType="solid"><fgColor rgb="FF14171A"/><bgColor indexed="64"/></patternFill></fill>'
        '</fills>'
        '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="5">'
        '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
        '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>'
        '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
        '<xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
        '<xf numFmtId="166" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
        '</cellXfs>'
        '</styleSheet>';
  }

  static String _colRef(int zeroBasedCol, int oneBasedRow) {
    final letter = String.fromCharCode(65 + zeroBasedCol);
    return '$letter$oneBasedRow';
  }

  static String _inlineStringCell(
    String ref,
    String value, {
    int styleIndex = 0,
  }) {
    final escaped = xmlEscape(value);
    final sAttr = styleIndex > 0 ? ' s="$styleIndex"' : '';
    return '<c r="$ref"$sAttr t="inlineStr"><is><t>$escaped</t></is></c>';
  }

  static String _intCell(
    String ref,
    int value, {
    int styleIndex = 0,
  }) {
    final sAttr = styleIndex > 0 ? ' s="$styleIndex"' : '';
    return '<c r="$ref"$sAttr><v>$value</v></c>';
  }

  static String _minorNumericCell(
    String ref,
    int minorValue,
    CurrencySpec spec, {
    int styleIndex = 0,
  }) {
    final sAttr = styleIndex > 0 ? ' s="$styleIndex"' : '';
    if (!spec.hasDecimals) {
      return '<c r="$ref"$sAttr><v>$minorValue</v></c>';
    }
    final major = MoneyFormatter.minorToMajorDouble(minorValue, spec.code);
    return '<c r="$ref"$sAttr><v>${major.toStringAsFixed(spec.decimalDigits)}</v></c>';
  }

  /// Escapes XML special characters and removes invalid XML 1.0 control bytes.
  static String xmlEscape(String raw) {
    final sb = StringBuffer();
    for (final rune in raw.runes) {
      if (rune == 0x26) {
        sb.write('&amp;');
      } else if (rune == 0x3C) {
        sb.write('&lt;');
      } else if (rune == 0x3E) {
        sb.write('&gt;');
      } else if (rune == 0x22) {
        sb.write('&quot;');
      } else if (rune == 0x27) {
        sb.write('&apos;');
      } else if (rune == 0x09 ||
          rune == 0x0A ||
          rune == 0x0D ||
          (rune >= 0x20 && rune <= 0xD7FF) ||
          (rune >= 0xE000 && rune <= 0xFFFD) ||
          (rune >= 0x10000 && rune <= 0x10FFFF)) {
        sb.writeCharCode(rune);
      }
    }
    return sb.toString();
  }

  static const _contentTypesXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
      '<Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
      '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      '</Types>';

  static const _rootRelsXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
      '</Relationships>';

  static const _workbookXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<sheets>'
      '<sheet name="Transactions" sheetId="1" r:id="rId1"/>'
      '<sheet name="Summary" sheetId="2" r:id="rId2"/>'
      '</sheets>'
      '</workbook>';

  static const _workbookRelsXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
      '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/>'
      '<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
      '</Relationships>';
}

class _ZipEntry {
  _ZipEntry({
    required this.nameBytes,
    required this.compressedBytes,
    required this.uncompressedSize,
    required this.crc32,
    required this.localHeaderOffset,
  });

  final Uint8List nameBytes;
  final Uint8List compressedBytes;
  final int uncompressedSize;
  final int crc32;
  final int localHeaderOffset;
}

/// Minimal RFC 1951 / PKZIP writer using Dart's built-in `ZLibCodec(raw: true)`.
class _SimpleZipBuilder {
  final BytesBuilder _out = BytesBuilder();
  final List<_ZipEntry> _entries = [];
  static final ZLibCodec _rawDeflate = ZLibCodec(raw: true);
  static final List<int> _crcTable = _buildCrcTable();

  void addUtf8(String path, String content) {
    final nameBytes = Uint8List.fromList(utf8.encode(path));
    final rawBytes = Uint8List.fromList(utf8.encode(content));
    final compressed = Uint8List.fromList(_rawDeflate.encode(rawBytes));
    final crc = _crc32(rawBytes);
    final offset = _out.length;

    // Local file header (30 bytes + name)
    _writeUint32(0x04034B50);
    _writeUint16(20); // version needed: 2.0
    _writeUint16(0x0800); // UTF-8 filename flag
    _writeUint16(8); // compression method: DEFLATE
    _writeUint16(0); // mod time
    _writeUint16(0); // mod date
    _writeUint32(crc);
    _writeUint32(compressed.length);
    _writeUint32(rawBytes.length);
    _writeUint16(nameBytes.length);
    _writeUint16(0); // extra length
    _out.add(nameBytes);
    _out.add(compressed);

    _entries.add(
      _ZipEntry(
        nameBytes: nameBytes,
        compressedBytes: compressed,
        uncompressedSize: rawBytes.length,
        crc32: crc,
        localHeaderOffset: offset,
      ),
    );
  }

  Uint8List build() {
    final cdStart = _out.length;
    for (final e in _entries) {
      _writeUint32(0x02014B50); // central dir header
      _writeUint16(20); // version made by
      _writeUint16(20); // version needed
      _writeUint16(0x0800); // UTF-8 flag
      _writeUint16(8); // DEFLATE
      _writeUint16(0);
      _writeUint16(0);
      _writeUint32(e.crc32);
      _writeUint32(e.compressedBytes.length);
      _writeUint32(e.uncompressedSize);
      _writeUint16(e.nameBytes.length);
      _writeUint16(0); // extra
      _writeUint16(0); // comment
      _writeUint16(0); // disk start
      _writeUint16(0); // internal attrs
      _writeUint32(0); // external attrs
      _writeUint32(e.localHeaderOffset);
      _out.add(e.nameBytes);
    }
    final cdSize = _out.length - cdStart;

    // End of central directory record (22 bytes)
    _writeUint32(0x06054B50);
    _writeUint16(0);
    _writeUint16(0);
    _writeUint16(_entries.length);
    _writeUint16(_entries.length);
    _writeUint32(cdSize);
    _writeUint32(cdStart);
    _writeUint16(0);
    return _out.toBytes();
  }

  void _writeUint16(int value) {
    _out.add([value & 0xFF, (value >> 8) & 0xFF]);
  }

  void _writeUint32(int value) {
    _out.add([
      value & 0xFF,
      (value >> 8) & 0xFF,
      (value >> 16) & 0xFF,
      (value >> 24) & 0xFF,
    ]);
  }

  static List<int> _buildCrcTable() {
    return List<int>.generate(256, (n) {
      var c = n;
      for (var k = 0; k < 8; k++) {
        c = (c & 1) != 0 ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
      }
      return c;
    });
  }

  static int _crc32(Uint8List bytes) {
    var crc = 0xFFFFFFFF;
    for (final b in bytes) {
      crc = _crcTable[(crc ^ b) & 0xFF] ^ (crc >>> 8);
    }
    return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }
}
