import 'dart:convert';

enum EmailProviderType {
  none('none'),
  gmailOAuth('gmail_oauth'),
  imap('imap');

  const EmailProviderType(this.key);
  final String key;

  static EmailProviderType fromKey(String? raw) {
    return EmailProviderType.values.firstWhere(
      (e) => e.key == raw,
      orElse: () => EmailProviderType.none,
    );
  }
}

/// Configurable sender group displayed in Email Auto-Sync (`ting-email-sync-clean.png`).
class EmailSenderGroup {
  const EmailSenderGroup({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.patterns,
    this.enabled = true,
    this.isCustom = false,
  });

  final String id;
  final String title;
  final String subtitle;
  final List<String> patterns;
  final bool enabled;
  final bool isCustom;

  EmailSenderGroup copyWith({
    bool? enabled,
    String? title,
    String? subtitle,
    List<String>? patterns,
  }) {
    return EmailSenderGroup(
      id: id,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      patterns: patterns ?? this.patterns,
      enabled: enabled ?? this.enabled,
      isCustom: isCustom,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'subtitle': subtitle,
        'patterns': patterns,
        'enabled': enabled,
        'isCustom': isCustom,
      };

  factory EmailSenderGroup.fromJson(Map<String, dynamic> json) {
    final rawPatterns = (json['patterns'] as List? ?? const [])
        .whereType<String>()
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    return EmailSenderGroup(
      id: (json['id'] as String? ?? '').trim(),
      title: (json['title'] as String? ?? '').trim(),
      subtitle: (json['subtitle'] as String? ?? '').trim(),
      patterns: rawPatterns,
      enabled: json['enabled'] as bool? ?? true,
      isCustom: json['isCustom'] as bool? ?? false,
    );
  }
}

class EmailSenderCatalog {
  const EmailSenderCatalog._();

  static const List<EmailSenderGroup> defaults = [
    EmailSenderGroup(
      id: 'bca',
      title: 'BCA',
      subtitle: 'bca@bca.co.id',
      patterns: ['bca@bca.co.id', 'noreply@bca.co.id', 'bca.co.id', 'klikbca.com'],
    ),
    EmailSenderGroup(
      id: 'blu',
      title: 'blu by BCA Digital',
      subtitle: 'blu@bcadigital.co.id',
      patterns: ['bcadigital.co.id'],
    ),
    EmailSenderGroup(
      id: 'mandiri',
      title: 'Bank Mandiri',
      subtitle: 'mandiri@bankmandiri.co.id',
      patterns: ['bankmandiri.co.id'],
    ),
    EmailSenderGroup(
      id: 'jago',
      title: 'Bank Jago',
      subtitle: 'tanya@jago.com',
      patterns: ['tanya@jago.com', 'jago.com'],
    ),
    EmailSenderGroup(
      id: 'digital_banks',
      title: 'SeaBank & Jenius',
      subtitle: 'seabank.co.id, jenius.com',
      patterns: ['seabank.co.id', 'jenius.com', 'btpn.com'],
    ),
    EmailSenderGroup(
      id: 'gopay_grab',
      title: 'GoPay & Grab',
      subtitle: 'no-reply@gojek.com, grab.com',
      patterns: ['no-reply@gojek.com', 'gojek.com', 'grab.com'],
    ),
    EmailSenderGroup(
      id: 'ewallet_ecom',
      title: 'OVO, DANA & E-Commerce',
      subtitle: 'tokopedia.com, shopee.co.id',
      patterns: ['ovo.id', 'dana.id', 'tokopedia.com', 'shopee.co.id'],
    ),
    EmailSenderGroup(
      id: 'subscriptions',
      title: 'Subscriptions',
      subtitle: 'apple.com, netflix.com, spotify.com',
      patterns: [
        'apple.com',
        'netflix.com',
        'spotify.com',
        'youtube.com',
        'google.com',
        'openai.com',
        'anthropic.com',
      ],
    ),
  ];

  static List<EmailSenderGroup> decode(String? rawJson) {
    if (rawJson == null || rawJson.trim().isEmpty) {
      return defaults;
    }
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is List) {
        final parsed = decoded
            .whereType<Map<String, dynamic>>()
            .map(EmailSenderGroup.fromJson)
            .where((g) => g.id.isNotEmpty && g.patterns.isNotEmpty)
            .toList();
        if (parsed.isNotEmpty) return parsed;
      }
    } catch (_) {
      return defaults;
    }
    return defaults;
  }

  static String encode(List<EmailSenderGroup> groups) {
    return jsonEncode(groups.map((g) => g.toJson()).toList());
  }

  static Set<String> activePatterns(List<EmailSenderGroup> groups) {
    return {
      for (final g in groups)
        if (g.enabled) ...g.patterns.map((p) => p.toLowerCase()),
    };
  }
}

class ImapServerPreset {
  const ImapServerPreset({
    required this.label,
    required this.host,
    required this.port,
    required this.isSecure,
    required this.hint,
  });

  final String label;
  final String host;
  final int port;
  final bool isSecure;
  final String hint;

  static const List<ImapServerPreset> presets = [
    ImapServerPreset(
      label: 'Gmail',
      host: 'imap.gmail.com',
      port: 993,
      isSecure: true,
      hint: 'Use a 16-character Google App Password',
    ),
    ImapServerPreset(
      label: 'iCloud',
      host: 'imap.mail.me.com',
      port: 993,
      isSecure: true,
      hint: 'Use an Apple app-specific password',
    ),
    ImapServerPreset(
      label: 'Outlook',
      host: 'outlook.office365.com',
      port: 993,
      isSecure: true,
      hint: 'Use your Outlook / Microsoft app password',
    ),
    ImapServerPreset(
      label: 'Yahoo',
      host: 'imap.mail.yahoo.com',
      port: 993,
      isSecure: true,
      hint: 'Use a Yahoo Mail app password',
    ),
    ImapServerPreset(
      label: 'Custom',
      host: '',
      port: 993,
      isSecure: true,
      hint: 'Enter your provider IMAP host and password',
    ),
  ];
}

class EmailAccountState {
  const EmailAccountState({
    this.provider = EmailProviderType.none,
    this.emailAddress = '',
    this.imapHost = '',
    this.lastSyncAtMs,
    this.lastSyncError,
  });

  final EmailProviderType provider;
  final String emailAddress;
  final String imapHost;
  final int? lastSyncAtMs;
  final String? lastSyncError;

  bool get isConnected =>
      provider != EmailProviderType.none && emailAddress.isNotEmpty;

  String get connectedLabel => switch (provider) {
        EmailProviderType.gmailOAuth => 'Gmail Connected',
        EmailProviderType.imap => 'IMAP Connected',
        EmailProviderType.none => 'Not Connected',
      };
}

/// Raw email payload fetched from Gmail REST API or IMAP before entering `IngestionPipeline`.
class FetchedEmailMessage {
  const FetchedEmailMessage({
    required this.externalRef,
    required this.sender,
    required this.subject,
    required this.receivedAt,
    this.plainBody,
    this.htmlBody,
  });

  final String externalRef;
  final String sender;
  final String subject;
  final DateTime receivedAt;
  final String? plainBody;
  final String? htmlBody;
}

class EmailSyncSummary {
  const EmailSyncSummary({
    this.fetched = 0,
    this.parsed = 0,
    this.duplicates = 0,
    this.ignored = 0,
    this.failed = 0,
    this.skippedThrottled = false,
    this.errorMessage,
  });

  final int fetched;
  final int parsed;
  final int duplicates;
  final int ignored;
  final int failed;
  final bool skippedThrottled;
  final String? errorMessage;

  bool get hasError => errorMessage != null && errorMessage!.isNotEmpty;
}
