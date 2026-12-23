import 'dart:convert';

/// Compact axis suffix style for constrained chart labels.
enum CompactAxisStyle {
  /// Indonesian suffixes: `rb` (thousand), `jt` (million), `M` (billion).
  indonesian,

  /// International suffixes: `K` (thousand), `M` (million), `B` (billion).
  international,
}

/// Pure-Dart specification for a supported currency.
///
/// All monetary amounts in Ting! are stored strictly as integer minor units:
/// - `decimalDigits == 0` (`minorFactor == 1`): e.g. `Rp 50.000` -> `50000`, `¥1,500` -> `1500`
/// - `decimalDigits == 2` (`minorFactor == 100`): e.g. `$19.99` -> `1999`, `S$15.50` -> `1550`
class CurrencySpec {
  const CurrencySpec({
    required this.code,
    required this.name,
    required this.symbol,
    required this.decimalDigits,
    this.spaceAfterSymbol = false,
    this.thousandsSeparator = ',',
    this.decimalSeparator = '.',
    this.compactStyle = CompactAxisStyle.international,
  });

  final String code;
  final String name;
  final String symbol;
  final int decimalDigits;
  final bool spaceAfterSymbol;
  final String thousandsSeparator;
  final String decimalSeparator;
  final CompactAxisStyle compactStyle;

  int get minorFactor {
    var factor = 1;
    for (var i = 0; i < decimalDigits; i++) {
      factor *= 10;
    }
    return factor;
  }

  bool get hasDecimals => decimalDigits > 0;

  String get prefixWithSpacing => spaceAfterSymbol ? '$symbol ' : symbol;

  bool get isDollarCurrency => const {
        'USD',
        'SGD',
        'AUD',
        'CAD',
        'HKD',
        'TWD',
        'NZD',
        'MXN',
      }.contains(code);
}

/// Curated registry of ~24 popular currencies supported natively by Ting!
/// plus bundled offline baseline FX rates (units per 1 USD).
class CurrencyRegistry {
  const CurrencyRegistry._();

  static const String defaultCode = 'IDR';

  static const List<CurrencySpec> supported = [
    CurrencySpec(
      code: 'IDR',
      name: 'Indonesian Rupiah',
      symbol: 'Rp',
      decimalDigits: 0,
      spaceAfterSymbol: true,
      thousandsSeparator: '.',
      decimalSeparator: ',',
      compactStyle: CompactAxisStyle.indonesian,
    ),
    CurrencySpec(
      code: 'USD',
      name: 'US Dollar',
      symbol: r'$',
      decimalDigits: 2,
    ),
    CurrencySpec(
      code: 'SGD',
      name: 'Singapore Dollar',
      symbol: r'S$',
      decimalDigits: 2,
    ),
    CurrencySpec(
      code: 'MYR',
      name: 'Malaysian Ringgit',
      symbol: 'RM',
      decimalDigits: 2,
      spaceAfterSymbol: true,
    ),
    CurrencySpec(
      code: 'EUR',
      name: 'Euro',
      symbol: '€',
      decimalDigits: 2,
      thousandsSeparator: '.',
      decimalSeparator: ',',
    ),
    CurrencySpec(
      code: 'GBP',
      name: 'British Pound',
      symbol: '£',
      decimalDigits: 2,
    ),
    CurrencySpec(
      code: 'JPY',
      name: 'Japanese Yen',
      symbol: '¥',
      decimalDigits: 0,
    ),
    CurrencySpec(
      code: 'AUD',
      name: 'Australian Dollar',
      symbol: r'A$',
      decimalDigits: 2,
    ),
    CurrencySpec(
      code: 'THB',
      name: 'Thai Baht',
      symbol: '฿',
      decimalDigits: 2,
    ),
    CurrencySpec(
      code: 'KRW',
      name: 'South Korean Won',
      symbol: '₩',
      decimalDigits: 0,
    ),
    CurrencySpec(
      code: 'CNY',
      name: 'Chinese Yuan',
      symbol: 'CN¥',
      decimalDigits: 2,
    ),
    CurrencySpec(
      code: 'HKD',
      name: 'Hong Kong Dollar',
      symbol: r'HK$',
      decimalDigits: 2,
    ),
    CurrencySpec(
      code: 'TWD',
      name: 'New Taiwan Dollar',
      symbol: r'NT$',
      decimalDigits: 2,
    ),
    CurrencySpec(
      code: 'PHP',
      name: 'Philippine Peso',
      symbol: '₱',
      decimalDigits: 2,
    ),
    CurrencySpec(
      code: 'VND',
      name: 'Vietnamese Dong',
      symbol: '₫',
      decimalDigits: 0,
      thousandsSeparator: '.',
      decimalSeparator: ',',
    ),
    CurrencySpec(
      code: 'CAD',
      name: 'Canadian Dollar',
      symbol: r'C$',
      decimalDigits: 2,
    ),
    CurrencySpec(
      code: 'CHF',
      name: 'Swiss Franc',
      symbol: 'CHF',
      decimalDigits: 2,
      spaceAfterSymbol: true,
    ),
    CurrencySpec(
      code: 'NZD',
      name: 'New Zealand Dollar',
      symbol: r'NZ$',
      decimalDigits: 2,
    ),
    CurrencySpec(
      code: 'INR',
      name: 'Indian Rupee',
      symbol: '₹',
      decimalDigits: 2,
    ),
    CurrencySpec(
      code: 'AED',
      name: 'UAE Dirham',
      symbol: 'AED',
      decimalDigits: 2,
      spaceAfterSymbol: true,
    ),
    CurrencySpec(
      code: 'SAR',
      name: 'Saudi Riyal',
      symbol: 'SAR',
      decimalDigits: 2,
      spaceAfterSymbol: true,
    ),
    CurrencySpec(
      code: 'TRY',
      name: 'Turkish Lira',
      symbol: '₺',
      decimalDigits: 2,
      thousandsSeparator: '.',
      decimalSeparator: ',',
    ),
    CurrencySpec(
      code: 'BRL',
      name: 'Brazilian Real',
      symbol: r'R$',
      decimalDigits: 2,
      spaceAfterSymbol: true,
      thousandsSeparator: '.',
      decimalSeparator: ',',
    ),
    CurrencySpec(
      code: 'MXN',
      name: 'Mexican Peso',
      symbol: r'MX$',
      decimalDigits: 2,
    ),
  ];

  static final Map<String, CurrencySpec> _byCode = {
    for (final spec in supported) spec.code: spec,
  };

  /// Bundled offline baseline market rates relative to 1 USD.
  /// Used whenever no cached/fetched rates exist yet or the device is offline.
  static const Map<String, double> bundledRatesPerUsd = {
    'USD': 1.0,
    'IDR': 16200.0,
    'SGD': 1.34,
    'MYR': 4.45,
    'EUR': 0.92,
    'GBP': 0.79,
    'JPY': 155.0,
    'AUD': 1.54,
    'THB': 34.5,
    'KRW': 1400.0,
    'CNY': 7.25,
    'HKD': 7.78,
    'TWD': 32.5,
    'PHP': 58.0,
    'VND': 25400.0,
    'CAD': 1.40,
    'CHF': 0.88,
    'NZD': 1.68,
    'INR': 84.5,
    'AED': 3.6725,
    'SAR': 3.75,
    'TRY': 35.0,
    'BRL': 6.0,
    'MXN': 20.0,
  };

  static bool isSupported(String? code) {
    if (code == null || code.trim().isEmpty) return false;
    return _byCode.containsKey(code.trim().toUpperCase());
  }

  /// Normalizes a currency code to an uppercase ISO-4217 code, defaulting to `IDR`.
  static String normalizeCode(String? code) {
    if (code == null) return defaultCode;
    final upper = code.trim().toUpperCase();
    if (upper.isEmpty) return defaultCode;
    if (_byCode.containsKey(upper)) return upper;
    if (RegExp(r'^[A-Z]{3}$').hasMatch(upper)) return upper;
    return defaultCode;
  }

  /// Looks up [CurrencySpec] for [code]. Falls back cleanly for unknown 3-letter ISO codes.
  static CurrencySpec of(String? code) {
    final normalized = normalizeCode(code);
    final found = _byCode[normalized];
    if (found != null) return found;
    return CurrencySpec(
      code: normalized,
      name: normalized,
      symbol: normalized,
      decimalDigits: 2,
      spaceAfterSymbol: true,
    );
  }
}

/// Immutable FX rate table anchored to a USD pivot (`1 USD = X <currency>`).
///
/// Supports bundled offline defaults, locally cached market rates, and protected
/// per-currency manual overrides. Monetary inputs/outputs remain strict integer
/// minor units (`int`).
class FxRateTable {
  const FxRateTable({
    this.marketRatesPerUsd = const {},
    this.manualOverridesPerUsd = const {},
    this.lastSyncedAtMs,
  });

  static const FxRateTable bundled = FxRateTable();

  /// Cached public API rates (`currencyCode -> units per 1 USD`).
  final Map<String, double> marketRatesPerUsd;

  /// User-defined overrides (`currencyCode -> units per 1 USD`).
  /// Always take priority over [marketRatesPerUsd] and bundled defaults.
  final Map<String, double> manualOverridesPerUsd;

  /// UTC epoch ms of the last successful market rate refresh (null if offline baseline only).
  final int? lastSyncedAtMs;

  /// Returns true if [code] has an explicit user manual override.
  bool isManualOverride(String code) {
    final norm = CurrencyRegistry.normalizeCode(code);
    return manualOverridesPerUsd.containsKey(norm);
  }

  /// Effective units of [code] per 1 USD.
  double ratePerUsd(String code) {
    final norm = CurrencyRegistry.normalizeCode(code);
    if (norm == 'USD') return 1.0;
    final manual = manualOverridesPerUsd[norm];
    if (manual != null && manual > 0 && manual.isFinite) return manual;
    final market = marketRatesPerUsd[norm];
    if (market != null && market > 0 && market.isFinite) return market;
    return CurrencyRegistry.bundledRatesPerUsd[norm] ?? 1.0;
  }

  /// Market (non-overridden) units of [code] per 1 USD.
  double marketRatePerUsd(String code) {
    final norm = CurrencyRegistry.normalizeCode(code);
    if (norm == 'USD') return 1.0;
    final market = marketRatesPerUsd[norm];
    if (market != null && market > 0 && market.isFinite) return market;
    return CurrencyRegistry.bundledRatesPerUsd[norm] ?? 1.0;
  }

  /// Cross-rate: how many major units of [toCurrency] equal 1 major unit of [fromCurrency].
  double exchangeRate({
    required String fromCurrency,
    required String toCurrency,
  }) {
    final from = CurrencyRegistry.normalizeCode(fromCurrency);
    final to = CurrencyRegistry.normalizeCode(toCurrency);
    if (from == to) return 1.0;
    final fromPerUsd = ratePerUsd(from);
    final toPerUsd = ratePerUsd(to);
    if (fromPerUsd <= 0) return 1.0;
    return toPerUsd / fromPerUsd;
  }

  /// Converts an integer minor-unit amount from [fromCurrency] to [toCurrency],
  /// returning integer minor units of [toCurrency].
  int convertMinor({
    required int amountMinor,
    required String fromCurrency,
    required String toCurrency,
  }) {
    if (amountMinor == 0) return 0;
    final from = CurrencyRegistry.normalizeCode(fromCurrency);
    final to = CurrencyRegistry.normalizeCode(toCurrency);
    if (from == to) return amountMinor;

    final fromSpec = CurrencyRegistry.of(from);
    final toSpec = CurrencyRegistry.of(to);
    final rate = exchangeRate(fromCurrency: from, toCurrency: to);
    final majorFrom = amountMinor / fromSpec.minorFactor;
    final minorTo = majorFrom * rate * toSpec.minorFactor;
    final rounded = minorTo.round();
    if (rounded == 0 && amountMinor != 0) {
      return amountMinor > 0 ? 1 : -1;
    }
    return rounded;
  }

  /// Resolves the effective integer minor-unit amount of a transaction in [targetCurrency].
  ///
  /// Priority:
  /// 1. Exact original amount if `currency == targetCurrency`.
  /// 2. Exact `settledAmount` if `settledCurrency == targetCurrency` (actual bank/manual override).
  /// 3. Dynamic FX conversion via active local rates.
  int effectiveAmountIn({
    required int amountMinor,
    required String currency,
    required String targetCurrency,
    int? settledAmount,
    String? settledCurrency,
  }) {
    final normOrig = CurrencyRegistry.normalizeCode(currency);
    final normTarget = CurrencyRegistry.normalizeCode(targetCurrency);
    if (normOrig == normTarget) return amountMinor;
    if (settledAmount != null &&
        settledAmount > 0 &&
        settledCurrency != null &&
        CurrencyRegistry.normalizeCode(settledCurrency) == normTarget) {
      return amountMinor < 0 ? -settledAmount : settledAmount;
    }
    return convertMinor(
      amountMinor: amountMinor,
      fromCurrency: normOrig,
      toCurrency: normTarget,
    );
  }

  /// Whether displaying the transaction in [targetCurrency] represents an exact
  /// (non-estimated) value rather than a dynamic `≈` FX estimate.
  bool isExactIn({
    required String currency,
    required String targetCurrency,
    int? settledAmount,
    String? settledCurrency,
  }) {
    final normOrig = CurrencyRegistry.normalizeCode(currency);
    final normTarget = CurrencyRegistry.normalizeCode(targetCurrency);
    if (normOrig == normTarget) return true;
    return settledAmount != null &&
        settledAmount > 0 &&
        settledCurrency != null &&
        CurrencyRegistry.normalizeCode(settledCurrency) == normTarget;
  }

  /// Computes the updated [manualOverridesPerUsd] map when the user edits
  /// `1 [currency] = [rateInBase] [baseCurrency]`.
  Map<String, double> withManualRateInBase({
    required String currency,
    required String baseCurrency,
    required double rateInBase,
  }) {
    if (rateInBase <= 0 || !rateInBase.isFinite) {
      return Map<String, double>.from(manualOverridesPerUsd);
    }
    final normCurr = CurrencyRegistry.normalizeCode(currency);
    final normBase = CurrencyRegistry.normalizeCode(baseCurrency);
    final updated = Map<String, double>.from(manualOverridesPerUsd);
    if (normCurr == normBase) return updated;

    if (normCurr == 'USD') {
      // 1 USD = rateInBase <baseCurrency>
      updated[normBase] = rateInBase;
    } else if (normBase == 'USD') {
      // 1 <currency> = rateInBase USD -> 1 USD = (1 / rateInBase) <currency>
      updated[normCurr] = 1.0 / rateInBase;
    } else {
      // 1 <currency> = rateInBase <baseCurrency>
      // ratePerUsd(base) / ratePerUsd(curr) = rateInBase
      // -> ratePerUsd(curr) = ratePerUsd(base) / rateInBase
      updated[normCurr] = ratePerUsd(normBase) / rateInBase;
    }
    return updated;
  }

  /// Removes a manual override for [currency] (or [baseCurrency] if editing USD while base != USD).
  Map<String, double> withoutManualOverride({
    required String currency,
    required String baseCurrency,
  }) {
    final normCurr = CurrencyRegistry.normalizeCode(currency);
    final normBase = CurrencyRegistry.normalizeCode(baseCurrency);
    final updated = Map<String, double>.from(manualOverridesPerUsd);
    if (normCurr == 'USD' && normBase != 'USD') {
      updated.remove(normBase);
    } else {
      updated.remove(normCurr);
    }
    return updated;
  }

  /// Whether displaying/editing [currency] against [baseCurrency] uses a manual override.
  bool isPairManuallyOverridden({
    required String currency,
    required String baseCurrency,
  }) {
    final normCurr = CurrencyRegistry.normalizeCode(currency);
    final normBase = CurrencyRegistry.normalizeCode(baseCurrency);
    if (normCurr == 'USD' && normBase != 'USD') {
      return manualOverridesPerUsd.containsKey(normBase);
    }
    return manualOverridesPerUsd.containsKey(normCurr);
  }

  /// Encodes a rate map as compact JSON for `app_configs`.
  static String encodeRateMap(Map<String, double> rates) {
    final clean = <String, double>{};
    for (final entry in rates.entries) {
      final key = CurrencyRegistry.normalizeCode(entry.key);
      if (entry.value > 0 && entry.value.isFinite) {
        clean[key] = entry.value;
      }
    }
    return jsonEncode(clean);
  }

  /// Decodes a rate map stored in `app_configs`.
  static Map<String, double> decodeRateMap(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final result = <String, double>{};
      for (final entry in decoded.entries) {
        final key = entry.key.toString().trim().toUpperCase();
        final value = entry.value;
        if (value is num && value > 0 && value.isFinite) {
          result[key] = value.toDouble();
        }
      }
      return result;
    } catch (_) {
      return const {};
    }
  }
}

/// Stored monthly budget target paired with its currency so Base Currency
/// switches convert cleanly without losing the original user intent.
class BudgetConfig {
  const BudgetConfig({
    required this.amountMinor,
    required this.currency,
  });

  final int amountMinor;
  final String currency;

  bool get isConfigured => amountMinor > 0;

  int inCurrency(String targetCurrency, FxRateTable fxRates) {
    if (amountMinor <= 0) return 0;
    return fxRates.convertMinor(
      amountMinor: amountMinor,
      fromCurrency: currency,
      toCurrency: targetCurrency,
    );
  }
}
