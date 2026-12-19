/// Curated Indonesian bank and e-wallet catalog for Android Notification Capture.
/// Package IDs are kept internal to the native bridge; UI displays clean names & badges only.
class CuratedNotifApp {
  const CuratedNotifApp({
    required this.id,
    required this.badge,
    required this.displayName,
    required this.sourceApp,
    required this.packageIds,
  });

  final String id;
  final String badge;
  final String displayName;
  final String sourceApp;
  final List<String> packageIds;
}

/// Custom user-added Android app selected from the device's installed app list.
class CustomNotifApp {
  const CustomNotifApp({
    required this.packageName,
    required this.appName,
  });

  final String packageName;
  final String appName;

  String get badge {
    final cleaned = appName.trim();
    if (cleaned.isEmpty) return 'AP';
    final words = cleaned.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.length >= 2) {
      return '${words[0][0]}${words[1][0]}'.toUpperCase();
    }
    return cleaned.substring(0, cleaned.length >= 2 ? 2 : 1).toUpperCase();
  }

  Map<String, dynamic> toJson() => {
        'packageName': packageName,
        'appName': appName,
      };

  factory CustomNotifApp.fromJson(Map<String, dynamic> json) {
    return CustomNotifApp(
      packageName: (json['packageName'] as String? ?? '').trim(),
      appName: (json['appName'] as String? ?? '').trim(),
    );
  }
}

class AndroidNotifCatalog {
  const AndroidNotifCatalog._();

  /// Curated Indonesian banks, digital banks, and e-wallets (PRD Section 4.1).
  static const List<CuratedNotifApp> curatedApps = [
    CuratedNotifApp(
      id: 'bca',
      badge: 'BCA',
      displayName: 'myBCA / BCA mobile',
      sourceApp: 'BCA',
      packageIds: ['com.bca.mybca.omni.android', 'com.bca'],
    ),
    CuratedNotifApp(
      id: 'blu',
      badge: 'blu',
      displayName: 'blu by BCA Digital',
      sourceApp: 'blu',
      packageIds: ['com.bcadigital.blu'],
    ),
    CuratedNotifApp(
      id: 'jago',
      badge: 'JG',
      displayName: 'Bank Jago',
      sourceApp: 'Bank Jago',
      packageIds: ['com.jago.digitalBanking'],
    ),
    CuratedNotifApp(
      id: 'seabank',
      badge: 'SB',
      displayName: 'SeaBank',
      sourceApp: 'SeaBank',
      packageIds: ['id.co.bankbkemobile.digitalbank'],
    ),
    CuratedNotifApp(
      id: 'jenius',
      badge: 'JN',
      displayName: 'Jenius',
      sourceApp: 'Jenius',
      packageIds: ['com.btpn.dc'],
    ),
    CuratedNotifApp(
      id: 'mandiri',
      badge: 'LM',
      displayName: "Livin' by Mandiri",
      sourceApp: 'Mandiri',
      packageIds: ['id.bmri.livin'],
    ),
    CuratedNotifApp(
      id: 'bri',
      badge: 'BRI',
      displayName: 'BRImo',
      sourceApp: 'BRI',
      packageIds: ['id.co.bri.brimo'],
    ),
    CuratedNotifApp(
      id: 'bni',
      badge: 'BNI',
      displayName: 'wondr / BNI',
      sourceApp: 'BNI',
      packageIds: ['id.bni.wondr', 'src.com.bni'],
    ),
    CuratedNotifApp(
      id: 'gopay',
      badge: 'GP',
      displayName: 'GoPay',
      sourceApp: 'GoPay',
      packageIds: ['com.gojek.gopay', 'com.gojek.app'],
    ),
    CuratedNotifApp(
      id: 'ovo',
      badge: 'OVO',
      displayName: 'OVO',
      sourceApp: 'OVO',
      packageIds: ['ovo.id'],
    ),
    CuratedNotifApp(
      id: 'dana',
      badge: 'DN',
      displayName: 'DANA',
      sourceApp: 'DANA',
      packageIds: ['id.dana'],
    ),
    CuratedNotifApp(
      id: 'shopeepay',
      badge: 'SP',
      displayName: 'ShopeePay',
      sourceApp: 'ShopeePay',
      packageIds: ['com.shopeepay.id', 'com.shopee.id'],
    ),
  ];

  static Set<String> get defaultAllowedPackages => {
        for (final app in curatedApps) ...app.packageIds,
      };

  static bool isCuratedPackage(String packageName) {
    return defaultAllowedPackages.contains(packageName);
  }

  /// Resolves an Android package ID into Ting's normalized `sourceApp` label.
  static String resolveSourceApp(
    String packageName, {
    List<CustomNotifApp> customApps = const [],
  }) {
    for (final app in curatedApps) {
      if (app.packageIds.contains(packageName)) {
        return app.sourceApp;
      }
    }
    for (final custom in customApps) {
      if (custom.packageName == packageName && custom.appName.isNotEmpty) {
        return custom.appName;
      }
    }
    return 'Unknown';
  }
}
