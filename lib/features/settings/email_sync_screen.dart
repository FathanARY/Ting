import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/ting_colors.dart';
import '../../app/theme/ting_typography.dart';
import '../../app/widgets/ting_primitives.dart';
import '../ingestion/email_clients.dart';
import '../ingestion/email_credentials_store.dart';
import '../ingestion/email_ingestor.dart';
import '../ingestion/email_models.dart';

/// Email Auto-Sync setup & sender allowlist screen strictly matching
/// Stitch `ting-email-sync-clean.png`.
class EmailSyncScreen extends ConsumerStatefulWidget {
  const EmailSyncScreen({super.key});

  @override
  ConsumerState<EmailSyncScreen> createState() => _EmailSyncScreenState();
}

class _EmailSyncScreenState extends ConsumerState<EmailSyncScreen> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // Persist any automatic legacy built-in sender allowlist upgrade on open.
    Future.microtask(() {
      if (mounted) {
        ref.read(emailIngestorProvider).loadSenderGroups();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final account = ref.watch(emailAccountStateProvider).valueOrNull ??
        const EmailAccountState();
    final senderGroups = ref.watch(emailSenderGroupsStreamProvider).valueOrNull ??
        EmailSenderCatalog.defaults;
    final syncIntervalMinutes =
        ref.watch(emailSyncIntervalStreamProvider).valueOrNull ??
            EmailIngestor.defaultSyncIntervalMinutes;

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: Column(
          children: [
            // Top bar
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
              child: Row(
                children: [
                  TingCircleIconButton(
                    icon: LucideIcons.chevronLeft,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Text(
                      'Email Auto-Sync',
                      textAlign: TextAlign.center,
                      style: TingTypography.sectionTitle(c.textPrimary)
                          .copyWith(fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 38),
                ],
              ),
            ),

            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                children: [
                  if (account.isConnected)
                    _ConnectedCard(
                      account: account,
                      syncing: _busy,
                      onSyncNow: _syncNow,
                      onDisconnect: _confirmDisconnect,
                    )
                  else
                    _DisconnectedCard(
                      busy: _busy,
                      onConnectGmail: _openGmailConnectSheet,
                    ),
                  const SizedBox(height: 14),

                  // Other provider -> Use IMAP
                  TingCard(
                    radius: 16,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 15,
                    ),
                    onTap: _busy ? null : _openImapSheet,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Other provider',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TingTypography.body(c.textSecondary),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          'Use IMAP',
                          style: TingTypography.body(
                            c.textPrimary,
                            weight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          LucideIcons.chevronRight,
                          size: 16,
                          color: c.textSecondary,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Background sync interval picker
                  TingCard(
                    radius: 16,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 15,
                    ),
                    onTap: _busy
                        ? null
                        : () => _openSyncIntervalSheet(syncIntervalMinutes),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Sync Schedule',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TingTypography.body(c.textSecondary),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          EmailIngestor.formatSyncIntervalLabel(
                            syncIntervalMinutes,
                          ),
                          style: TingTypography.body(
                            c.textPrimary,
                            weight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          LucideIcons.chevronRight,
                          size: 16,
                          color: c.textSecondary,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // ALLOWED SENDERS header + Reset + Add
                  Row(
                    children: [
                      Text(
                        'ALLOWED SENDERS',
                        style: TingTypography.caption(
                          c.textMuted,
                          weight: FontWeight.w600,
                        ).copyWith(letterSpacing: 0.8, fontSize: 11),
                      ),
                      const Spacer(),
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: _confirmResetSenders,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          child: Text(
                            'Reset',
                            style: TingTypography.caption(
                              c.textMuted,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: _openAddSenderSheet,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          child: Text(
                            '+ Add',
                            style: TingTypography.caption(
                              c.textPrimary,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  TingCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (var i = 0; i < senderGroups.length; i++) ...[
                          if (i > 0) Divider(height: 1, color: c.borderSubtle),
                          _SenderGroupRow(
                            group: senderGroups[i],
                            onTap: () => _openEditSenderSheet(senderGroups[i]),
                            onToggle: (val) {
                              ref.read(emailIngestorProvider).toggleSenderGroup(
                                    senderGroups[i].id,
                                    enabled: val,
                                  );
                            },
                            onRemove: senderGroups[i].isCustom
                                ? () {
                                    ref
                                        .read(emailIngestorProvider)
                                        .removeCustomSender(senderGroups[i].id);
                                  }
                                : null,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openSyncIntervalSheet(int currentMinutes) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        final c = ctx.tingColors;
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const TingSheetHandle(),
                Text(
                  'Sync Schedule',
                  style: TingTypography.screenTitle(c.textPrimary)
                      .copyWith(fontSize: 18),
                ),
                const SizedBox(height: 12),
                TingCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (var i = 0;
                          i < EmailIngestor.supportedSyncIntervalsMinutes.length;
                          i++) ...[
                        if (i > 0) Divider(height: 1, color: c.borderSubtle),
                        Builder(
                          builder: (_) {
                            final mins = EmailIngestor
                                .supportedSyncIntervalsMinutes[i];
                            final selected = mins == currentMinutes;
                            return ListTile(
                              title: Text(
                                EmailIngestor.formatSyncIntervalLabel(mins),
                                style: TingTypography.body(
                                  c.textPrimary,
                                  weight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                              trailing: selected
                                  ? Icon(
                                      LucideIcons.check,
                                      size: 18,
                                      color: c.primary,
                                    )
                                  : null,
                              onTap: () async {
                                Navigator.of(ctx).pop();
                                await ref
                                    .read(emailIngestorProvider)
                                    .setSyncIntervalMinutes(mins);
                              },
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _syncNow() async {
    setState(() => _busy = true);
    try {
      final summary = await ref.read(emailIngestorProvider).syncNow();
      ref.invalidate(emailAccountStateProvider);
      if (!mounted) return;
      final message = summary.hasError
          ? summary.errorMessage!
          : summary.parsed > 0
              ? 'Synced ${summary.parsed} new ${summary.parsed == 1 ? 'transaction' : 'transactions'}'
              : 'Inbox up to date';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openGmailConnectSheet() async {
    final store = ref.read(emailCredentialsStoreProvider);
    final compileTimeId = EmailCredentialsStore.compileTimeGmailClientId.trim();
    if (compileTimeId.isNotEmpty) {
      await _runGmailConnect(
        compileTimeId,
        clientSecret: EmailCredentialsStore.compileTimeGmailClientSecret.trim(),
      );
      return;
    }

    final savedClientId = await store.readSavedGmailClientId();
    final savedClientSecret = await store.readSavedGmailClientSecret();
    if (!mounted) return;

    final isIos = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    var obscureSecret = true;
    String? inlineError;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => TingTextControllerHost(
        initialTexts: [savedClientId, savedClientSecret],
        builder: (ctx, controllers) {
          final idCtrl = controllers[0];
          final secretCtrl = controllers[1];
          return StatefulBuilder(
            builder: (ctx, setModalState) {
              final c = ctx.tingColors;
              return SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    0,
                    20,
                    MediaQuery.of(ctx).viewInsets.bottom + 24,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const TingSheetHandle(),
                      Text(
                        'Connect Gmail',
                        style: TingTypography.screenTitle(c.textPrimary)
                            .copyWith(fontSize: 18),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        isIos
                            ? 'Enter your Google iOS OAuth Client ID for read-only Gmail access, or use IMAP with a Google App Password.'
                            : 'Enter your Google Desktop OAuth Client ID & Secret for read-only Gmail access, or use IMAP with a Google App Password.',
                        style: TingTypography.caption(c.textMuted),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: idCtrl,
                        autocorrect: false,
                        enableSuggestions: false,
                        style: TingTypography.monoLog(c.textPrimary),
                        onChanged: (_) {
                          if (inlineError != null) {
                            setModalState(() => inlineError = null);
                          }
                        },
                        decoration: const InputDecoration(
                          hintText: 'xxxx.apps.googleusercontent.com',
                        ),
                      ),
                      if (!isIos) ...[
                        const SizedBox(height: 10),
                        TextField(
                          controller: secretCtrl,
                          obscureText: obscureSecret,
                          autocorrect: false,
                          enableSuggestions: false,
                          style: TingTypography.monoLog(c.textPrimary),
                          decoration: InputDecoration(
                            hintText: 'Client Secret (optional)',
                            suffixIcon: IconButton(
                              icon: Icon(
                                obscureSecret
                                    ? LucideIcons.eye
                                    : LucideIcons.eyeOff,
                                size: 16,
                                color: c.textMuted,
                              ),
                              onPressed: () => setModalState(
                                () => obscureSecret = !obscureSecret,
                              ),
                            ),
                          ),
                        ),
                      ],
                      if (inlineError != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          inlineError!,
                          style: TingTypography.caption(c.semanticDanger),
                        ),
                      ],
                      const SizedBox(height: 16),
                      TingPrimaryButton(
                        label: 'Continue with Google',
                        onPressed: () async {
                          final id = idCtrl.text.trim();
                          final secret = isIos ? '' : secretCtrl.text.trim();
                          if (id.isEmpty) {
                            setModalState(() {
                              inlineError = isIos
                                  ? 'Enter your Google iOS Client ID first, or use Gmail App Password (IMAP) below.'
                                  : 'Enter your Google OAuth Client ID first, or use Gmail App Password (IMAP) below.';
                            });
                            return;
                          }
                          if (GmailRestClient.reversedClientIdScheme(id) ==
                              null) {
                            setModalState(() {
                              inlineError =
                                  'Client ID must end with .apps.googleusercontent.com';
                            });
                            return;
                          }
                          Navigator.of(ctx).pop();
                          await _runGmailConnect(id, clientSecret: secret);
                        },
                      ),
                      const SizedBox(height: 8),
                      Center(
                        child: TextButton(
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            _openImapSheet();
                          },
                          child: Text(
                            'Use Gmail App Password (IMAP) instead',
                            style: TingTypography.caption(
                              c.textSecondary,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _runGmailConnect(
    String clientId, {
    String clientSecret = '',
  }) async {
    setState(() => _busy = true);
    try {
      final summary = await ref.read(emailIngestorProvider).connectGmail(
            clientId: clientId,
            clientSecret: clientSecret,
          );
      ref.invalidate(emailAccountStateProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            summary.hasError
                ? summary.errorMessage!
                : 'Gmail connected · ${summary.parsed} new captured',
          ),
        ),
      );
    } on TimeoutException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Google sign-in timed out — please try again'),
          ),
        );
      }
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              err
                  .toString()
                  .replaceFirst('Bad state: ', '')
                  .replaceFirst('HttpException: ', ''),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openImapSheet() async {
    var selectedPreset = ImapServerPreset.presets.first;
    var obscure = true;
    var connecting = false;
    String? inlineError;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => TingTextControllerHost(
        initialTexts: ['', '', selectedPreset.host, '${selectedPreset.port}'],
        builder: (ctx, controllers) {
          final emailCtrl = controllers[0];
          final passCtrl = controllers[1];
          final hostCtrl = controllers[2];
          final portCtrl = controllers[3];
          return StatefulBuilder(
            builder: (ctx, setModalState) {
              final c = ctx.tingColors;
              return SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    0,
                    20,
                    MediaQuery.of(ctx).viewInsets.bottom + 24,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const TingSheetHandle(),
                      Row(
                        children: [
                          Text(
                            'Connect via IMAP',
                            style: TingTypography.screenTitle(c.textPrimary)
                                .copyWith(fontSize: 18),
                          ),
                          const Spacer(),
                          TingCircleIconButton(
                            icon: LucideIcons.x,
                            size: 32,
                            iconSize: 15,
                            onTap: () => Navigator.of(ctx).pop(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: ImapServerPreset.presets.map((preset) {
                          final active = preset.label == selectedPreset.label;
                          return InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () {
                              setModalState(() {
                                selectedPreset = preset;
                                if (preset.host.isNotEmpty) {
                                  hostCtrl.text = preset.host;
                                }
                                portCtrl.text = '${preset.port}';
                              });
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: active ? c.primary : c.surfaceElevated,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: active ? c.primary : c.borderSubtle,
                                ),
                              ),
                              child: Text(
                                preset.label,
                                style: TingTypography.caption(
                                  active ? c.onPrimary : c.textPrimary,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        selectedPreset.hint,
                        style: TingTypography.caption(c.textMuted),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        style: TingTypography.body(c.textPrimary),
                        decoration: const InputDecoration(
                          hintText: 'Email address',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: passCtrl,
                        obscureText: obscure,
                        style: TingTypography.body(c.textPrimary),
                        decoration: InputDecoration(
                          hintText: 'App password',
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscure ? LucideIcons.eye : LucideIcons.eyeOff,
                              size: 16,
                              color: c.textMuted,
                            ),
                            onPressed: () =>
                                setModalState(() => obscure = !obscure),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextField(
                              controller: hostCtrl,
                              style: TingTypography.monoLog(c.textPrimary),
                              decoration: const InputDecoration(
                                hintText: 'imap.gmail.com',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: portCtrl,
                              keyboardType: TextInputType.number,
                              style: TingTypography.monoLog(c.textPrimary),
                              decoration: const InputDecoration(
                                hintText: '993',
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (inlineError != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          inlineError!,
                          style: TingTypography.caption(c.semanticDanger),
                        ),
                      ],
                      const SizedBox(height: 18),
                      TingPrimaryButton(
                        label: connecting ? 'Connecting...' : 'Connect & Sync',
                        enabled: !connecting,
                        onPressed: () async {
                          final email = emailCtrl.text.trim();
                          final pass = passCtrl.text.trim();
                          final host = hostCtrl.text.trim();
                          final port = int.tryParse(portCtrl.text.trim()) ?? 993;
                          if (email.isEmpty || pass.isEmpty || host.isEmpty) {
                            setModalState(() {
                              inlineError =
                                  'Fill in email, app password, and host.';
                            });
                            return;
                          }
                          setModalState(() {
                            connecting = true;
                            inlineError = null;
                          });
                          try {
                            final summary = await ref
                                .read(emailIngestorProvider)
                                .connectImap(
                                  ImapCredentials(
                                    email: email,
                                    password: pass,
                                    host: host,
                                    port: port,
                                    isSecure: true,
                                  ),
                                );
                            ref.invalidate(emailAccountStateProvider);
                            if (ctx.mounted) Navigator.of(ctx).pop();
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    summary.hasError
                                        ? summary.errorMessage!
                                        : 'IMAP connected · ${summary.parsed} new captured',
                                  ),
                                ),
                              );
                            }
                          } catch (_) {
                            setModalState(() {
                              connecting = false;
                              inlineError =
                                  'Could not connect. Check email, app password, and host.';
                            });
                          }
                        },
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _openAddSenderSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => TingTextControllerHost(
        initialTexts: const ['', ''],
        builder: (ctx, controllers) {
          final titleCtrl = controllers[0];
          final patternCtrl = controllers[1];
          final c = ctx.tingColors;
          return SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                0,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const TingSheetHandle(),
                  Text(
                    'Add Allowed Sender',
                    style: TingTypography.screenTitle(c.textPrimary)
                        .copyWith(fontSize: 18),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Enter exact sender emails (recommended) or domains separated by commas.',
                    style: TingTypography.caption(c.textMuted),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: titleCtrl,
                    textCapitalization: TextCapitalization.words,
                    style: TingTypography.body(c.textPrimary),
                    decoration: const InputDecoration(
                      hintText: 'Label (e.g. OCBC or Superbank)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: patternCtrl,
                    keyboardType: TextInputType.emailAddress,
                    autocorrect: false,
                    enableSuggestions: false,
                    style: TingTypography.monoLog(c.textPrimary),
                    decoration: const InputDecoration(
                      hintText: 'Email or domain (e.g. noreply@ocbc.id)',
                    ),
                  ),
                  const SizedBox(height: 16),
                  TingPrimaryButton(
                    label: 'Add Sender',
                    onPressed: () async {
                      if (patternCtrl.text.trim().isEmpty) return;
                      await ref.read(emailIngestorProvider).addCustomSender(
                            title: titleCtrl.text.trim(),
                            pattern: patternCtrl.text.trim(),
                          );
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openEditSenderSheet(EmailSenderGroup group) async {
    final patterns = List<String>.from(group.patterns);
    String? inlineError;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => TingTextControllerHost(
        initialTexts: [group.title, ''],
        builder: (ctx, controllers) {
          final titleCtrl = controllers[0];
          final addPatternCtrl = controllers[1];
          return StatefulBuilder(
            builder: (ctx, setModalState) {
              final c = ctx.tingColors;

              void addPendingInput() {
                final parsed = EmailSenderCatalog.normalizePatterns([
                  addPatternCtrl.text,
                ]);
                if (parsed.isEmpty) return;
                setModalState(() {
                  for (final item in parsed) {
                    if (!patterns.contains(item)) {
                      patterns.add(item);
                    }
                  }
                  addPatternCtrl.clear();
                  inlineError = null;
                });
              }

              return SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    0,
                    20,
                    MediaQuery.of(ctx).viewInsets.bottom + 24,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const TingSheetHandle(),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Edit Allowed Senders',
                              style: TingTypography.screenTitle(c.textPrimary)
                                  .copyWith(fontSize: 18),
                            ),
                          ),
                          TingCircleIconButton(
                            icon: LucideIcons.x,
                            size: 32,
                            iconSize: 15,
                            onTap: () => Navigator.of(ctx).pop(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Only emails matching these exact addresses or domains will be synced for this group.',
                        style: TingTypography.caption(c.textMuted),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: titleCtrl,
                        textCapitalization: TextCapitalization.words,
                        style: TingTypography.body(c.textPrimary),
                        decoration: const InputDecoration(
                          hintText: 'Group label',
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: addPatternCtrl,
                              keyboardType: TextInputType.emailAddress,
                              autocorrect: false,
                              enableSuggestions: false,
                              style: TingTypography.monoLog(c.textPrimary),
                              onSubmitted: (_) => addPendingInput(),
                              decoration: const InputDecoration(
                                hintText: 'Add email or domain',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: addPendingInput,
                            child: Container(
                              height: 48,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 14),
                              decoration: BoxDecoration(
                                color: c.surfaceElevated,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: c.borderSubtle),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                'Add',
                                style: TingTypography.caption(
                                  c.textPrimary,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'ACTIVE PATTERNS (${patterns.length})',
                        style: TingTypography.caption(
                          c.textMuted,
                          weight: FontWeight.w600,
                        ).copyWith(letterSpacing: 0.7, fontSize: 11),
                      ),
                      const SizedBox(height: 8),
                      if (patterns.isEmpty)
                        Text(
                          'Add at least one email address or domain before saving.',
                          style: TingTypography.caption(c.textMuted),
                        )
                      else
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: patterns.map((p) {
                            return Container(
                              padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
                              decoration: BoxDecoration(
                                color: c.surfaceElevated,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: c.borderSubtle),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      p,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TingTypography.monoLog(
                                        c.textPrimary,
                                      ).copyWith(fontSize: 11.5),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  GestureDetector(
                                    onTap: () => setModalState(() {
                                      patterns.remove(p);
                                      inlineError = null;
                                    }),
                                    child: Icon(
                                      LucideIcons.x,
                                      size: 13,
                                      color: c.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                        ),
                      if (inlineError != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          inlineError!,
                          style: TingTypography.caption(c.semanticDanger),
                        ),
                      ],
                      const SizedBox(height: 18),
                      TingPrimaryButton(
                        label: 'Save Senders',
                        onPressed: () async {
                          if (addPatternCtrl.text.trim().isNotEmpty) {
                            addPendingInput();
                          }
                          if (patterns.isEmpty) {
                            setModalState(() {
                              inlineError =
                                  'Keep at least one email address or domain.';
                            });
                            return;
                          }
                          await ref
                              .read(emailIngestorProvider)
                              .updateSenderGroup(
                                id: group.id,
                                title: titleCtrl.text.trim(),
                                patterns: patterns,
                              );
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        },
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _confirmResetSenders() async {
    final c = context.tingColors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: c.borderSubtle),
        ),
        title: Text(
          'Reset allowed senders?',
          style: TingTypography.sectionTitle(c.textPrimary),
        ),
        content: Text(
          'Restores the built-in transactional sender list and clears custom sender groups.',
          style: TingTypography.body(c.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancel', style: TingTypography.body(c.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              'Reset',
              style: TingTypography.body(
                c.semanticDanger,
                weight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(emailIngestorProvider).resetSenderGroupsToDefaults();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Allowed senders reset to defaults')),
        );
      }
    }
  }

  Future<void> _confirmDisconnect() async {
    final c = context.tingColors;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: c.borderSubtle),
        ),
        title: Text(
          'Disconnect email?',
          style: TingTypography.sectionTitle(c.textPrimary),
        ),
        content: Text(
          'Removes saved email credentials from this device. Existing transactions remain untouched.',
          style: TingTypography.body(c.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('Cancel', style: TingTypography.body(c.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              'Disconnect',
              style: TingTypography.body(
                c.semanticDanger,
                weight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(emailIngestorProvider).disconnect();
      ref.invalidate(emailAccountStateProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Email account disconnected')),
        );
      }
    }
  }
}

class _ConnectedCard extends StatelessWidget {
  const _ConnectedCard({
    required this.account,
    required this.syncing,
    required this.onSyncNow,
    required this.onDisconnect,
  });

  final EmailAccountState account;
  final bool syncing;
  final VoidCallback onSyncNow;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final syncLabel = _formatRelativeSync(account.lastSyncAtMs);

    return TingCard(
      padding: const EdgeInsets.all(16),
      backgroundColor: c.semanticSafeSurface,
      borderColor: c.semanticSafeBorder,
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: c.semanticSafe.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: Icon(
                  LucideIcons.mail,
                  size: 19,
                  color: c.semanticSafe,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      account.connectedLabel,
                      style: TingTypography.body(
                        c.textPrimary,
                        weight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      account.emailAddress,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TingTypography.caption(c.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: c.semanticSafe,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'Active',
                    style: TingTypography.caption(
                      c.semanticSafe,
                      weight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1, color: c.borderSubtle),
          ),
          Row(
            children: [
              Text(
                syncLabel,
                style: TingTypography.caption(c.textMuted),
              ),
              const Spacer(),
              GestureDetector(
                onTap: syncing ? null : onDisconnect,
                child: Text(
                  'Disconnect',
                  style: TingTypography.caption(
                    c.semanticDanger,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TingPrimaryButton(
            label: syncing ? 'Syncing...' : 'Sync Now',
            icon: LucideIcons.refreshCw,
            enabled: !syncing,
            onPressed: onSyncNow,
          ),
        ],
      ),
    );
  }

  String _formatRelativeSync(int? lastSyncAtMs) {
    if (lastSyncAtMs == null || lastSyncAtMs <= 0) {
      return 'Synced this month';
    }
    final diff = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(lastSyncAtMs, isUtc: true).toLocal(),
    );
    if (diff.inMinutes < 1) return 'Synced just now';
    if (diff.inMinutes < 60) return 'Synced ${diff.inMinutes}m ago';
    if (diff.inHours < 24) return 'Synced ${diff.inHours}h ago';
    return 'Synced ${diff.inDays}d ago';
  }
}

class _DisconnectedCard extends StatelessWidget {
  const _DisconnectedCard({
    required this.busy,
    required this.onConnectGmail,
  });

  final bool busy;
  final VoidCallback onConnectGmail;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return TingCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: c.surfaceElevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: c.borderSubtle),
                ),
                alignment: Alignment.center,
                child: Icon(
                  LucideIcons.mail,
                  size: 19,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Gmail Auto-Sync',
                      style: TingTypography.body(
                        c.textPrimary,
                        weight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Checks allowed senders every 30 min',
                      style: TingTypography.caption(c.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TingPrimaryButton(
            label: busy ? 'Connecting...' : 'Connect Gmail',
            icon: LucideIcons.mail,
            enabled: !busy,
            onPressed: onConnectGmail,
          ),
        ],
      ),
    );
  }
}

class _SenderGroupRow extends StatelessWidget {
  const _SenderGroupRow({
    required this.group,
    required this.onTap,
    required this.onToggle,
    this.onRemove,
  });

  final EmailSenderGroup group;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          group.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TingTypography.body(
                            c.textPrimary,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '(${group.patterns.length})',
                        style: TingTypography.caption(c.textMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    group.displayPatterns,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TingTypography.monoLog(c.textMuted).copyWith(
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
            if (onRemove != null)
              IconButton(
                icon: Icon(LucideIcons.x, size: 15, color: c.textMuted),
                visualDensity: VisualDensity.compact,
                onPressed: onRemove,
              ),
            const SizedBox(width: 6),
            Switch(
              value: group.enabled,
              onChanged: onToggle,
              activeTrackColor: c.semanticSafe,
              activeThumbColor: const Color(0xFFF4F6F8),
              inactiveTrackColor: c.surfaceElevated,
              inactiveThumbColor: c.textMuted,
              trackOutlineColor:
                  const WidgetStatePropertyAll(Colors.transparent),
            ),
          ],
        ),
      ),
    );
  }
}
