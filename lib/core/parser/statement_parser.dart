import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../models/currency.dart';
import '../models/domain_enums.dart';
import 'transaction_parser.dart';

/// Column mapping for tabular CSV / XLSX bank statements.
class StatementColumnMapping {
  const StatementColumnMapping({
    required this.headerRowIndex,
    required this.dateCol,
    required this.merchantCol,
    this.amountCol,
    this.debitCol,
    this.creditCol,
    this.typeCol,
    this.currencyCol,
    this.sourceCol,
    this.noteCol,
    this.detectedBank = 'Unknown',
    this.detectedCurrency = CurrencyRegistry.defaultCode,
  });

  final int headerRowIndex;
  final int? dateCol;
  final int? merchantCol;
  final int? amountCol;
  final int? debitCol;
  final int? creditCol;
  final int? typeCol;
  final int? currencyCol;
  final int? sourceCol;
  final int? noteCol;
  final String detectedBank;
  final String detectedCurrency;

  bool get hasAmountSource =>
      amountCol != null || debitCol != null || creditCol != null;

  StatementColumnMapping copyWith({
    int? headerRowIndex,
    int? dateCol,
    bool clearDateCol = false,
    int? merchantCol,
    bool clearMerchantCol = false,
    int? amountCol,
    bool clearAmountCol = false,
    int? debitCol,
    bool clearDebitCol = false,
    int? creditCol,
    bool clearCreditCol = false,
    int? typeCol,
    bool clearTypeCol = false,
    int? currencyCol,
    bool clearCurrencyCol = false,
    int? sourceCol,
    bool clearSourceCol = false,
    int? noteCol,
    bool clearNoteCol = false,
    String? detectedBank,
    String? detectedCurrency,
  }) {
    return StatementColumnMapping(
      headerRowIndex: headerRowIndex ?? this.headerRowIndex,
      dateCol: clearDateCol ? null : (dateCol ?? this.dateCol),
      merchantCol: clearMerchantCol ? null : (merchantCol ?? this.merchantCol),
      amountCol: clearAmountCol ? null : (amountCol ?? this.amountCol),
      debitCol: clearDebitCol ? null : (debitCol ?? this.debitCol),
      creditCol: clearCreditCol ? null : (creditCol ?? this.creditCol),
      typeCol: clearTypeCol ? null : (typeCol ?? this.typeCol),
      currencyCol: clearCurrencyCol ? null : (currencyCol ?? this.currencyCol),
      sourceCol: clearSourceCol ? null : (sourceCol ?? this.sourceCol),
      noteCol: clearNoteCol ? null : (noteCol ?? this.noteCol),
      detectedBank: detectedBank ?? this.detectedBank,
      detectedCurrency: detectedCurrency ?? this.detectedCurrency,
    );
  }
}

/// Pure-Dart parsed row candidate emitted by [StatementParser] prior to DB
/// deduplication and user preview confirmation.
class StatementDraftRow {
  const StatementDraftRow({
    required this.timestamp,
    required this.amount,
    required this.type,
    required this.merchant,
    required this.sourceApp,
    required this.rawLine,
    this.currency = CurrencyRegistry.defaultCode,
    this.note,
  });

  final DateTime timestamp;

  /// Integer minor units for [currency] (`int`, strictly > 0; never floating-point).
  final int amount;
  final String currency;
  final TransactionType type;
  final String merchant;
  final String sourceApp;
  final String rawLine;
  final String? note;
}

class StatementParseResult {
  const StatementParseResult({
    required this.rows,
    required this.detectedBank,
    this.detectedCurrency = CurrencyRegistry.defaultCode,
    this.headers = const [],
    this.table = const [],
    this.mapping,
    this.skippedRows = 0,
  });

  final List<StatementDraftRow> rows;
  final String detectedBank;
  final String detectedCurrency;
  final List<String> headers;
  final List<List<String>> table;
  final StatementColumnMapping? mapping;
  final int skippedRows;
}

/// Pure-Dart bank e-Statement parser supporting:
///  - CSV (RFC 4180, auto `,` / `;` / `\t` delimiter)
///  - XLSX (pure-Dart OOXML ZIP/XML reader, zero external Dart packages)
///  - PDF extracted text pages (BCA, Mandiri, Jago, SeaBank, BRI, BNI, Jenius, generic)
///
/// Architectural invariant (`AGENTS.md`):
/// - Zero Flutter UI, Drift, or platform imports.
/// - Zero floating-point math for stored/parsed IDR amounts (strictly `int`).
class StatementParser {
  const StatementParser();

  static const _summaryRowKeywords = [
    'saldo awal',
    'saldo akhir',
    'opening balance',
    'closing balance',
    'total debit',
    'total debet',
    'total kredit',
    'total credit',
    'mutasi debet',
    'mutasi debit',
    'mutasi kredit',
    'total expense',
    'total income',
    'net cashflow',
    'jumlah transaksi',
    'halaman ',
    'page ',
  ];

  static const _monthNames = <String, int>{
    'jan': 1,
    'januari': 1,
    'january': 1,
    'feb': 2,
    'februari': 2,
    'february': 2,
    'mar': 3,
    'maret': 3,
    'march': 3,
    'apr': 4,
    'april': 4,
    'mei': 5,
    'may': 5,
    'jun': 6,
    'juni': 6,
    'june': 6,
    'jul': 7,
    'juli': 7,
    'july': 7,
    'agu': 8,
    'agt': 8,
    'agustus': 8,
    'aug': 8,
    'august': 8,
    'sep': 9,
    'sept': 9,
    'september': 9,
    'okt': 10,
    'oktober': 10,
    'oct': 10,
    'october': 10,
    'nov': 11,
    'november': 11,
    'des': 12,
    'desember': 12,
    'dec': 12,
    'december': 12,
  };

  // ---------------------------------------------------------------------------
  // CSV Parsing
  // ---------------------------------------------------------------------------

  static List<List<String>> parseCsvTable(String raw) {
    var content = raw;
    if (content.startsWith('\uFEFF')) {
      content = content.substring(1);
    }
    content = content.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    if (content.trim().isEmpty) return const [];

    final delimiter = _detectCsvDelimiter(content);
    final rows = <List<String>>[];
    var currentRow = <String>[];
    final field = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < content.length; i++) {
      final ch = content[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < content.length && content[i + 1] == '"') {
            field.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          field.write(ch);
        }
      } else {
        if (ch == '"') {
          inQuotes = true;
        } else if (ch == delimiter) {
          currentRow.add(field.toString().trim());
          field.clear();
        } else if (ch == '\n') {
          currentRow.add(field.toString().trim());
          field.clear();
          if (currentRow.any((cell) => cell.isNotEmpty)) {
            rows.add(currentRow);
          }
          currentRow = <String>[];
        } else {
          field.write(ch);
        }
      }
    }

    if (field.isNotEmpty || currentRow.isNotEmpty) {
      currentRow.add(field.toString().trim());
      if (currentRow.any((cell) => cell.isNotEmpty)) {
        rows.add(currentRow);
      }
    }
    return rows;
  }

  static String _detectCsvDelimiter(String content) {
    final lines = content
        .split('\n')
        .where((l) => l.trim().isNotEmpty)
        .take(15)
        .toList();
    var commaScore = 0;
    var semiScore = 0;
    var tabScore = 0;
    for (final line in lines) {
      var inQuotes = false;
      for (var i = 0; i < line.length; i++) {
        final ch = line[i];
        if (ch == '"') {
          inQuotes = !inQuotes;
        } else if (!inQuotes) {
          if (ch == ',') commaScore++;
          if (ch == ';') semiScore++;
          if (ch == '\t') tabScore++;
        }
      }
    }
    if (semiScore > commaScore && semiScore >= tabScore) return ';';
    if (tabScore > commaScore && tabScore > semiScore) return '\t';
    return ',';
  }

  // ---------------------------------------------------------------------------
  // Pure-Dart OOXML (.xlsx) Reader
  // ---------------------------------------------------------------------------

  static List<List<String>> parseXlsxTable(Uint8List bytes) {
    final entries = _readZipEntries(bytes);
    if (entries.isEmpty) return const [];

    final sharedStrings = _parseSharedStrings(entries['xl/sharedStrings.xml']);
    final dateStyleIndices = _parseDateStyleIndices(entries['xl/styles.xml']);
    final sheetPath = _resolvePrimaryWorksheetPath(entries);
    if (sheetPath == null || !entries.containsKey(sheetPath)) return const [];

    final xml = utf8.decode(entries[sheetPath]!, allowMalformed: true);
    return _parseWorksheetXml(
      xml,
      sharedStrings: sharedStrings,
      dateStyleIndices: dateStyleIndices,
    );
  }

  static Map<String, Uint8List> _readZipEntries(Uint8List bytes) {
    if (bytes.length < 22) return const {};
    final data = ByteData.sublistView(bytes);

    // Find End of Central Directory (0x06054b50) scanning backward.
    var eocdOffset = -1;
    final minOffset = (bytes.length - 65557).clamp(0, bytes.length - 22);
    for (var i = bytes.length - 22; i >= minOffset; i--) {
      if (data.getUint32(i, Endian.little) == 0x06054b50) {
        eocdOffset = i;
        break;
      }
    }
    if (eocdOffset < 0) return const {};

    final entryCount = data.getUint16(eocdOffset + 10, Endian.little);
    final cdOffset = data.getUint32(eocdOffset + 16, Endian.little);
    if (cdOffset >= bytes.length) return const {};

    final result = <String, Uint8List>{};
    var pos = cdOffset;
    for (var idx = 0; idx < entryCount; idx++) {
      if (pos + 46 > bytes.length) break;
      if (data.getUint32(pos, Endian.little) != 0x02014b50) break;

      final method = data.getUint16(pos + 10, Endian.little);
      final compressedSize = data.getUint32(pos + 20, Endian.little);
      final nameLen = data.getUint16(pos + 28, Endian.little);
      final extraLen = data.getUint16(pos + 30, Endian.little);
      final commentLen = data.getUint16(pos + 32, Endian.little);
      final localHeaderOffset = data.getUint32(pos + 42, Endian.little);

      if (pos + 46 + nameLen > bytes.length) break;
      final name = utf8
          .decode(bytes.sublist(pos + 46, pos + 46 + nameLen), allowMalformed: true)
          .replaceAll('\\', '/');
      pos += 46 + nameLen + extraLen + commentLen;

      if (name.endsWith('/')) continue;
      if (localHeaderOffset + 30 > bytes.length) continue;
      if (data.getUint32(localHeaderOffset, Endian.little) != 0x04034b50) {
        continue;
      }
      final localNameLen = data.getUint16(localHeaderOffset + 26, Endian.little);
      final localExtraLen = data.getUint16(localHeaderOffset + 28, Endian.little);
      final payloadStart = localHeaderOffset + 30 + localNameLen + localExtraLen;
      final payloadEnd = payloadStart + compressedSize;
      if (payloadEnd > bytes.length) continue;

      final slice = bytes.sublist(payloadStart, payloadEnd);
      if (method == 0) {
        result[name] = slice;
      } else if (method == 8) {
        try {
          final inflated = ZLibCodec(raw: true).decode(slice);
          result[name] = Uint8List.fromList(inflated);
        } catch (_) {
          // Skip unreadable entry cleanly.
        }
      }
    }
    return result;
  }

  static List<String> _parseSharedStrings(Uint8List? bytes) {
    if (bytes == null) return const [];
    final xml = utf8.decode(bytes, allowMalformed: true);
    final siRegex = RegExp(r'<si\b[^>]*>([\s\S]*?)</si>');
    final tRegex = RegExp(r'<t\b[^>]*>([\s\S]*?)</t>');
    final out = <String>[];
    for (final si in siRegex.allMatches(xml)) {
      final body = si.group(1) ?? '';
      final buf = StringBuffer();
      for (final t in tRegex.allMatches(body)) {
        buf.write(_decodeXmlEntities(t.group(1) ?? ''));
      }
      out.add(buf.toString().trim());
    }
    return out;
  }

  static Set<int> _parseDateStyleIndices(Uint8List? bytes) {
    if (bytes == null) return const {};
    final xml = utf8.decode(bytes, allowMalformed: true);

    final customDateFmtIds = <int>{};
    final numFmtRegex = RegExp(
      r'<numFmt\b[^>]*numFmtId="(\d+)"[^>]*formatCode="([^"]*)"',
    );
    for (final m in numFmtRegex.allMatches(xml)) {
      final id = int.tryParse(m.group(1) ?? '');
      final code = (m.group(2) ?? '').toLowerCase();
      if (id != null &&
          (code.contains('yy') || code.contains('dd')) &&
          !code.contains('rp') &&
          !code.contains('#,##0')) {
        customDateFmtIds.add(id);
      }
    }

    final cellXfsMatch =
        RegExp(r'<cellXfs\b[^>]*>([\s\S]*?)</cellXfs>').firstMatch(xml);
    if (cellXfsMatch == null) return const {};
    final xfRegex = RegExp(r'<xf\b([^>]*)/?>');
    final numFmtIdAttr = RegExp(r'numFmtId="(\d+)"');
    final dateStyles = <int>{};
    var idx = 0;
    for (final m in xfRegex.allMatches(cellXfsMatch.group(1) ?? '')) {
      final attrs = m.group(1) ?? '';
      final fmtId = int.tryParse(numFmtIdAttr.firstMatch(attrs)?.group(1) ?? '');
      if (fmtId != null &&
          ((fmtId >= 14 && fmtId <= 22) ||
              (fmtId >= 45 && fmtId <= 47) ||
              customDateFmtIds.contains(fmtId))) {
        dateStyles.add(idx);
      }
      idx++;
    }
    return dateStyles;
  }

  static String? _resolvePrimaryWorksheetPath(Map<String, Uint8List> entries) {
    final wbBytes = entries['xl/workbook.xml'];
    final relsBytes = entries['xl/_rels/workbook.xml.rels'];
    if (wbBytes != null && relsBytes != null) {
      final wbXml = utf8.decode(wbBytes, allowMalformed: true);
      final relsXml = utf8.decode(relsBytes, allowMalformed: true);

      final relMap = <String, String>{};
      final relRegex = RegExp(r'<Relationship\b([^>]*)/?>');
      final idAttr = RegExp(r'Id="([^"]+)"');
      final targetAttr = RegExp(r'Target="([^"]+)"');
      for (final m in relRegex.allMatches(relsXml)) {
        final attrs = m.group(1) ?? '';
        final id = idAttr.firstMatch(attrs)?.group(1);
        final target = targetAttr.firstMatch(attrs)?.group(1);
        if (id != null && target != null) {
          final normalized = target.startsWith('/')
              ? target.substring(1)
              : (target.startsWith('xl/') ? target : 'xl/$target');
          relMap[id] = normalized;
        }
      }

      final sheetRegex = RegExp(r'<sheet\b([^>]*)/?>');
      final nameAttr = RegExp(r'name="([^"]+)"');
      final ridAttr = RegExp(r'r:id="([^"]+)"');
      String? firstCandidate;
      for (final m in sheetRegex.allMatches(wbXml)) {
        final attrs = m.group(1) ?? '';
        final name = (nameAttr.firstMatch(attrs)?.group(1) ?? '').toLowerCase();
        final rid = ridAttr.firstMatch(attrs)?.group(1);
        final path = rid != null ? relMap[rid] : null;
        if (path == null || !entries.containsKey(path)) continue;
        firstCandidate ??= path;
        if (name.contains('transaction') ||
            name.contains('mutasi') ||
            name.contains('statement') ||
            name.contains('transaksi')) {
          return path;
        }
      }
      if (firstCandidate != null) return firstCandidate;
    }

    if (entries.containsKey('xl/worksheets/sheet1.xml')) {
      return 'xl/worksheets/sheet1.xml';
    }
    final fallback = entries.keys
        .where((k) => k.startsWith('xl/worksheets/sheet') && k.endsWith('.xml'))
        .toList()
      ..sort();
    return fallback.isEmpty ? null : fallback.first;
  }

  static List<List<String>> _parseWorksheetXml(
    String xml, {
    required List<String> sharedStrings,
    required Set<int> dateStyleIndices,
  }) {
    final rowRegex = RegExp(r'<row\b[^>]*>([\s\S]*?)</row>');
    final cellRegex = RegExp(r'<c\b([^>]*?)(?:/>|>([\s\S]*?)</c>)');
    final refAttr = RegExp(r'\br="([A-Z]+)\d+"');
    final typeAttr = RegExp(r'\bt="([^"]+)"');
    final styleAttr = RegExp(r'\bs="(\d+)"');
    final vRegex = RegExp(r'<v[^>]*>([\s\S]*?)</v>');
    final tRegex = RegExp(r'<t[^>]*>([\s\S]*?)</t>');

    final table = <List<String>>[];
    for (final rowMatch in rowRegex.allMatches(xml)) {
      final rowBody = rowMatch.group(1) ?? '';
      final cells = <int, String>{};
      var maxCol = -1;
      var sequentialCol = 0;

      for (final cellMatch in cellRegex.allMatches(rowBody)) {
        final attrs = cellMatch.group(1) ?? '';
        final inner = cellMatch.group(2) ?? '';
        final colLetters = refAttr.firstMatch(attrs)?.group(1);
        final colIdx = colLetters != null
            ? _excelColumnLettersToIndex(colLetters)
            : sequentialCol;
        sequentialCol = colIdx + 1;

        final cellType = typeAttr.firstMatch(attrs)?.group(1) ?? '';
        final styleIdx = int.tryParse(styleAttr.firstMatch(attrs)?.group(1) ?? '');
        var value = '';

        if (cellType == 'inlineStr') {
          final buf = StringBuffer();
          for (final t in tRegex.allMatches(inner)) {
            buf.write(_decodeXmlEntities(t.group(1) ?? ''));
          }
          value = buf.toString().trim();
        } else {
          final rawV = vRegex.firstMatch(inner)?.group(1)?.trim() ?? '';
          if (cellType == 's') {
            final idx = int.tryParse(rawV);
            if (idx != null && idx >= 0 && idx < sharedStrings.length) {
              value = sharedStrings[idx];
            }
          } else if (cellType == 'str' || cellType == 'e') {
            value = _decodeXmlEntities(rawV);
          } else if (cellType == 'b') {
            value = rawV == '1' ? 'TRUE' : 'FALSE';
          } else if (rawV.isNotEmpty) {
            if (styleIdx != null && dateStyleIndices.contains(styleIdx)) {
              final serial = double.tryParse(rawV);
              if (serial != null && serial > 20000 && serial < 90000) {
                value = _formatExcelSerialDate(serial);
              } else {
                value = rawV;
              }
            } else {
              value = rawV;
            }
          }
        }

        if (colIdx > maxCol) maxCol = colIdx;
        cells[colIdx] = value;
      }

      if (maxCol < 0) continue;
      final rowList = List<String>.generate(
        maxCol + 1,
        (i) => (cells[i] ?? '').trim(),
      );
      if (rowList.any((c) => c.isNotEmpty)) {
        table.add(rowList);
      }
    }
    return table;
  }

  static int _excelColumnLettersToIndex(String letters) {
    var result = 0;
    for (var i = 0; i < letters.length; i++) {
      result = result * 26 + (letters.codeUnitAt(i) - 64);
    }
    return result - 1;
  }

  static String _formatExcelSerialDate(double serial) {
    final days = serial.floor();
    final fraction = serial - days;
    final date = DateTime(1899, 12, 30).add(Duration(days: days));
    final totalMinutes = (fraction * 24 * 60).round();
    final hh = (totalMinutes ~/ 60).clamp(0, 23);
    final mm = (totalMinutes % 60).clamp(0, 59);
    String pad2(int n) => n.toString().padLeft(2, '0');
    if (totalMinutes > 0) {
      return '${date.year}-${pad2(date.month)}-${pad2(date.day)} ${pad2(hh)}:${pad2(mm)}';
    }
    return '${date.year}-${pad2(date.month)}-${pad2(date.day)}';
  }

  static String _decodeXmlEntities(String input) {
    var out = input
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'");
    out = out.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
      final code = int.tryParse(m.group(1)!, radix: 16);
      return code != null ? String.fromCharCode(code) : m.group(0)!;
    });
    out = out.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      final code = int.tryParse(m.group(1)!);
      return code != null ? String.fromCharCode(code) : m.group(0)!;
    });
    return out;
  }

  // ---------------------------------------------------------------------------
  // Tabular Statement Auto-Detection & Row Extraction (CSV & XLSX)
  // ---------------------------------------------------------------------------

  StatementParseResult parseTabular(
    List<List<String>> table, {
    StatementColumnMapping? overrideMapping,
    String? sourceBankOverride,
    String? currencyOverride,
    String defaultCurrency = CurrencyRegistry.defaultCode,
    int? fallbackYear,
  }) {
    if (table.isEmpty) {
      return StatementParseResult(
        rows: const [],
        detectedBank: 'Unknown',
        detectedCurrency: CurrencyRegistry.normalizeCode(defaultCurrency),
      );
    }

    final mapping = overrideMapping ??
        detectColumnMapping(table, defaultCurrency: defaultCurrency);
    final headerRow = mapping.headerRowIndex >= 0 &&
            mapping.headerRowIndex < table.length
        ? table[mapping.headerRowIndex]
        : const <String>[];

    // Scan banner lines above header for statement year (e.g. "PERIODE: DESEMBER 2026").
    final bannerText = table
        .take(mapping.headerRowIndex + 1)
        .map((r) => r.join(' '))
        .join('\n');
    final inferredYear =
        _inferYearFromText(bannerText) ?? fallbackYear ?? DateTime.now().year;
    final bankName = (sourceBankOverride != null &&
            sourceBankOverride.trim().isNotEmpty &&
            sourceBankOverride != 'Auto')
        ? sourceBankOverride.trim()
        : mapping.detectedBank;
    final effectiveStatementCurrency = (currencyOverride != null &&
            currencyOverride.trim().isNotEmpty &&
            currencyOverride != 'Auto')
        ? CurrencyRegistry.normalizeCode(currencyOverride)
        : mapping.detectedCurrency;

    final drafts = <StatementDraftRow>[];
    var skipped = 0;

    for (var r = mapping.headerRowIndex + 1; r < table.length; r++) {
      final row = table[r];
      if (row.every((c) => c.trim().isEmpty)) continue;

      final joined = row.join(' | ').trim();
      final lowerJoined = joined.toLowerCase();
      if (_isSummaryOrHeaderRow(lowerJoined)) {
        skipped++;
        continue;
      }

      String cellAt(int? idx) =>
          (idx != null && idx >= 0 && idx < row.length) ? row[idx].trim() : '';

      final dateRaw = cellAt(mapping.dateCol);
      final parsedDate = parseFlexibleDate(dateRaw, fallbackYear: inferredYear);
      if (parsedDate == null) {
        skipped++;
        continue;
      }

      final amountAndType = _extractRowAmountAndType(
        row: row,
        mapping: mapping,
        description: cellAt(mapping.merchantCol),
        statementCurrency: effectiveStatementCurrency,
        forceStatementCurrency: currencyOverride != null &&
            currencyOverride.trim().isNotEmpty &&
            currencyOverride != 'Auto',
      );
      if (amountAndType == null) {
        skipped++;
        continue;
      }

      final (amount, type, rowCurrency) = amountAndType;
      final rowSource = cellAt(mapping.sourceCol);
      final effectiveSource = rowSource.isNotEmpty
          ? rowSource
          : (bankName.isEmpty || bankName == 'Unknown' ? 'Bank' : bankName);
      final rawMerchant = cellAt(mapping.merchantCol);
      final merchant = cleanStatementMerchant(
        rawMerchant,
        fallback: effectiveSource,
      );
      final noteRaw = cellAt(mapping.noteCol);

      drafts.add(
        StatementDraftRow(
          timestamp: parsedDate,
          amount: amount,
          currency: rowCurrency,
          type: type,
          merchant: merchant,
          sourceApp: effectiveSource,
          rawLine: joined,
          note: noteRaw.isEmpty ? null : noteRaw,
        ),
      );
    }

    return StatementParseResult(
      rows: drafts,
      detectedBank: bankName,
      detectedCurrency: effectiveStatementCurrency,
      headers: headerRow,
      table: table,
      mapping: mapping,
      skippedRows: skipped,
    );
  }

  StatementColumnMapping detectColumnMapping(
    List<List<String>> table, {
    String defaultCurrency = CurrencyRegistry.defaultCode,
  }) {
    final fullBanner = table.take(12).map((r) => r.join(' ')).join('\n');
    final detectedBank = inferBankFromText(fullBanner);
    final detectedCurrency = inferCurrencyFromText(
      fullBanner,
      fallback: detectedBank != 'Unknown' ? 'IDR' : defaultCurrency,
    );

    var bestHeaderIdx = 0;
    var bestScore = -1;
    StatementColumnMapping? bestMapping;

    final scanLimit = table.length < 25 ? table.length : 25;
    for (var i = 0; i < scanLimit; i++) {
      final row = table[i];
      if (row.length < 2) continue;

      int? dateCol;
      int? merchantCol;
      int? amountCol;
      bool amountColWasExact = false;
      int? debitCol;
      int? creditCol;
      int? typeCol;
      int? currencyCol;
      int? sourceCol;
      int? noteCol;
      var score = 0;

      for (var c = 0; c < row.length; c++) {
        final h = row[c].trim().toLowerCase();
        if (h.isEmpty) continue;

        if (dateCol == null &&
            _matchesAnyHeader(h, const [
              'date',
              'tanggal',
              'tgl',
              'waktu',
              'posting',
              'trx date',
            ])) {
          dateCol = c;
          score += 3;
        } else if (currencyCol == null &&
            _matchesAnyHeader(h, const [
              'currency',
              'mata uang',
              'ccy',
              'curr',
            ])) {
          currencyCol = c;
          score += 2;
        } else if (debitCol == null &&
            _matchesAnyHeader(h, const [
              'debit',
              'debet',
              'keluar',
              'pengeluaran',
              'withdrawal',
              'outflow',
              'db',
            ]) &&
            !h.contains('cr') &&
            !h.contains('kredit')) {
          debitCol = c;
          score += 3;
        } else if (creditCol == null &&
            _matchesAnyHeader(h, const [
              'kredit',
              'credit',
              'masuk',
              'pemasukan',
              'deposit',
              'inflow',
              'cr',
            ]) &&
            !h.contains('db') &&
            !h.contains('debit') &&
            !h.contains('debet')) {
          creditCol = c;
          score += 3;
        } else if ((amountCol == null || !amountColWasExact) &&
            _matchesAnyHeader(h, const [
              'amount',
              'jumlah',
              'nominal',
              'nilai',
              'mutasi',
              'total',
            ]) &&
            !h.contains('saldo') &&
            !h.contains('balance')) {
          final isExact = h == 'amount' || h == 'jumlah' || h == 'nominal';
          if (amountCol == null) score += 3;
          if (amountCol == null || isExact) {
            amountCol = c;
            amountColWasExact = isExact;
          }
        } else if (typeCol == null &&
            _matchesAnyHeader(h, const [
              'type',
              'tipe',
              'db/cr',
              'cr/db',
              'd/k',
              'jenis',
              'posisi',
              'direction',
            ])) {
          typeCol = c;
          score += 2;
        } else if (merchantCol == null &&
            _matchesAnyHeader(h, const [
              'merchant',
              'keterangan',
              'deskripsi',
              'description',
              'uraian',
              'remark',
              'berita',
              'aktivitas',
              'detail',
              'nama',
              'transaksi',
            ])) {
          merchantCol = c;
          score += 3;
        } else if (sourceCol == null &&
            _matchesAnyHeader(h, const [
              'source',
              'sumber',
              'bank',
              'wallet',
              'rekening',
            ])) {
          sourceCol = c;
          score += 1;
        } else if (noteCol == null &&
            _matchesAnyHeader(h, const [
              'note',
              'notes',
              'catatan',
              'referensi',
              'ref',
            ])) {
          noteCol = c;
          score += 1;
        }
      }

      if (score > bestScore && dateCol != null && (amountCol != null || debitCol != null || creditCol != null)) {
        bestScore = score;
        bestHeaderIdx = i;
        bestMapping = StatementColumnMapping(
          headerRowIndex: bestHeaderIdx,
          dateCol: dateCol,
          merchantCol: merchantCol,
          amountCol: amountCol,
          debitCol: debitCol,
          creditCol: creditCol,
          typeCol: typeCol,
          currencyCol: currencyCol,
          sourceCol: sourceCol,
          noteCol: noteCol,
          detectedBank: detectedBank,
          detectedCurrency: detectedCurrency,
        );
      }
    }

    if (bestMapping != null) return bestMapping;

    // Fallback guess when file has no recognizable header row.
    final colCount = table.first.length;
    return StatementColumnMapping(
      headerRowIndex: 0,
      dateCol: 0,
      merchantCol: colCount > 1 ? 1 : null,
      amountCol: colCount > 2 ? 2 : null,
      detectedBank: detectedBank,
      detectedCurrency: detectedCurrency,
    );
  }

  static bool _matchesAnyHeader(String normalized, List<String> keywords) {
    for (final kw in keywords) {
      if (normalized == kw || normalized.contains(kw)) {
        return true;
      }
    }
    return false;
  }

  (int, TransactionType, String)? _extractRowAmountAndType({
    required List<String> row,
    required StatementColumnMapping mapping,
    required String description,
    required String statementCurrency,
    required bool forceStatementCurrency,
  }) {
    String cellAt(int? idx) =>
        (idx != null && idx >= 0 && idx < row.length) ? row[idx].trim() : '';

    String resolveRowCurrency(String rawAmountCell) {
      if (forceStatementCurrency) return statementCurrency;
      final explicitCol = cellAt(mapping.currencyCol);
      if (explicitCol.isNotEmpty && CurrencyRegistry.isSupported(explicitCol)) {
        return CurrencyRegistry.normalizeCode(explicitCol);
      }
      final cellDetected = _detectCurrencySymbolInCell(
        rawAmountCell,
        fallback: statementCurrency,
      );
      return cellDetected;
    }

    // 1. Separate Debit & Credit columns (e.g., Mandiri, BRI, BNI, Jago exports).
    if (mapping.debitCol != null || mapping.creditCol != null) {
      final debitRaw = cellAt(mapping.debitCol);
      final creditRaw = cellAt(mapping.creditCol);
      final debitCurr = resolveRowCurrency(debitRaw);
      final creditCurr = resolveRowCurrency(creditRaw);
      final debitAmt = _parseStatementAmount(debitRaw, currency: debitCurr);
      final creditAmt = _parseStatementAmount(creditRaw, currency: creditCurr);
      if (debitAmt != null && debitAmt > 0 && (creditAmt == null || creditAmt == 0)) {
        return (debitAmt, TransactionType.expense, debitCurr);
      }
      if (creditAmt != null && creditAmt > 0 && (debitAmt == null || debitAmt == 0)) {
        return (creditAmt, TransactionType.income, creditCurr);
      }
    }

    // 2. Single Amount column (with sign, DB/CR suffix, or dedicated Type column).
    final amountRaw = cellAt(mapping.amountCol);
    if (amountRaw.isEmpty) return null;
    final rowCurrency = resolveRowCurrency(amountRaw);
    final amount = _parseStatementAmount(amountRaw, currency: rowCurrency);
    if (amount == null || amount <= 0) return null;

    final typeRaw = cellAt(mapping.typeCol).toLowerCase();
    final lowerAmount = amountRaw.toLowerCase();

    TransactionType? resolvedType;
    if (typeRaw.isNotEmpty) {
      if (typeRaw == 'cr' ||
          typeRaw == 'k' ||
          typeRaw.contains('credit') ||
          typeRaw.contains('kredit') ||
          typeRaw.contains('income') ||
          typeRaw.contains('masuk')) {
        resolvedType = TransactionType.income;
      } else if (typeRaw == 'db' ||
          typeRaw == 'd' ||
          typeRaw.contains('debit') ||
          typeRaw.contains('debet') ||
          typeRaw.contains('expense') ||
          typeRaw.contains('keluar')) {
        resolvedType = TransactionType.expense;
      }
    }

    if (resolvedType == null) {
      if (RegExp(r'\b(cr|kredit|credit)\b').hasMatch(lowerAmount) ||
          lowerAmount.startsWith('+')) {
        resolvedType = TransactionType.income;
      } else if (RegExp(r'\b(db|debet|debit)\b').hasMatch(lowerAmount) ||
          lowerAmount.startsWith('-') ||
          (lowerAmount.startsWith('(') && lowerAmount.endsWith(')'))) {
        resolvedType = TransactionType.expense;
      } else {
        resolvedType = const TransactionParser().detectType(description);
      }
    }

    return (amount, resolvedType, rowCurrency);
  }

  // ---------------------------------------------------------------------------
  // PDF e-Statement Text Parsing (BCA, Mandiri, Jago, SeaBank, BRI, BNI, Generic)
  // ---------------------------------------------------------------------------

  StatementParseResult parsePdfPages(
    List<String> pages, {
    String? sourceBankOverride,
    String? currencyOverride,
    String defaultCurrency = CurrencyRegistry.defaultCode,
    int? fallbackYear,
  }) {
    final fullText = pages.join('\n');
    if (fullText.trim().isEmpty) {
      return StatementParseResult(
        rows: const [],
        detectedBank: 'Unknown',
        detectedCurrency: CurrencyRegistry.normalizeCode(defaultCurrency),
      );
    }

    final detectedBank = (sourceBankOverride != null &&
            sourceBankOverride.trim().isNotEmpty &&
            sourceBankOverride != 'Auto')
        ? sourceBankOverride.trim()
        : inferBankFromText(fullText);
    final detectedCurrency = (currencyOverride != null &&
            currencyOverride.trim().isNotEmpty &&
            currencyOverride != 'Auto')
        ? CurrencyRegistry.normalizeCode(currencyOverride)
        : inferCurrencyFromText(
            fullText,
            fallback: detectedBank != 'Unknown' ? 'IDR' : defaultCurrency,
          );
    final forceStatementCurrency = currencyOverride != null &&
        currencyOverride.trim().isNotEmpty &&
        currencyOverride != 'Auto';
    final inferredYear =
        _inferYearFromText(fullText) ?? fallbackYear ?? DateTime.now().year;

    // Group wrapped lines into logical records starting with a leading date.
    final dateStartRegex = RegExp(
      r'^\s*(\d{4}-\d{2}-\d{2}|\d{1,2}[/-]\d{1,2}(?:[/-]\d{2,4})?|\d{1,2}\s+(?:jan|feb|mar|apr|mei|may|jun|jul|agu|agt|aug|sep|sept|okt|oct|nov|des|dec)[a-z]*\s+\d{2,4})\b',
      caseSensitive: false,
    );

    final logicalRecords = <({String dateToken, String body})>[];
    String? activeDate;
    final activeBuf = StringBuffer();

    void flushRecord() {
      if (activeDate != null && activeBuf.isNotEmpty) {
        logicalRecords.add((
          dateToken: activeDate!,
          body: activeBuf.toString().replaceAll(RegExp(r'\s+'), ' ').trim(),
        ));
      }
      activeDate = null;
      activeBuf.clear();
    }

    for (final page in pages) {
      final lines = page.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
      for (final rawLine in lines) {
        final line = rawLine.trim();
        if (line.isEmpty) continue;
        final lower = line.toLowerCase();

        // Stop accumulating across page footers / summary tables.
        if (_isPdfMetadataNoise(lower)) {
          flushRecord();
          continue;
        }

        final m = dateStartRegex.firstMatch(line);
        if (m != null) {
          final candidateToken = m.group(1)!;
          final parsedDate = parseFlexibleDate(
            candidateToken,
            fallbackYear: inferredYear,
          );
          if (parsedDate != null) {
            flushRecord();
            activeDate = candidateToken;
            activeBuf.write(line.substring(m.end).trim());
            continue;
          }
        }

        if (activeDate != null) {
          if (activeBuf.isNotEmpty) activeBuf.write(' ');
          activeBuf.write(line);
        }
      }
      flushRecord();
    }

    // Extract amount, direction, and merchant from each logical PDF transaction record.
    final amountTokenRegex = RegExp(
      r'([+-]?\s*(?:Rp\.?|IDR|US\$|USD|S\$|SGD|A\$|AUD|C\$|CAD|HK\$|HKD|NT\$|TWD|NZ\$|NZD|RM|MYR|EUR|GBP|JPY|THB|KRW|CNY|PHP|VND|CHF|INR|AED|SAR|\$|€|£|¥|฿|₩|₱|₫)?\s*(?:\d{1,3}(?:[.,]\d{3})+(?:[.,]\d{2})?|\d+(?:[.,]\d{2})))(?:\s*(DB|CR|D|K))?(?!\d)',
      caseSensitive: false,
    );

    final drafts = <StatementDraftRow>[];
    var skipped = 0;

    for (final rec in logicalRecords) {
      final lowerBody = rec.body.toLowerCase();
      if (_isSummaryOrHeaderRow(lowerBody)) {
        skipped++;
        continue;
      }

      final date = parseFlexibleDate(rec.dateToken, fallbackYear: inferredYear);
      if (date == null) {
        skipped++;
        continue;
      }

      final matches = amountTokenRegex.allMatches(rec.body).where((m) {
        final rawNum = (m.group(1) ?? '').trim();
        // Exclude pure 4-digit years like "2026" or short branch codes like "0000"
        // unless accompanied by separator/currency/DB/CR.
        final hasSep = rawNum.contains('.') || rawNum.contains(',');
        final hasCurrency = _currencyPrefixInCellRegex.hasMatch(rawNum);
        final hasFlag = (m.group(2) ?? '').isNotEmpty;
        if (!hasSep && !hasCurrency && !hasFlag) return false;
        final tokenCurrency = forceStatementCurrency
            ? detectedCurrency
            : _detectCurrencySymbolInCell(rawNum, fallback: detectedCurrency);
        final val = _parseStatementAmount(rawNum, currency: tokenCurrency);
        final minValid = (tokenCurrency == 'IDR' ||
                tokenCurrency == 'VND' ||
                tokenCurrency == 'KRW')
            ? 100
            : 1;
        return val != null && val >= minValid;
      }).toList();

      if (matches.isEmpty) {
        skipped++;
        continue;
      }

      // Bank e-Statements usually list `[Transaction Amount (DB/CR)] [Running Balance]`.
      // Prefer an explicitly flagged DB/CR token, or the first non-zero monetary token
      // before the trailing balance column.
      RegExpMatch chosen = matches.first;
      final flagged = matches.where((m) => (m.group(2) ?? '').isNotEmpty).toList();
      if (flagged.isNotEmpty) {
        chosen = flagged.first;
      } else if (matches.length >= 2) {
        // When two columns appear (Debit / Credit + Running Balance), skip leading "0.00"
        // and pick the non-zero transaction figure before the final running balance.
        final nonTrailing = matches.sublist(0, matches.length - 1);
        final nonZero = nonTrailing.where((m) {
          final rawToken = m.group(1) ?? '';
          final c = forceStatementCurrency
              ? detectedCurrency
              : _detectCurrencySymbolInCell(rawToken, fallback: detectedCurrency);
          final v = _parseStatementAmount(rawToken, currency: c);
          return v != null && v > 0;
        }).toList();
        chosen = nonZero.isNotEmpty ? nonZero.first : matches.first;
      }

      final chosenRaw = (chosen.group(1) ?? '').trim();
      final chosenFlag = (chosen.group(2) ?? '').trim().toUpperCase();
      final rowCurrency = forceStatementCurrency
          ? detectedCurrency
          : _detectCurrencySymbolInCell(chosenRaw, fallback: detectedCurrency);
      final amount = _parseStatementAmount(chosenRaw, currency: rowCurrency);
      if (amount == null || amount <= 0) {
        skipped++;
        continue;
      }

      TransactionType type;
      if (chosenFlag == 'CR' || chosenFlag == 'K' || chosenRaw.startsWith('+')) {
        type = TransactionType.income;
      } else if (chosenFlag == 'DB' ||
          chosenFlag == 'D' ||
          chosenRaw.startsWith('-')) {
        type = TransactionType.expense;
      } else if (RegExp(r'\b(cr|kredit|credit)\b', caseSensitive: false)
          .hasMatch(rec.body)) {
        type = TransactionType.income;
      } else if (RegExp(r'\b(db|debet|debit)\b', caseSensitive: false)
          .hasMatch(rec.body)) {
        type = TransactionType.expense;
      } else {
        type = const TransactionParser().detectType(rec.body);
      }

      // Remove matched monetary tail from description to yield a clean merchant label.
      final merchantSlice = rec.body.substring(0, chosen.start).trim();
      final effectiveSource =
          detectedBank == 'Unknown' ? 'Bank' : detectedBank;
      final merchant = cleanStatementMerchant(
        merchantSlice.isEmpty ? rec.body : merchantSlice,
        fallback: effectiveSource,
      );

      drafts.add(
        StatementDraftRow(
          timestamp: date,
          amount: amount,
          currency: rowCurrency,
          type: type,
          merchant: merchant,
          sourceApp: effectiveSource,
          rawLine: '${rec.dateToken} ${rec.body}',
        ),
      );
    }

    return StatementParseResult(
      rows: drafts,
      detectedBank: detectedBank,
      detectedCurrency: detectedCurrency,
      skippedRows: skipped,
    );
  }

  // ---------------------------------------------------------------------------
  // Shared Helpers (Pure Dart)
  // ---------------------------------------------------------------------------

  static final RegExp _currencyPrefixInCellRegex = RegExp(
    r'(Rp\.?|IDR|US\$|USD|S\$|SGD|A\$|AUD|C\$|CAD|HK\$|HKD|NT\$|TWD|NZ\$|NZD|'
    r'MX\$|MXN|CN¥|CNY|RMB|RM|MYR|EUR|GBP|JPY|THB|KRW|PHP|VND|CHF|INR|AED|SAR|'
    r'TRY|BRL|R\$|\$|€|£|¥|฿|₩|₱|₫|₹|₺)',
    caseSensitive: false,
  );

  static String _detectCurrencySymbolInCell(
    String rawCell, {
    required String fallback,
  }) {
    final m = _currencyPrefixInCellRegex.firstMatch(rawCell);
    if (m == null) return CurrencyRegistry.normalizeCode(fallback);
    return TransactionParser.resolveCurrencyToken(
      m.group(1)!,
      contextText: rawCell,
      defaultCurrency: fallback,
    );
  }

  /// Infers statement currency from banner headers (`Kode Mata Uang : USD`,
  /// `Currency: SGD`, `Amount (EUR)`) or dominant currency markers.
  static String inferCurrencyFromText(
    String text, {
    String fallback = CurrencyRegistry.defaultCode,
  }) {
    final explicitHeader = RegExp(
      r'(?:kode\s+mata\s+uang|mata\s+uang|account\s+currency|statement\s+currency|currency)\s*[:\-]?\s*([A-Z]{3})\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (explicitHeader != null) {
      final code = explicitHeader.group(1)!.toUpperCase();
      if (CurrencyRegistry.isSupported(code)) return code;
    }

    final amountHeader = RegExp(
      r'\b(?:amount|jumlah|nominal)\s*\(\s*([A-Z]{3})\s*\)',
      caseSensitive: false,
    ).firstMatch(text);
    if (amountHeader != null) {
      final code = amountHeader.group(1)!.toUpperCase();
      if (CurrencyRegistry.isSupported(code)) return code;
    }

    return CurrencyRegistry.normalizeCode(fallback);
  }

  static bool _isSummaryOrHeaderRow(String lower) {
    for (final kw in _summaryRowKeywords) {
      if (lower.contains(kw)) return true;
    }
    return false;
  }

  static bool _isPdfMetadataNoise(String lower) {
    if (lower.startsWith('halaman ') || lower.startsWith('page ')) return true;
    if (lower.contains('rekening tahapan') ||
        lower.contains('no. rekening') ||
        lower.contains('nomor rekening') ||
        lower.contains('tanggal keterangan') ||
        lower.contains('tgl keterangan') ||
        lower.contains('bersambung ke halaman') ||
        lower.contains('apabila nasabah tidak')) {
      return true;
    }
    return false;
  }

  static int? _parseStatementAmount(
    String raw, {
    String currency = CurrencyRegistry.defaultCode,
  }) {
    var clean = raw.trim();
    if (clean.isEmpty) return null;
    clean = clean
        .replaceAll(
          RegExp(r'\b(DB|CR|DEBIT|DEBET|KREDIT|CREDIT)\b', caseSensitive: false),
          '',
        )
        .replaceAll(_currencyPrefixInCellRegex, '')
        .replaceAll('(', '')
        .replaceAll(')', '')
        .replaceAll('+', '')
        .replaceAll('-', '')
        .trim();
    if (clean.isEmpty || clean == '0' || clean == '0.00' || clean == '0,00') {
      return 0;
    }
    return TransactionParser.normalizeAmount(clean, currency);
  }

  static DateTime? parseFlexibleDate(
    String raw, {
    int? fallbackYear,
  }) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final yearFallback = fallbackYear ?? DateTime.now().year;

    // 1. Excel serial date number (e.g. "46375" or "46375.5")
    if (RegExp(r'^\d{5}(?:\.\d+)?$').hasMatch(text)) {
      final serial = double.tryParse(text);
      if (serial != null && serial > 20000 && serial < 90000) {
        final days = serial.floor();
        final frac = serial - days;
        final d = DateTime(1899, 12, 30).add(Duration(days: days));
        final mins = (frac * 24 * 60).round();
        return DateTime(d.year, d.month, d.day, mins ~/ 60, mins % 60);
      }
    }

    // Optional HH:mm[:ss] time suffix
    var hour = 12;
    var minute = 0;
    final timeMatch = RegExp(r'\b(\d{1,2}):(\d{2})(?::\d{2})?\b').firstMatch(text);
    if (timeMatch != null) {
      hour = (int.tryParse(timeMatch.group(1)!) ?? 12).clamp(0, 23);
      minute = (int.tryParse(timeMatch.group(2)!) ?? 0).clamp(0, 59);
    }

    // 2. ISO YYYY-MM-DD or YYYY/MM/DD
    final iso = RegExp(r'\b(\d{4})[/-](\d{1,2})[/-](\d{1,2})\b').firstMatch(text);
    if (iso != null) {
      return _safeDate(
        int.parse(iso.group(1)!),
        int.parse(iso.group(2)!),
        int.parse(iso.group(3)!),
        hour,
        minute,
      );
    }

    // 3. DD/MM/YYYY or DD-MM-YYYY or DD/MM/YY
    final dmy = RegExp(r'\b(\d{1,2})[/-](\d{1,2})[/-](\d{2,4})\b').firstMatch(text);
    if (dmy != null) {
      final d = int.parse(dmy.group(1)!);
      final m = int.parse(dmy.group(2)!);
      var y = int.parse(dmy.group(3)!);
      if (y < 100) y += 2000;
      return _safeDate(y, m, d, hour, minute);
    }

    // 4. DD MMM YYYY (e.g. "18 Des 2026", "18 Dec 2026")
    final dMonY = RegExp(
      r'\b(\d{1,2})\s+([A-Za-z]{3,10})\s+(\d{2,4})\b',
    ).firstMatch(text);
    if (dMonY != null) {
      final d = int.parse(dMonY.group(1)!);
      final m = _monthNames[dMonY.group(2)!.toLowerCase()];
      var y = int.parse(dMonY.group(3)!);
      if (y < 100) y += 2000;
      if (m != null) return _safeDate(y, m, d, hour, minute);
    }

    // 5. BCA short date DD/MM (uses statement header year!)
    final dm = RegExp(r'^(\d{1,2})[/-](\d{1,2})$').firstMatch(text);
    if (dm != null) {
      return _safeDate(
        yearFallback,
        int.parse(dm.group(2)!),
        int.parse(dm.group(1)!),
        hour,
        minute,
      );
    }

    return null;
  }

  static DateTime? _safeDate(int y, int m, int d, int h, int min) {
    if (y < 2000 || y > 2100 || m < 1 || m > 12 || d < 1 || d > 31) {
      return null;
    }
    final dt = DateTime(y, m, d, h, min);
    if (dt.year != y || dt.month != m || dt.day != d) return null;
    return dt;
  }

  static int? _inferYearFromText(String text) {
    final periode = RegExp(
      r'(?:periode|period|bulan|month|statement)[^\n\r]{0,35}\b(20\d{2})\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (periode != null) {
      return int.tryParse(periode.group(1)!);
    }
    final anyYear = RegExp(r'\b(202\d)\b').firstMatch(text);
    return anyYear != null ? int.tryParse(anyYear.group(1)!) : null;
  }

  static String inferBankFromText(String text) {
    final lower = text.toLowerCase();
    if (lower.contains('bank central asia') ||
        lower.contains('klikbca') ||
        lower.contains('mybca') ||
        lower.contains('rekening tahapan') ||
        lower.contains('trsf e-banking') ||
        (lower.contains('kode mata uang') && lower.contains('cabang')) ||
        RegExp(r'\bbca\b').hasMatch(lower)) {
      return 'BCA';
    }
    if (lower.contains('mandiri') || lower.contains('livin')) {
      return 'Mandiri';
    }
    if (lower.contains('bank jago') || lower.contains('jago')) {
      return 'Bank Jago';
    }
    if (lower.contains('seabank')) return 'SeaBank';
    if (lower.contains('jenius') || lower.contains('btpn') || lower.contains('smbc')) {
      return 'Jenius';
    }
    if (lower.contains('blu by bca') || lower.contains('bca digital')) {
      return 'blu';
    }
    if (lower.contains('bank rakyat indonesia') ||
        lower.contains('brimo') ||
        RegExp(r'\bbri\b').hasMatch(lower)) {
      return 'BRI';
    }
    if (lower.contains('bank negara indonesia') ||
        lower.contains('wondr') ||
        RegExp(r'\bbni\b').hasMatch(lower)) {
      return 'BNI';
    }
    if (lower.contains('gopay')) return 'GoPay';
    if (lower.contains('ovo')) return 'OVO';
    if (lower.contains('dana')) return 'DANA';
    if (lower.contains('shopeepay')) return 'ShopeePay';
    return 'Unknown';
  }

  static String cleanStatementMerchant(
    String raw, {
    required String fallback,
  }) {
    var clean = raw
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(
          RegExp(
            r'^(TRSF\s+E-BANKING\s+(?:DB|CR)|BI-FAST\s+(?:DB|CR)|QRIS\s+MPM|TRANSAKSI\s+DEBIT|PEMBAYARAN\s+QRIS|TRANSFER\s+(?:KE|DARI)|TRF\s+(?:KE|DARI)|SWITCHING\s+(?:DB|CR))\s*[:/-]*\s*',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(RegExp(r'\b\d{4}\s+FTSCY/[A-Z0-9]+\b', caseSensitive: false), '')
        .replaceAll(RegExp(r'\b\d{6,}\b'), '')
        .replaceAll(RegExp(r'^[\s:.,/-]+|[\s:.,/-]+$'), '')
        .trim();

    if (clean.isEmpty) return fallback;
    if (clean.length > 52) {
      clean = clean.substring(0, 52).trim();
    }

    // Soft title-case ALL CAPS bank ledger descriptions while preserving acronyms.
    if (clean == clean.toUpperCase() && clean.length > 4) {
      final words = clean.split(' ');
      clean = words.map((w) {
        if (w.length <= 2 || w == 'QRIS' || w == 'BCA' || w == 'BRI' || w == 'BNI' || w == 'PT' || w == 'CV' || w == 'VA') {
          return w;
        }
        return '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}';
      }).join(' ');
    }
    return clean;
  }
}
