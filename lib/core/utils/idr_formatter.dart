import 'money_formatter.dart';

/// Convenience IDR-specific wrapper over [MoneyFormatter].
///
/// Maintained for backwards compatibility with existing call sites and tests.
class IdrFormatter {
  const IdrFormatter._();

  static String formatNumber(int amount) =>
      MoneyFormatter.formatNumber(amount, 'IDR');

  static String format(int amount) => MoneyFormatter.format(amount, 'IDR');

  static String formatSigned(int amount, {required bool isExpense}) =>
      MoneyFormatter.formatSigned(amount, 'IDR', isExpense: isExpense);

  static String formatNet(int netAmount) =>
      MoneyFormatter.formatNet(netAmount, 'IDR');

  static String formatCompactAxis(int amount) =>
      MoneyFormatter.formatCompactAxis(amount, 'IDR');
}
