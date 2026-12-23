import 'dart:math' as math;

import '../models/currency.dart';

/// Pure-Dart multi-currency formatting and input parsing utilities.
///
/// All monetary values are integer minor units (`int`) scaled by each currency's
/// `CurrencySpec.decimalDigits` (`0` for IDR/JPY/KRW/VND; `2` for USD/SGD/EUR/etc.).
class MoneyFormatter {
  const MoneyFormatter._();

  /// Formats the numeric portion of [amountMinor] without currency symbol or sign.
  ///
  /// Examples:
  /// - `(4285000, 'IDR')` -> `'4.285.000'`
  /// - `(125050, 'USD')` -> `'1,250.50'`
  /// - `(2000, 'USD')` -> `'20.00'` (or `'20'` if [trimTrailingZeros] is true)
  /// - `(125050, 'EUR')` -> `'1.250,50'`
  /// - `(1500, 'JPY')` -> `'1,500'`
  static String formatNumber(
    int amountMinor,
    String currencyCode, {
    bool trimTrailingZeros = false,
  }) {
    final spec = CurrencyRegistry.of(currencyCode);
    final absVal = amountMinor.abs();
    if (!spec.hasDecimals) {
      return _groupThousands(absVal.toString(), spec.thousandsSeparator);
    }

    final factor = spec.minorFactor;
    final whole = absVal ~/ factor;
    final frac = absVal % factor;
    final wholeStr = _groupThousands(whole.toString(), spec.thousandsSeparator);
    if (trimTrailingZeros && frac == 0) {
      return wholeStr;
    }
    final fracStr = frac.toString().padLeft(spec.decimalDigits, '0');
    return '$wholeStr${spec.decimalSeparator}$fracStr';
  }

  /// Formats an amount with currency symbol (`Rp 1.250.000`, `-$20.00`, `S$15.50`).
  static String format(
    int amountMinor,
    String currencyCode, {
    bool trimTrailingZeros = false,
  }) {
    final spec = CurrencyRegistry.of(currencyCode);
    final sign = amountMinor < 0 ? '-' : '';
    final numStr = formatNumber(
      amountMinor,
      currencyCode,
      trimTrailingZeros: trimTrailingZeros,
    );
    return '$sign${spec.prefixWithSpacing}$numStr';
  }

  /// Formats an amount with explicit `+` / `-` sign before currency symbol.
  static String formatSigned(
    int amountMinor,
    String currencyCode, {
    required bool isExpense,
    bool trimTrailingZeros = false,
  }) {
    final spec = CurrencyRegistry.of(currencyCode);
    final numStr = formatNumber(
      amountMinor,
      currencyCode,
      trimTrailingZeros: trimTrailingZeros,
    );
    if (amountMinor == 0) {
      return '${spec.prefixWithSpacing}$numStr';
    }
    final sign = isExpense ? '-' : '+';
    return '$sign${spec.prefixWithSpacing}$numStr';
  }

  /// Formats a signed net value (`+Rp 50.000`, `-$12.50`, `$0.00`).
  static String formatNet(
    int netMinor,
    String currencyCode, {
    bool trimTrailingZeros = false,
  }) {
    final spec = CurrencyRegistry.of(currencyCode);
    final numStr = formatNumber(
      netMinor,
      currencyCode,
      trimTrailingZeros: trimTrailingZeros,
    );
    if (netMinor == 0) {
      return '${spec.prefixWithSpacing}$numStr';
    }
    final sign = netMinor > 0 ? '+' : '-';
    return '$sign${spec.prefixWithSpacing}$numStr';
  }

  /// Compact chart axis notation (`450 rb`, `1,2 jt` for IDR; `500`, `1.5K`, `1.2M` for others).
  /// Strictly for constrained chart axes; never use on hero totals or rows.
  static String formatCompactAxis(int amountMinor, String currencyCode) {
    final spec = CurrencyRegistry.of(currencyCode);
    final absMinor = amountMinor.abs();
    if (absMinor == 0) return '0';

    if (spec.compactStyle == CompactAxisStyle.indonesian) {
      final major = absMinor ~/ spec.minorFactor;
      if (major >= 1000000000) {
        final whole = major ~/ 1000000000;
        final tenths = (major % 1000000000) ~/ 100000000;
        return tenths == 0 ? '$whole M' : '$whole,$tenths M';
      }
      if (major >= 1000000) {
        final whole = major ~/ 1000000;
        final tenths = (major % 1000000) ~/ 100000;
        return tenths == 0 ? '$whole jt' : '$whole,$tenths jt';
      }
      if (major >= 1000) {
        final thousands = major ~/ 1000;
        return '$thousands rb';
      }
      return '$major';
    }

    // International compact axis (K / M / B)
    final major = absMinor ~/ spec.minorFactor;
    final remMinor = absMinor % spec.minorFactor;
    if (major >= 1000000000) {
      final whole = major ~/ 1000000000;
      final tenths = (major % 1000000000) ~/ 100000000;
      return tenths == 0 ? '${whole}B' : '$whole.${tenths}B';
    }
    if (major >= 1000000) {
      final whole = major ~/ 1000000;
      final tenths = (major % 1000000) ~/ 100000;
      return tenths == 0 ? '${whole}M' : '$whole.${tenths}M';
    }
    if (major >= 1000) {
      final whole = major ~/ 1000;
      final tenths = (major % 1000) ~/ 100;
      return tenths == 0 ? '${whole}K' : '$whole.${tenths}K';
    }
    if (spec.hasDecimals && major < 10 && remMinor > 0) {
      final tenths = (remMinor * 10) ~/ spec.minorFactor;
      if (tenths > 0) return '$major.$tenths';
    }
    return '$major';
  }

  /// Computes a clean, evenly divisible Y-axis ceiling (in minor units) for charts
  /// across any currency scale (from `$4.50` to `Rp 25.000.000` to `¥150,000`).
  static int computeNiceAxisMax(int maxMinor, String currencyCode) {
    final spec = CurrencyRegistry.of(currencyCode);
    if (maxMinor <= 0) {
      if (spec.code == 'IDR' || spec.code == 'VND') return 500000;
      if (spec.code == 'KRW') return 50000;
      if (spec.code == 'JPY') return 5000;
      return 100 * spec.minorFactor;
    }

    final targetMajor = (maxMinor / spec.minorFactor) * 1.15;
    if (targetMajor <= 0) return 10 * spec.minorFactor;

    final exponent = (math.log(targetMajor) / math.ln10).floor();
    final magnitude = math.pow(10, exponent).toDouble();
    final normalized = targetMajor / magnitude;

    double niceMultiplier;
    if (normalized <= 1.0) {
      niceMultiplier = 1.0;
    } else if (normalized <= 1.5) {
      niceMultiplier = 1.5;
    } else if (normalized <= 2.0) {
      niceMultiplier = 2.0;
    } else if (normalized <= 2.5) {
      niceMultiplier = 2.5;
    } else if (normalized <= 3.0) {
      niceMultiplier = 3.0;
    } else if (normalized <= 4.0) {
      niceMultiplier = 4.0;
    } else if (normalized <= 5.0) {
      niceMultiplier = 5.0;
    } else if (normalized <= 6.0) {
      niceMultiplier = 6.0;
    } else if (normalized <= 8.0) {
      niceMultiplier = 8.0;
    } else {
      niceMultiplier = 10.0;
    }

    final niceMajor = niceMultiplier * magnitude;
    final niceMinor = (niceMajor * spec.minorFactor).ceil();
    return math.max(niceMinor, maxMinor);
  }

  /// Formats a positive minor-unit amount for pre-filling plain text inputs
  /// (`50000` for IDR; `19.99` or `20` for USD).
  static String formatInputInitial(int amountMinor, String currencyCode) {
    if (amountMinor <= 0) return '';
    final spec = CurrencyRegistry.of(currencyCode);
    final absVal = amountMinor.abs();
    if (!spec.hasDecimals) return absVal.toString();
    final whole = absVal ~/ spec.minorFactor;
    final frac = absVal % spec.minorFactor;
    if (frac == 0) return whole.toString();
    return '$whole.${frac.toString().padLeft(spec.decimalDigits, '0')}';
  }

  /// Parses user-entered text into integer minor units of [currencyCode] without floating-point math.
  ///
  /// Handles both US (`1,250.50`) and European/Indonesian (`1.250,50`, `50.000`) inputs cleanly.
  static int? parseInputToMinor(String raw, String currencyCode) {
    final spec = CurrencyRegistry.of(currencyCode);
    var cleaned = raw.trim().replaceAll(RegExp(r'[^0-9.,]'), '');
    if (cleaned.isEmpty) return null;

    if (!spec.hasDecimals) {
      // Zero-decimal currency: if trailing .00 or ,00 exists, strip it; otherwise strip all separators.
      final trailingTwo = RegExp(r'^(.+)[.,](\d{2})$').firstMatch(cleaned);
      if (trailingTwo != null) {
        final head = trailingTwo.group(1)!;
        final tail = trailingTwo.group(2)!;
        if (tail == '00' || head.contains('.') || head.contains(',')) {
          cleaned = head;
        }
      }
      final digits = cleaned.replaceAll(RegExp(r'[^0-9]'), '');
      if (digits.isEmpty) return null;
      return int.tryParse(digits);
    }

    // Decimal currency (2 minor digits): identify decimal separator carefully.
    final lastDot = cleaned.lastIndexOf('.');
    final lastComma = cleaned.lastIndexOf(',');
    String wholeDigits;
    String fracDigits = '';

    if (lastDot != -1 && lastComma != -1) {
      // Both present: whichever appears last is the decimal separator.
      final decIdx = math.max(lastDot, lastComma);
      wholeDigits = cleaned.substring(0, decIdx).replaceAll(RegExp(r'[^0-9]'), '');
      fracDigits = cleaned.substring(decIdx + 1).replaceAll(RegExp(r'[^0-9]'), '');
    } else if (lastDot != -1 || lastComma != -1) {
      final sepIdx = lastDot != -1 ? lastDot : lastComma;
      final sepChar = cleaned[sepIdx];
      final sepCount = cleaned.split(sepChar).length - 1;
      final after = cleaned.substring(sepIdx + 1);
      if (sepCount == 1 && after.length <= spec.decimalDigits) {
        // Single separator followed by 1..2 digits -> decimal point (`19.99`, `19,5`, `20.00`).
        wholeDigits = cleaned.substring(0, sepIdx).replaceAll(RegExp(r'[^0-9]'), '');
        fracDigits = after.replaceAll(RegExp(r'[^0-9]'), '');
      } else {
        // Multiple separators or 3-digit grouping (`1,250` or `1.000.000`) -> thousands separator.
        wholeDigits = cleaned.replaceAll(RegExp(r'[^0-9]'), '');
      }
    } else {
      wholeDigits = cleaned.replaceAll(RegExp(r'[^0-9]'), '');
    }

    if (wholeDigits.isEmpty && fracDigits.isEmpty) return null;
    final whole = wholeDigits.isEmpty ? 0 : int.tryParse(wholeDigits);
    if (whole == null) return null;

    var paddedFrac = fracDigits;
    if (paddedFrac.length > spec.decimalDigits) {
      paddedFrac = paddedFrac.substring(0, spec.decimalDigits);
    } else {
      paddedFrac = paddedFrac.padRight(spec.decimalDigits, '0');
    }
    final frac = paddedFrac.isEmpty ? 0 : (int.tryParse(paddedFrac) ?? 0);
    return whole * spec.minorFactor + frac;
  }

  /// Formats a human-readable exchange rate string (e.g. `16,200`, `1.34`, `0.0085`).
  static String formatRate(double rate) {
    if (!rate.isFinite || rate <= 0) return '1';
    if (rate >= 1000) {
      return _groupThousands(rate.round().toString(), ',');
    }
    if (rate >= 10) {
      return _trimDecimalZeros(rate.toStringAsFixed(2));
    }
    if (rate >= 0.1) {
      return _trimDecimalZeros(rate.toStringAsFixed(4));
    }
    return _trimDecimalZeros(rate.toStringAsFixed(6));
  }

  /// Converts integer minor units into major double strictly for spreadsheet/export serialization.
  static double minorToMajorDouble(int amountMinor, String currencyCode) {
    final spec = CurrencyRegistry.of(currencyCode);
    return amountMinor / spec.minorFactor;
  }

  static String _groupThousands(String digits, String separator) {
    final buffer = StringBuffer();
    final len = digits.length;
    for (var i = 0; i < len; i++) {
      if (i > 0 && (len - i) % 3 == 0) {
        buffer.write(separator);
      }
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }

  static String _trimDecimalZeros(String raw) {
    if (!raw.contains('.')) return raw;
    var end = raw.length;
    while (end > 0 && raw[end - 1] == '0') {
      end--;
    }
    if (end > 0 && raw[end - 1] == '.') {
      end--;
    }
    return raw.substring(0, end);
  }
}
