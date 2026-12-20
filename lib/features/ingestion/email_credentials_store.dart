import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'email_models.dart';

/// Minimal key-value interface so credential persistence stays unit-testable.
abstract class SecureKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class FlutterSecureKeyValueStore implements SecureKeyValueStore {
  FlutterSecureKeyValueStore([FlutterSecureStorage? storage])
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: key);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) async {
    try {
      await _storage.delete(key: key);
    } catch (_) {
      // Safe no-op if key doesn't exist or test harness lacks secure storage.
    }
  }
}

class GmailOAuthCredentials {
  const GmailOAuthCredentials({
    required this.email,
    required this.clientId,
    this.clientSecret = '',
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAtMs,
  });

  final String email;
  final String clientId;
  final String clientSecret;
  final String accessToken;
  final String refreshToken;
  final int expiresAtMs;

  bool get isExpired =>
      DateTime.now().toUtc().millisecondsSinceEpoch >= (expiresAtMs - 60000);
}

class ImapCredentials {
  const ImapCredentials({
    required this.email,
    required this.password,
    required this.host,
    required this.port,
    required this.isSecure,
  });

  final String email;
  final String password;
  final String host;
  final int port;
  final bool isSecure;
}

/// Manages all OAuth tokens and IMAP secrets exclusively inside `flutter_secure_storage`
/// (AGENTS.md Section 2 & PRD Section 8).
class EmailCredentialsStore {
  EmailCredentialsStore([SecureKeyValueStore? store])
      : _store = store ?? FlutterSecureKeyValueStore();

  final SecureKeyValueStore _store;

  static const _kProvider = 'ting_email_provider';
  static const _kEmail = 'ting_email_address';
  static const _kGmailClientId = 'ting_gmail_client_id';
  static const _kGmailClientSecret = 'ting_gmail_client_secret';
  static const _kGmailAccessToken = 'ting_gmail_access_token';
  static const _kGmailRefreshToken = 'ting_gmail_refresh_token';
  static const _kGmailExpiresAt = 'ting_gmail_expires_at_ms';
  static const _kImapHost = 'ting_imap_host';
  static const _kImapPort = 'ting_imap_port';
  static const _kImapSecure = 'ting_imap_secure';
  static const _kImapPassword = 'ting_imap_password';

  /// Optional compile-time OAuth Client ID supplied locally via
  /// `--dart-define=GMAIL_CLIENT_ID=...` (never committed to Git).
  static const String compileTimeGmailClientId =
      String.fromEnvironment('GMAIL_CLIENT_ID');

  /// Optional compile-time OAuth Client Secret (Desktop clients only) supplied
  /// locally via `--dart-define=GMAIL_CLIENT_SECRET=...`.
  static const String compileTimeGmailClientSecret =
      String.fromEnvironment('GMAIL_CLIENT_SECRET');

  Future<EmailProviderType> readProvider() async {
    return EmailProviderType.fromKey(await _store.read(_kProvider));
  }

  Future<String> readEmailAddress() async {
    return (await _store.read(_kEmail))?.trim() ?? '';
  }

  Future<String> readSavedGmailClientId() async {
    final stored = (await _store.read(_kGmailClientId))?.trim() ?? '';
    if (stored.isNotEmpty) return stored;
    return compileTimeGmailClientId.trim();
  }

  Future<String> readSavedGmailClientSecret() async {
    final stored = (await _store.read(_kGmailClientSecret))?.trim() ?? '';
    if (stored.isNotEmpty) return stored;
    return compileTimeGmailClientSecret.trim();
  }

  Future<void> saveGmailClientId(String clientId) async {
    await _store.write(_kGmailClientId, clientId.trim());
  }

  Future<void> saveGmailCredentials(GmailOAuthCredentials creds) async {
    await _store.write(_kProvider, EmailProviderType.gmailOAuth.key);
    await _store.write(_kEmail, creds.email.trim());
    await _store.write(_kGmailClientId, creds.clientId.trim());
    final cleanSecret = creds.clientSecret.trim();
    if (cleanSecret.isNotEmpty) {
      await _store.write(_kGmailClientSecret, cleanSecret);
    } else {
      await _store.delete(_kGmailClientSecret);
    }
    await _store.write(_kGmailAccessToken, creds.accessToken);
    await _store.write(_kGmailRefreshToken, creds.refreshToken);
    await _store.write(_kGmailExpiresAt, '${creds.expiresAtMs}');
  }

  Future<GmailOAuthCredentials?> readGmailCredentials() async {
    final provider = await readProvider();
    if (provider != EmailProviderType.gmailOAuth) return null;
    final email = await readEmailAddress();
    final clientId = await readSavedGmailClientId();
    final clientSecret = await readSavedGmailClientSecret();
    final accessToken = await _store.read(_kGmailAccessToken) ?? '';
    final refreshToken = await _store.read(_kGmailRefreshToken) ?? '';
    final expiresAtMs =
        int.tryParse(await _store.read(_kGmailExpiresAt) ?? '') ?? 0;
    if (email.isEmpty || accessToken.isEmpty) return null;
    return GmailOAuthCredentials(
      email: email,
      clientId: clientId,
      clientSecret: clientSecret,
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresAtMs: expiresAtMs,
    );
  }

  Future<void> saveImapCredentials(ImapCredentials creds) async {
    await _store.write(_kProvider, EmailProviderType.imap.key);
    await _store.write(_kEmail, creds.email.trim());
    await _store.write(_kImapHost, creds.host.trim());
    await _store.write(_kImapPort, '${creds.port}');
    await _store.write(_kImapSecure, creds.isSecure ? '1' : '0');
    await _store.write(_kImapPassword, creds.password);
  }

  Future<ImapCredentials?> readImapCredentials() async {
    final provider = await readProvider();
    if (provider != EmailProviderType.imap) return null;
    final email = await readEmailAddress();
    final host = (await _store.read(_kImapHost))?.trim() ?? '';
    final port = int.tryParse(await _store.read(_kImapPort) ?? '') ?? 993;
    final isSecure = (await _store.read(_kImapSecure)) != '0';
    final password = await _store.read(_kImapPassword) ?? '';
    if (email.isEmpty || host.isEmpty || password.isEmpty) return null;
    return ImapCredentials(
      email: email,
      password: password,
      host: host,
      port: port,
      isSecure: isSecure,
    );
  }

  Future<void> clearAll() async {
    for (final key in const [
      _kProvider,
      _kEmail,
      _kGmailClientSecret,
      _kGmailAccessToken,
      _kGmailRefreshToken,
      _kGmailExpiresAt,
      _kImapHost,
      _kImapPort,
      _kImapSecure,
      _kImapPassword,
    ]) {
      await _store.delete(key);
    }
  }
}
