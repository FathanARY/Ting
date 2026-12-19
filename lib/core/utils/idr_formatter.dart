/// Pure-Dart Indonesian Rupiah (IDR) formatting utilities.
///
/// All monetary values in Ting are strictly whole-integer Rupiah (`int`).
/// Never uses floating-point math for stored or displayed ledger amounts.
class IdrFormatter {
  const IdrFormatter._();

  /// Formats an integer Rupiah amount with dot thousand separators:
  /// `4285000` -> `4.285.000`.
  static String formatNumber(int amount) {
    final absVal = amount.abs();
    final digits = absVal.toString();
    final buffer = StringBuffer();
    final len = digits.length;
    for (var i = 0; i < len; i++) {
      if (i > 0 && (len - i) % 3 == 0) {
        buffer.write('.');
      }
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }

  /// Formats a positive/unsigned amount as `Rp 1.250.000`.
  static String format(int amount) {
    final prefix = amount < 0 ? '-Rp ' : 'Rp ';
    return '$prefix${formatNumber(amount)}';
  }

  /// Formats an amount with explicit `+Rp` / `-Rp` sign before `Rp`.
  static String formatSigned(int amount, {required bool isExpense}) {
    if (amount == 0) return 'Rp 0';
    final sign = isExpense ? '-' : '+';
    return '${sign}Rp ${formatNumber(amount)}';
  }

  /// Formats net cashflow (`+Rp ...` for positive, `-Rp ...` for negative, `Rp 0` for zero).
  static String formatNet(int netAmount) {
    if (netAmount == 0) return 'Rp 0';
    final sign = netAmount > 0 ? '+' : '-';
    return '${sign}Rp ${formatNumber(netAmount)}';
  }

  /// Compact IDR notation strictly for constrained chart axes (`500 rb`, `1 jt`, `1,2 jt`).
  /// Never use for hero totals or transaction rows.
  static String formatCompactAxis(int amount) {
    final absVal = amount.abs();
    if (absVal == 0) return '0';
    if (absVal >= 1000000) {
      final whole = absVal ~/ 1000000;
      final tenths = (absVal % 1000000) ~/ 100000;
      return tenths == 0 ? '$whole jt' : '$whole,$tenths jt';
    }
    if (absVal >= 1000) {
      final thousands = absVal ~/ 1000;
      return '$thousands rb';
    }
    return '$absVal';
  }
}
