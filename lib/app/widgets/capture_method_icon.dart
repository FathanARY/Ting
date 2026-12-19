import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/domain_enums.dart';

/// Quiet monochrome capture-method micro-icon per docs/DESIGN.md.
/// Returns `null` for Manual entries so manual rows stay clean.
IconData? captureMethodMicroIcon(CaptureMethod method) {
  switch (method) {
    case CaptureMethod.androidNotif:
      return LucideIcons.zap;
    case CaptureMethod.email:
      return LucideIcons.mail;
    case CaptureMethod.ocrShare:
      return LucideIcons.scanLine;
    case CaptureMethod.iosShortcut:
      return LucideIcons.sparkles;
    case CaptureMethod.statementImport:
      return LucideIcons.fileSpreadsheet;
    case CaptureMethod.manual:
      return null;
  }
}

/// Clean human-readable source + channel subtitle for Transaction Detail.
String captureMethodDisplaySubtitle(String sourceApp, CaptureMethod method) {
  switch (method) {
    case CaptureMethod.androidNotif:
      return '$sourceApp Notification';
    case CaptureMethod.email:
      return '$sourceApp Email';
    case CaptureMethod.ocrShare:
      return 'Receipt Scan';
    case CaptureMethod.iosShortcut:
      return '$sourceApp Shortcut';
    case CaptureMethod.statementImport:
      return '$sourceApp Statement';
    case CaptureMethod.manual:
      return sourceApp == 'Cash' ? 'Cash · Manual' : '$sourceApp · Manual';
  }
}

/// Curated list of Indonesian sources for manual Quick Entry & Detail pickers.
const List<String> kIndonesianSources = [
  'Cash',
  'BCA',
  'blu',
  'Bank Jago',
  'SeaBank',
  'Jenius',
  'GoPay',
  'OVO',
  'DANA',
  'ShopeePay',
  'Mandiri',
  'BRI',
  'BNI',
  'QRIS',
];
