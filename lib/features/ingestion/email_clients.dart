import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:enough_mail/enough_mail.dart';
import 'package:flutter/services.dart';

import '../../core/parser/email_html_cleaner.dart';
import 'email_credentials_store.dart';
import 'email_models.dart';

/// Abstract fetcher interface implemented by Gmail REST API and IMAP clients,
/// and mocked cleanly in unit tests.
abstract class EmailFetcherClient {
  Future<List<FetchedEmailMessage>> fetchMessages({
    required DateTime since,
    required Set<String> allowedSenders,
  });
}

/// Gmail OAuth 2.0 PKCE (`gmail.readonly`) + Gmail REST API v1 client using
/// `dart:io` `HttpClient` (no cloud proxy, no committed client secrets).
class GmailRestClient implements EmailFetcherClient {
  GmailRestClient({
    required this.credentialsStore,
    HttpClient? httpClient,
  }) : _http = httpClient ?? HttpClient();

  final EmailCredentialsStore credentialsStore;
  final HttpClient _http;

  static const _platformChannel = MethodChannel('com.ting.app/platform');
  static const _gmailScope =
      'https://www.googleapis.com/auth/gmail.readonly email';
  static const _authEndpoint = 'https://accounts.google.com/o/oauth2/v2/auth';
  static const _tokenEndpoint = 'https://oauth2.googleapis.com/token';
  static const _gmailBase = 'https://gmail.googleapis.com/gmail/v1/users/me';

  /// Executes RFC 8252 loopback OAuth 2.0 + PKCE (`S256`) sign-in using the
  /// user's local Google Cloud OAuth Client ID and persists tokens in
  /// `flutter_secure_storage`.
  Future<GmailOAuthCredentials> signInWithPkce({
    required String clientId,
    Duration timeout = const Duration(minutes: 3),
  }) async {
    final trimmedClientId = clientId.trim();
    if (trimmedClientId.isEmpty) {
      throw StateError('Google OAuth Client ID is required');
    }

    final verifier = _generateCodeVerifier();
    final challenge = _base64UrlNoPad(sha256.convert(utf8.encode(verifier)).bytes);
    final state = _generateCodeVerifier(length: 24);

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final redirectUri = 'http://127.0.0.1:${server.port}/callback';

    try {
      final authUri = Uri.parse(_authEndpoint).replace(
        queryParameters: {
          'client_id': trimmedClientId,
          'redirect_uri': redirectUri,
          'response_type': 'code',
          'scope': _gmailScope,
          'code_challenge': challenge,
          'code_challenge_method': 'S256',
          'access_type': 'offline',
          'prompt': 'consent',
          'state': state,
        },
      );

      await _platformChannel.invokeMethod<bool>('openExternalUrl', {
        'url': authUri.toString(),
      });

      final callbackRequest = await server.first.timeout(timeout);
      final params = callbackRequest.uri.queryParameters;
      final returnedState = params['state'];
      final code = params['code'];
      final error = params['error'];

      callbackRequest.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.html
        ..write(
          '<!doctype html><html><body style="font-family:sans-serif;background:#0B0D0F;color:#F4F6F8;padding:32px;text-align:center;">'
          '<h2>${error == null ? 'Connected to Ting' : 'Sign-in cancelled'}</h2>'
          '<p>You can close this tab and return to Ting.</p></body></html>',
        );
      await callbackRequest.response.close();

      if (error != null) {
        throw StateError('Google sign-in denied ($error)');
      }
      if (code == null || code.isEmpty || returnedState != state) {
        throw StateError('Invalid OAuth callback response');
      }

      final tokenJson = await _postForm(_tokenEndpoint, {
        'client_id': trimmedClientId,
        'code': code,
        'code_verifier': verifier,
        'grant_type': 'authorization_code',
        'redirect_uri': redirectUri,
      });

      final accessToken = tokenJson['access_token'] as String? ?? '';
      final refreshToken = tokenJson['refresh_token'] as String? ?? '';
      final expiresIn = (tokenJson['expires_in'] as num?)?.toInt() ?? 3600;
      if (accessToken.isEmpty) {
        throw StateError('Failed to obtain Gmail access token');
      }

      final profile = await _getJson('$_gmailBase/profile', accessToken);
      final emailAddress = (profile['emailAddress'] as String? ?? '').trim();
      if (emailAddress.isEmpty) {
        throw StateError('Unable to read Gmail profile address');
      }

      final creds = GmailOAuthCredentials(
        email: emailAddress,
        clientId: trimmedClientId,
        accessToken: accessToken,
        refreshToken: refreshToken,
        expiresAtMs: DateTime.now().toUtc().millisecondsSinceEpoch +
            (expiresIn * 1000),
      );
      await credentialsStore.saveGmailCredentials(creds);
      return creds;
    } finally {
      await server.close(force: true);
    }
  }

  Future<GmailOAuthCredentials> _ensureFreshCredentials() async {
    final current = await credentialsStore.readGmailCredentials();
    if (current == null) {
      throw StateError('Gmail account is not connected');
    }
    if (!current.isExpired) return current;
    if (current.refreshToken.isEmpty || current.clientId.isEmpty) {
      throw StateError('Gmail session expired — reconnect in Email Auto-Sync');
    }

    final refreshed = await _postForm(_tokenEndpoint, {
      'client_id': current.clientId,
      'refresh_token': current.refreshToken,
      'grant_type': 'refresh_token',
    });
    final newAccess = refreshed['access_token'] as String? ?? '';
    final expiresIn = (refreshed['expires_in'] as num?)?.toInt() ?? 3600;
    if (newAccess.isEmpty) {
      throw StateError('Failed to refresh Gmail token — reconnect account');
    }

    final updated = GmailOAuthCredentials(
      email: current.email,
      clientId: current.clientId,
      accessToken: newAccess,
      refreshToken: current.refreshToken,
      expiresAtMs:
          DateTime.now().toUtc().millisecondsSinceEpoch + (expiresIn * 1000),
    );
    await credentialsStore.saveGmailCredentials(updated);
    return updated;
  }

  @override
  Future<List<FetchedEmailMessage>> fetchMessages({
    required DateTime since,
    required Set<String> allowedSenders,
  }) async {
    if (allowedSenders.isEmpty) return const [];
    final creds = await _ensureFreshCredentials();
    final epochSec = since.toUtc().millisecondsSinceEpoch ~/ 1000;
    final senderQuery = allowedSenders.map((s) => 'from:$s').join(' OR ');
    final q = 'after:$epochSec ($senderQuery)';

    final listUri = Uri.parse('$_gmailBase/messages').replace(
      queryParameters: {
        'q': q,
        'maxResults': '50',
      },
    );
    final listJson = await _getJson(listUri.toString(), creds.accessToken);
    final rawIds = (listJson['messages'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((m) => m['id'] as String? ?? '')
        .where((id) => id.isNotEmpty)
        .toList();

    final messages = <FetchedEmailMessage>[];
    for (final id in rawIds) {
      final msgJson = await _getJson(
        '$_gmailBase/messages/$id?format=full',
        creds.accessToken,
      );
      final parsed = parseGmailMessageJson(msgJson);
      if (parsed == null) continue;
      if (!EmailHtmlCleaner.matchesSenderAllowlist(
        parsed.sender,
        allowedSenders,
      )) {
        continue;
      }
      messages.add(parsed);
    }
    return messages;
  }

  /// Pure-Dart parser for Gmail REST API `format=full` message JSON.
  static FetchedEmailMessage? parseGmailMessageJson(Map<String, dynamic> json) {
    final id = (json['id'] as String? ?? '').trim();
    if (id.isEmpty) return null;

    final payload = json['payload'] as Map<String, dynamic>? ?? const {};
    final headers = (payload['headers'] as List? ?? const [])
        .whereType<Map<String, dynamic>>();

    var sender = '';
    var subject = '';
    for (final h in headers) {
      final name = (h['name'] as String? ?? '').toLowerCase();
      final value = (h['value'] as String? ?? '').trim();
      if (name == 'from') sender = value;
      if (name == 'subject') subject = value;
    }

    final internalDateMs =
        int.tryParse(json['internalDate']?.toString() ?? '') ??
            DateTime.now().toUtc().millisecondsSinceEpoch;
    final receivedAt = DateTime.fromMillisecondsSinceEpoch(
      internalDateMs,
      isUtc: true,
    ).toLocal();

    final bodies = _extractMimeBodies(payload);
    return FetchedEmailMessage(
      externalRef: 'gmail:$id',
      sender: sender,
      subject: subject,
      receivedAt: receivedAt,
      plainBody: bodies.plain,
      htmlBody: bodies.html,
    );
  }

  static ({String? plain, String? html}) _extractMimeBodies(
    Map<String, dynamic> part,
  ) {
    final mimeType = (part['mimeType'] as String? ?? '').toLowerCase();
    final body = part['body'] as Map<String, dynamic>?;
    final data = body?['data'] as String?;

    String? plain;
    String? html;

    if (data != null && data.isNotEmpty) {
      final decoded = _decodeBase64Url(data);
      if (mimeType == 'text/plain') {
        plain = decoded;
      } else if (mimeType == 'text/html') {
        html = decoded;
      } else if (mimeType.isEmpty) {
        plain = decoded;
      }
    }

    final subParts = (part['parts'] as List? ?? const [])
        .whereType<Map<String, dynamic>>();
    for (final sub in subParts) {
      final nested = _extractMimeBodies(sub);
      plain ??= nested.plain;
      html ??= nested.html;
    }

    return (plain: plain, html: html);
  }

  static String _decodeBase64Url(String raw) {
    var normalized = raw.replaceAll('-', '+').replaceAll('_', '/');
    while (normalized.length % 4 != 0) {
      normalized += '=';
    }
    return utf8.decode(base64.decode(normalized), allowMalformed: true);
  }

  Future<Map<String, dynamic>> _getJson(String url, String accessToken) async {
    final req = await _http.getUrl(Uri.parse(url));
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $accessToken');
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final resp = await req.close();
    final body = await resp.transform(utf8.decoder).join();
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw HttpException('Gmail API error (${resp.statusCode})');
    }
    return jsonDecode(body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> _postForm(
    String url,
    Map<String, String> fields,
  ) async {
    final req = await _http.postUrl(Uri.parse(url));
    req.headers.contentType = ContentType(
      'application',
      'x-www-form-urlencoded',
      charset: 'utf-8',
    );
    final encoded = fields.entries
        .map(
          (e) =>
              '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
        )
        .join('&');
    req.write(encoded);
    final resp = await req.close();
    final body = await resp.transform(utf8.decoder).join();
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw HttpException('OAuth token request failed (${resp.statusCode})');
    }
    return jsonDecode(body) as Map<String, dynamic>;
  }

  static String _generateCodeVerifier({int length = 64}) {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final rng = Random.secure();
    return List.generate(length, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  static String _base64UrlNoPad(List<int> bytes) {
    return base64Url.encode(bytes).replaceAll('=', '');
  }
}

/// IMAP email fetcher built on locked `enough_mail` (PRD Section 4.2).
/// Fetches `ENVELOPE` headers first to strictly enforce the sender allowlist
/// before ever pulling `BODY.PEEK[]` (preserving unread status in user's inbox).
class ImapMailClient implements EmailFetcherClient {
  ImapMailClient({required this.credentials});

  final ImapCredentials credentials;

  /// Verifies IMAP login and INBOX access without altering inbox state.
  Future<void> testConnection() async {
    final client = ImapClient(isLogEnabled: false);
    try {
      await client.connectToServer(
        credentials.host,
        credentials.port,
        isSecure: credentials.isSecure,
      );
      await client.login(credentials.email, credentials.password);
      await client.selectInbox();
      await client.logout();
    } finally {
      if (client.isConnected) {
        await client.disconnect();
      }
    }
  }

  @override
  Future<List<FetchedEmailMessage>> fetchMessages({
    required DateTime since,
    required Set<String> allowedSenders,
  }) async {
    if (allowedSenders.isEmpty) return const [];

    final client = ImapClient(isLogEnabled: false);
    final results = <FetchedEmailMessage>[];

    try {
      await client.connectToServer(
        credentials.host,
        credentials.port,
        isSecure: credentials.isSecure,
      );
      await client.login(credentials.email, credentials.password);
      final inbox = await client.selectInbox();
      final uidValidity = inbox.uidValidity ?? 0;

      final criteria = 'SINCE ${formatImapDate(since)}';
      final search = await client.uidSearchMessages(searchCriteria: criteria);
      final matched = search.matchingSequence;
      if (matched == null || matched.isEmpty) {
        await client.logout();
        return const [];
      }

      // Limit single batch to newest 100 messages since cursor to keep sync brisk.
      final allUids = matched.toList();
      final slice = allUids.length > 100
          ? allUids.sublist(allUids.length - 100)
          : allUids;
      final envSeq = MessageSequence.fromIds(slice, isUid: true);
      final envelopes = await client.uidFetchMessages(envSeq, 'ENVELOPE');

      final allowedUids = <int>[];
      for (final msg in envelopes.messages) {
        final uid = msg.uid;
        if (uid == null) continue;
        final fromHeader = msg.fromEmail ?? msg.from?.firstOrNull?.email ?? '';
        if (EmailHtmlCleaner.matchesSenderAllowlist(fromHeader, allowedSenders)) {
          allowedUids.add(uid);
        }
      }

      if (allowedUids.isEmpty) {
        await client.logout();
        return const [];
      }

      final bodySeq = MessageSequence.fromIds(allowedUids, isUid: true);
      final fetched = await client.uidFetchMessages(bodySeq, 'BODY.PEEK[]');

      for (final msg in fetched.messages) {
        final uid = msg.uid;
        final sender = msg.fromEmail ?? msg.from?.firstOrNull?.email ?? '';
        if (!EmailHtmlCleaner.matchesSenderAllowlist(sender, allowedSenders)) {
          continue;
        }
        final subject = msg.decodeSubject() ?? '';
        final plainBody = msg.decodeTextPlainPart();
        final htmlBody = msg.decodeTextHtmlPart();
        final receivedAt = (msg.decodeDate() ?? DateTime.now()).toLocal();
        if (receivedAt.isBefore(since.subtract(const Duration(minutes: 5)))) {
          continue;
        }

        results.add(
          FetchedEmailMessage(
            externalRef: 'imap:$uidValidity:${uid ?? receivedAt.millisecondsSinceEpoch}',
            sender: sender,
            subject: subject,
            receivedAt: receivedAt,
            plainBody: plainBody,
            htmlBody: htmlBody,
          ),
        );
      }

      await client.logout();
    } finally {
      if (client.isConnected) {
        await client.disconnect();
      }
    }

    return results;
  }

  /// Formats a DateTime into RFC 3501 IMAP `SINCE` date string (`01-Dec-2026`).
  static String formatImapDate(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final local = date.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    return '$day-${months[local.month - 1]}-${local.year}';
  }
}
