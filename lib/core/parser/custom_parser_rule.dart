import 'dart:convert';

import '../models/currency.dart';
import '../models/domain_enums.dart';

/// How a custom parser rule resolves transaction direction (`expense` vs `income`).
enum CustomParserTypeMode {
  auto('auto', 'Auto'),
  expense('expense', 'Expense'),
  income('income', 'Income');

  const CustomParserTypeMode(this.value, this.label);
  final String value;
  final String label;

  static CustomParserTypeMode fromValue(String? raw) {
    return values.firstWhere(
      (e) => e.value == raw,
      orElse: () => CustomParserTypeMode.auto,
    );
  }
}

/// Pure-Dart user-defined parser rule for unsupported Indonesian banks,
/// e-wallets, or bespoke notification/email formats.
///
/// Evaluated inside `TransactionParser.parse` strictly after OTP/promo
/// rejection and before built-in fallback extraction.
class CustomParserRule {
  const CustomParserRule({
    required this.id,
    required this.name,
    required this.sourceApp,
    required this.pattern,
    this.sourceContains = '',
    this.typeMode = CustomParserTypeMode.auto,
    this.defaultCurrency,
    this.priority = 10,
    this.enabled = true,
    this.isGuided = true,
    this.amountPrefix = '',
    this.merchantPrefix = '',
  });

  final String id;
  final String name;
  final String sourceApp;
  final String pattern;

  /// Optional case-insensitive substring that must appear in `input.sourceApp`
  /// or `input.rawText` before this regex is evaluated.
  final String sourceContains;

  final CustomParserTypeMode typeMode;

  /// Optional ISO-4217 currency code (e.g. `'USD'`, `'SGD'`, `'IDR'`).
  /// When `null`, auto-detects from matched amount symbol/code or active Base Currency.
  final String? defaultCurrency;

  final int priority;
  final bool enabled;

  /// Metadata allowing Guided Builder edits to reopen cleanly with prefixes.
  final bool isGuided;
  final String amountPrefix;
  final String merchantPrefix;

  CustomParserRule copyWith({
    String? id,
    String? name,
    String? sourceApp,
    String? pattern,
    String? sourceContains,
    CustomParserTypeMode? typeMode,
    String? defaultCurrency,
    bool clearDefaultCurrency = false,
    int? priority,
    bool? enabled,
    bool? isGuided,
    String? amountPrefix,
    String? merchantPrefix,
  }) {
    return CustomParserRule(
      id: id ?? this.id,
      name: name ?? this.name,
      sourceApp: sourceApp ?? this.sourceApp,
      pattern: pattern ?? this.pattern,
      sourceContains: sourceContains ?? this.sourceContains,
      typeMode: typeMode ?? this.typeMode,
      defaultCurrency: clearDefaultCurrency
          ? null
          : (defaultCurrency ?? this.defaultCurrency),
      priority: priority ?? this.priority,
      enabled: enabled ?? this.enabled,
      isGuided: isGuided ?? this.isGuided,
      amountPrefix: amountPrefix ?? this.amountPrefix,
      merchantPrefix: merchantPrefix ?? this.merchantPrefix,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'sourceApp': sourceApp,
        'pattern': pattern,
        'sourceContains': sourceContains,
        'typeMode': typeMode.value,
        if (defaultCurrency != null && defaultCurrency!.trim().isNotEmpty)
          'defaultCurrency': CurrencyRegistry.normalizeCode(defaultCurrency),
        'priority': priority,
        'enabled': enabled,
        'isGuided': isGuided,
        'amountPrefix': amountPrefix,
        'merchantPrefix': merchantPrefix,
      };

  static CustomParserRule? fromJson(Map<String, dynamic> map) {
    final id = (map['id'] as String? ?? '').trim();
    final name = (map['name'] as String? ?? '').trim();
    final pattern = (map['pattern'] as String? ?? '').trim();
    if (id.isEmpty || name.isEmpty || pattern.isEmpty) return null;
    final sourceApp = (map['sourceApp'] as String? ?? '').trim();
    final rawCurrency = (map['defaultCurrency'] as String? ?? '').trim();
    return CustomParserRule(
      id: id,
      name: name,
      sourceApp: sourceApp.isEmpty ? name : sourceApp,
      pattern: pattern,
      sourceContains: (map['sourceContains'] as String? ?? '').trim(),
      typeMode: CustomParserTypeMode.fromValue(map['typeMode'] as String?),
      defaultCurrency: rawCurrency.isEmpty
          ? null
          : CurrencyRegistry.normalizeCode(rawCurrency),
      priority: (map['priority'] as num?)?.toInt() ?? 10,
      enabled: map['enabled'] as bool? ?? true,
      isGuided: map['isGuided'] as bool? ?? false,
      amountPrefix: (map['amountPrefix'] as String? ?? '').trim(),
      merchantPrefix: (map['merchantPrefix'] as String? ?? '').trim(),
    );
  }

  static String encodeList(List<CustomParserRule> rules) {
    return jsonEncode(rules.map((r) => r.toJson()).toList());
  }

  static List<CustomParserRule> decodeList(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final rules = <CustomParserRule>[];
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          final parsed = fromJson(item);
          if (parsed != null) rules.add(parsed);
        }
      }
      rules.sort((a, b) => b.priority.compareTo(a.priority));
      return rules;
    } catch (_) {
      return const [];
    }
  }

  /// Validates a Dart regular expression pattern. Returns `null` when valid, or
  /// a concise error string if malformed.
  static String? validateRegex(String pattern) {
    final trimmed = pattern.trim();
    if (trimmed.isEmpty) return 'Pattern cannot be empty';
    try {
      RegExp(trimmed, caseSensitive: false, multiLine: true);
      return null;
    } on FormatException catch (e) {
      return e.message;
    }
  }

  /// Generates an order-independent, multi-line safe named-group regex from
  /// Guided Builder fields (`amountPrefix`, optional `merchantPrefix`, and
  /// optional `triggerKeyword`).
  static String buildGuidedRegex({
    required String amountPrefix,
    String merchantPrefix = '',
    String triggerKeyword = '',
  }) {
    final buf = StringBuffer('^');
    final cleanTrigger = triggerKeyword.trim();
    final cleanAmountPrefix = amountPrefix.trim();
    final cleanMerchantPrefix = merchantPrefix.trim();

    if (cleanTrigger.isNotEmpty) {
      buf.write(r'(?=[\s\S]*?');
      buf.write(RegExp.escape(cleanTrigger));
      buf.write(')');
    }

    // Amount lookahead: matches optional currency symbol/code + grouped or plain digits.
    const currSym =
        r'(?:Rp\.?|IDR|US\$|USD|S\$|SGD|A\$|AUD|C\$|CAD|HK\$|HKD|NT\$|TWD|NZ\$|NZD|MX\$|MXN|CN¥|CNY|RMB|RM|MYR|EUR|GBP|JPY|THB|KRW|PHP|VND|CHF|INR|AED|SAR|TRY|BRL|R\$|\$|€|£|¥|฿|₩|₱|₫|₹|₺)';
    const amountGroup =
        '(?<amount>(?:$currSym)?\\s*[0-9]{1,3}(?:[.,][0-9]{3})+(?:[.,][0-9]{1,2})?|(?:$currSym)?\\s*[0-9]+(?:[.,][0-9]{1,2})?)';
    if (cleanAmountPrefix.isNotEmpty) {
      buf.write(r'(?=[\s\S]*?');
      buf.write(RegExp.escape(cleanAmountPrefix));
      buf.write(r'[\s:=/-]*');
      buf.write(amountGroup);
      buf.write(')');
    } else {
      buf.write(r'(?=[\s\S]*?');
      buf.write(
        '(?<amount>$currSym\\s*[0-9]{1,3}(?:[.,][0-9]{3})*(?:[.,][0-9]{1,2})?)',
      );
      buf.write(')');
    }

    if (cleanMerchantPrefix.isNotEmpty) {
      final stopWords = <String>[
        'sebesar',
        'senilai',
        'nominal',
        r'rp\.?',
        'idr',
        'usd',
        'sgd',
        'myr',
        'eur',
        'gbp',
        'jpy',
        'rm',
        'berhasil',
        'sukses',
        'selesai',
        'pada',
        'tgl',
        'tanggal',
        'saldo',
      ];
      if (cleanAmountPrefix.isNotEmpty) {
        stopWords.add(RegExp.escape(cleanAmountPrefix));
      }
      final stopAlternation = stopWords.join('|');
      buf.write(r'(?=[\s\S]*?');
      buf.write(RegExp.escape(cleanMerchantPrefix));
      buf.write(r'[\s:=/-]+(?<merchant>[^\r\n.,;|]+?)(?=\s+(?:');
      buf.write(stopAlternation);
      buf.write(r')(?:\b|[\s:])|[\r\n.,;|]|$))');
    }

    return buf.toString();
  }

  /// Resolves the explicit [TransactionType] override or returns `null` for auto.
  TransactionType? get forcedType {
    switch (typeMode) {
      case CustomParserTypeMode.auto:
        return null;
      case CustomParserTypeMode.expense:
        return TransactionType.expense;
      case CustomParserTypeMode.income:
        return TransactionType.income;
    }
  }
}
