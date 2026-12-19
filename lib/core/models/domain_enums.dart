// Pure-Dart domain enums for Ting.
// Zero Flutter or database imports so `lib/core/parser/` stays 100% pure Dart.

enum TransactionType {
  expense('expense'),
  income('income');

  const TransactionType(this.dbValue);
  final String dbValue;

  static TransactionType fromDb(String value) {
    return values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => TransactionType.expense,
    );
  }
}

enum CaptureMethod {
  androidNotif('android_notif', 'Notification'),
  email('email', 'Email'),
  ocrShare('ocr_share', 'Receipt Scan'),
  iosShortcut('ios_shortcut', 'Shortcut'),
  statementImport('statement_import', 'Import'),
  manual('manual', 'Manual');

  const CaptureMethod(this.dbValue, this.label);
  final String dbValue;
  final String label;

  bool get isAutomated => this != CaptureMethod.manual;

  static CaptureMethod fromDb(String value) {
    return values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => CaptureMethod.manual,
    );
  }
}

enum RawLogStatus {
  pending('pending', 'Pending'),
  parsed('parsed', 'Parsed'),
  failed('failed', 'Failed'),
  ignored('ignored', 'Ignored'),
  duplicate('duplicate', 'Duplicate');

  const RawLogStatus(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static RawLogStatus fromDb(String value) {
    return values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => RawLogStatus.failed,
    );
  }
}

enum BillingCycle {
  weekly('weekly', 'Weekly'),
  monthly('monthly', 'Monthly'),
  yearly('yearly', 'Yearly');

  const BillingCycle(this.dbValue, this.label);
  final String dbValue;
  final String label;

  static BillingCycle fromDb(String value) {
    return values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => BillingCycle.monthly,
    );
  }
}
