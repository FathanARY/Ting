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
    this.isUserEdited = false,
  });

  final String id;
  final String title;
  final String subtitle;
  final List<String> patterns;
  final bool enabled;
  final bool isCustom;
  final bool isUserEdited;

  /// Human-readable full pattern list so no hidden addresses/domains exist in UI.
  String get displayPatterns =>
      patterns.isNotEmpty ? patterns.join(', ') : subtitle;

  EmailSenderGroup copyWith({
    bool? enabled,
    String? title,
    String? subtitle,
    List<String>? patterns,
    bool? isUserEdited,
  }) {
    return EmailSenderGroup(
      id: id,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      patterns: patterns ?? this.patterns,
      enabled: enabled ?? this.enabled,
      isCustom: isCustom,
      isUserEdited: isUserEdited ?? this.isUserEdited,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'subtitle': subtitle,
        'patterns': patterns,
        'enabled': enabled,
        'isCustom': isCustom,
        'isUserEdited': isUserEdited,
      };

  factory EmailSenderGroup.fromJson(Map<String, dynamic> json) {
    final rawPatterns = (json['patterns'] as List? ?? const [])
        .whereType<String>()
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toList();
    final rawSubtitle = (json['subtitle'] as String? ?? '').trim();
    return EmailSenderGroup(
      id: (json['id'] as String? ?? '').trim(),
      title: (json['title'] as String? ?? '').trim(),
      subtitle: rawSubtitle.isNotEmpty ? rawSubtitle : rawPatterns.join(', '),
      patterns: rawPatterns,
      enabled: json['enabled'] as bool? ?? true,
      isCustom: json['isCustom'] as bool? ?? false,
      isUserEdited: json['isUserEdited'] as bool? ?? false,
    );
  }
}

class EmailSenderCatalog {
  const EmailSenderCatalog._();

  /// Specific transactional/billing sender addresses per provider so broad
  /// root domains (e.g. `google.com`, `youtube.com`, `apple.com`) never leak
  /// Google Alerts, news digests, or marketing emails into the pipeline.
  static const List<EmailSenderGroup> defaults = [
    EmailSenderGroup(
      id: 'bca',
      title: 'BCA',
      subtitle:
          'bca@bca.co.id, noreply@bca.co.id, no-reply@bca.co.id, kartukreditbca@bca.co.id, estatement@klikbca.com',
      patterns: [
        'bca@bca.co.id',
        'noreply@bca.co.id',
        'no-reply@bca.co.id',
        'kartukreditbca@bca.co.id',
        'estatement@klikbca.com',
      ],
    ),
    EmailSenderGroup(
      id: 'blu',
      title: 'blu by BCA Digital',
      subtitle:
          'blu@bcadigital.co.id, no-reply@bcadigital.co.id, noreply@bcadigital.co.id, haloblu@bcadigital.co.id',
      patterns: [
        'blu@bcadigital.co.id',
        'no-reply@bcadigital.co.id',
        'noreply@bcadigital.co.id',
        'haloblu@bcadigital.co.id',
      ],
    ),
    EmailSenderGroup(
      id: 'mandiri',
      title: 'Bank Mandiri',
      subtitle:
          'mandiri@bankmandiri.co.id, noreply@bankmandiri.co.id, no-reply@bankmandiri.co.id, livin@bankmandiri.co.id, mandiricare@bankmandiri.co.id',
      patterns: [
        'mandiri@bankmandiri.co.id',
        'noreply@bankmandiri.co.id',
        'no-reply@bankmandiri.co.id',
        'livin@bankmandiri.co.id',
        'mandiricare@bankmandiri.co.id',
      ],
    ),
    EmailSenderGroup(
      id: 'jago',
      title: 'Bank Jago',
      subtitle:
          'tanya@jago.com, noreply@jago.com, no-reply@jago.com, notifikasi@jago.com, notification@jago.com, no-reply@mail.jago.com',
      patterns: [
        'tanya@jago.com',
        'noreply@jago.com',
        'no-reply@jago.com',
        'notifikasi@jago.com',
        'notification@jago.com',
        'no-reply@mail.jago.com',
      ],
    ),
    EmailSenderGroup(
      id: 'digital_banks',
      title: 'SeaBank & Jenius',
      subtitle:
          'cs@seabank.co.id, no-reply@seabank.co.id, noreply@seabank.co.id, jenius-help@btpn.com, no-reply@jenius.com, noreply@jenius.com, jenius@btpn.com',
      patterns: [
        'cs@seabank.co.id',
        'no-reply@seabank.co.id',
        'noreply@seabank.co.id',
        'jenius-help@btpn.com',
        'no-reply@jenius.com',
        'noreply@jenius.com',
        'jenius@btpn.com',
      ],
    ),
    EmailSenderGroup(
      id: 'gopay_grab',
      title: 'GoPay & Grab',
      subtitle:
          'no-reply@gojek.com, noreply@gojek.com, no-reply@gopay.co.id, no-reply@grab.com, noreply@grab.com',
      patterns: [
        'no-reply@gojek.com',
        'noreply@gojek.com',
        'no-reply@gopay.co.id',
        'no-reply@grab.com',
        'noreply@grab.com',
      ],
    ),
    EmailSenderGroup(
      id: 'ewallet_ecom',
      title: 'OVO, DANA & E-Commerce',
      subtitle:
          'no-reply@ovo.id, noreply@ovo.id, no-reply@dana.id, noreply@dana.id, noreply@tokopedia.com, no-reply@tokopedia.com, info@shopee.co.id, no-reply@shopee.co.id, noreply@shopee.co.id',
      patterns: [
        'no-reply@ovo.id',
        'noreply@ovo.id',
        'no-reply@dana.id',
        'noreply@dana.id',
        'noreply@tokopedia.com',
        'no-reply@tokopedia.com',
        'info@shopee.co.id',
        'no-reply@shopee.co.id',
        'noreply@shopee.co.id',
      ],
    ),
    EmailSenderGroup(
      id: 'subscriptions',
      title: 'Subscriptions',
      subtitle:
          'no_reply@email.apple.com, googleplay-noreply@google.com, payments-noreply@google.com, info@account.netflix.com, info@mailer.netflix.com, no-reply@spotify.com, noreply@spotify.com, noreply@tm.openai.com, receipts@openai.com, invoice+statements@mail.anthropic.com',
      patterns: [
        'no_reply@email.apple.com',
        'googleplay-noreply@google.com',
        'payments-noreply@google.com',
        'info@account.netflix.com',
        'info@mailer.netflix.com',
        'no-reply@spotify.com',
        'noreply@spotify.com',
        'noreply@tm.openai.com',
        'receipts@openai.com',
        'invoice+statements@mail.anthropic.com',
      ],
    ),
  ];

  /// Parses comma/newline/semicolon-separated sender addresses or domains into
  /// a deduplicated lowercase list.
  static List<String> normalizePatterns(Iterable<String> rawItems) {
    final seen = <String>{};
    final out = <String>[];
    for (final raw in rawItems) {
      for (final token in raw.split(RegExp(r'[\n,;]+'))) {
        final clean = token.trim().toLowerCase();
        if (clean.isNotEmpty && seen.add(clean)) {
          out.add(clean);
        }
      }
    }
    return out;
  }

  /// Decodes persisted sender groups and auto-upgrades unmodified built-in
  /// groups to the tightened default addresses while preserving each group's
  /// `enabled` state and any user-edited or custom senders.
  static ({List<EmailSenderGroup> groups, bool migrated}) decodeWithMigration(
    String? rawJson,
  ) {
    if (rawJson == null || rawJson.trim().isEmpty) {
      return (groups: defaults, migrated: false);
    }
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is List) {
        final parsed = decoded
            .whereType<Map<String, dynamic>>()
            .map(EmailSenderGroup.fromJson)
            .where((g) => g.id.isNotEmpty && g.patterns.isNotEmpty)
            .toList();
        if (parsed.isNotEmpty) {
          return _upgradeBuiltIns(parsed);
        }
      }
    } catch (_) {
      return (groups: defaults, migrated: false);
    }
    return (groups: defaults, migrated: false);
  }

  static List<EmailSenderGroup> decode(String? rawJson) {
    return decodeWithMigration(rawJson).groups;
  }

  static ({List<EmailSenderGroup> groups, bool migrated}) _upgradeBuiltIns(
    List<EmailSenderGroup> saved,
  ) {
    final defaultsById = {for (final d in defaults) d.id: d};
    var migrated = false;
    final upgraded = <EmailSenderGroup>[];

    for (final group in saved) {
      final def = defaultsById[group.id];
      if (def != null && !group.isCustom && !group.isUserEdited) {
        final patternsChanged = !_listEquals(group.patterns, def.patterns);
        final subtitleChanged = group.subtitle != def.subtitle;
        if (patternsChanged || subtitleChanged) {
          migrated = true;
          upgraded.add(
            group.copyWith(
              patterns: def.patterns,
              subtitle: def.subtitle,
            ),
          );
          continue;
        }
      }
      upgraded.add(group);
    }

    final existingIds = {for (final g in upgraded) g.id};
    for (final def in defaults) {
      if (!existingIds.contains(def.id)) {
        migrated = true;
        upgraded.add(def);
      }
    }

    return (groups: upgraded, migrated: migrated);
  }

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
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
