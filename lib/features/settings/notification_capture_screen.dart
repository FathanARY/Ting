import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/ting_colors.dart';
import '../../app/theme/ting_typography.dart';
import '../../app/widgets/ting_primitives.dart';
import '../ingestion/android_notif_bridge.dart';
import '../ingestion/android_notif_catalog.dart';

/// Android Notification Capture setup & whitelist screen matching
/// Stitch `ting-android-notif-clean-v2.png`.
class NotificationCaptureScreen extends ConsumerStatefulWidget {
  const NotificationCaptureScreen({super.key});

  @override
  ConsumerState<NotificationCaptureScreen> createState() =>
      _NotificationCaptureScreenState();
}

class _NotificationCaptureScreenState
    extends ConsumerState<NotificationCaptureScreen>
    with WidgetsBindingObserver {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  bool _sendingTest = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(androidNotifAccessProvider);
      ref.read(androidNotifBridgeProvider).drainPendingQueue();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final bridge = ref.read(androidNotifBridgeProvider);
    final isAccessEnabled =
        ref.watch(androidNotifAccessProvider).valueOrNull ?? false;
    final allowedPackages = ref.watch(allowedPackagesStreamProvider).valueOrNull ??
        AndroidNotifCatalog.defaultAllowedPackages;
    final customApps =
        ref.watch(customNotifAppsStreamProvider).valueOrNull ?? const [];

    final q = _query.trim().toLowerCase();
    final filteredCurated = AndroidNotifCatalog.curatedApps.where((app) {
      if (q.isEmpty) return true;
      return app.displayName.toLowerCase().contains(q) ||
          app.badge.toLowerCase().contains(q) ||
          app.sourceApp.toLowerCase().contains(q);
    }).toList();

    final filteredCustom = customApps.where((app) {
      if (q.isEmpty) return true;
      return app.appName.toLowerCase().contains(q);
    }).toList();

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
                      'Notification Capture',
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
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                children: [
                  // Notification Access status card
                  _AccessStatusCard(
                    enabled: isAccessEnabled,
                    onAction: () async {
                      await bridge.openAccessSettings();
                    },
                  ),
                  const SizedBox(height: 22),

                  // Section label + Add App action
                  Row(
                    children: [
                      Text(
                        'ALLOWED APPS',
                        style: TingTypography.caption(
                          c.textMuted,
                          weight: FontWeight.w600,
                        ).copyWith(letterSpacing: 0.8, fontSize: 11),
                      ),
                      const Spacer(),
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => _openAddInstalledAppSheet(
                          context,
                          customApps,
                        ),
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

                  // Search bar
                  TextField(
                    controller: _searchCtrl,
                    style: TingTypography.body(c.textPrimary),
                    onChanged: (v) => setState(() => _query = v),
                    decoration: InputDecoration(
                      hintText: 'Search apps...',
                      prefixIcon: Icon(
                        LucideIcons.search,
                        size: 17,
                        color: c.textMuted,
                      ),
                      suffixIcon: _query.isNotEmpty
                          ? IconButton(
                              icon: Icon(
                                LucideIcons.x,
                                size: 15,
                                color: c.textMuted,
                              ),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _query = '');
                              },
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Curated + Custom Allowed Apps card
                  if (filteredCurated.isEmpty && filteredCustom.isEmpty)
                    TingCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 24,
                      ),
                      child: Center(
                        child: Text(
                          'No matching apps',
                          style: TingTypography.body(c.textMuted),
                        ),
                      ),
                    )
                  else
                    TingCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          for (var i = 0; i < filteredCurated.length; i++) ...[
                            if (i > 0)
                              Divider(height: 1, color: c.borderSubtle),
                            _AllowedAppRow(
                              badge: filteredCurated[i].badge,
                              name: filteredCurated[i].displayName,
                              enabled: filteredCurated[i]
                                  .packageIds
                                  .any(allowedPackages.contains),
                              onChanged: (val) {
                                bridge.setCuratedAppEnabled(
                                  filteredCurated[i],
                                  enabled: val,
                                );
                              },
                            ),
                          ],
                          for (var i = 0; i < filteredCustom.length; i++) ...[
                            if (filteredCurated.isNotEmpty || i > 0)
                              Divider(height: 1, color: c.borderSubtle),
                            _AllowedAppRow(
                              badge: filteredCustom[i].badge,
                              name: filteredCustom[i].appName,
                              enabled: allowedPackages
                                  .contains(filteredCustom[i].packageName),
                              onRemove: () {
                                bridge.removeCustomApp(
                                  filteredCustom[i].packageName,
                                );
                              },
                              onChanged: (val) {
                                bridge.setCustomAppEnabled(
                                  filteredCustom[i],
                                  enabled: val,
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

            // Bottom Test Notification pill button matching Stitch cleanly
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: _sendingTest ? null : () => _triggerTestNotification(),
                child: Container(
                  width: double.infinity,
                  height: 52,
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: c.borderSubtle),
                  ),
                  alignment: Alignment.center,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        LucideIcons.zap,
                        size: 16,
                        color: c.semanticSafe,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _sendingTest ? 'Sending...' : 'Test Notification',
                        style: TingTypography.body(
                          c.textPrimary,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _triggerTestNotification() async {
    setState(() => _sendingTest = true);
    try {
      final bridge = ref.read(androidNotifBridgeProvider);
      final status = await bridge.sendTestNotification();
      if (!mounted) return;

      final message = switch (status) {
        TestNotificationStatus.sent =>
          'Test notification sent — captured automatically',
        TestNotificationStatus.listenerDisabled =>
          'Enable Notification Access first to capture alerts',
        TestNotificationStatus.postPermissionDenied =>
          'Allow notifications for Ting! to send a test alert',
        TestNotificationStatus.unsupported =>
          'Notification Capture is available on Android devices',
      };
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
      if (status == TestNotificationStatus.sent) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await bridge.drainPendingQueue();
      }
    } finally {
      if (mounted) {
        setState(() => _sendingTest = false);
      }
    }
  }

  Future<void> _openAddInstalledAppSheet(
    BuildContext context,
    List<CustomNotifApp> existingCustom,
  ) async {
    final bridge = ref.read(androidNotifBridgeProvider);
    final installed = await bridge.getInstalledApps();
    if (!context.mounted) return;

    final existingCustomPkgs =
        existingCustom.map((e) => e.packageName).toSet();
    final available = installed
        .where(
          (app) =>
              !AndroidNotifCatalog.isCuratedPackage(app.packageName) &&
              !existingCustomPkgs.contains(app.packageName),
        )
        .toList();

    var filter = '';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => TingTextControllerHost(
        initialTexts: const [''],
        builder: (ctx, controllers) {
          final searchCtrl = controllers.first;
          return StatefulBuilder(
            builder: (ctx, setModalState) {
              final c = ctx.tingColors;
              final q = filter.trim().toLowerCase();
              final visible = available.where((app) {
                if (q.isEmpty) return true;
                return app.appName.toLowerCase().contains(q);
              }).toList();

              return SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.72,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const TingSheetHandle(),
                      Row(
                        children: [
                          Text(
                            'Add App',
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
                      TextField(
                        controller: searchCtrl,
                        style: TingTypography.body(c.textPrimary),
                        onChanged: (v) => setModalState(() => filter = v),
                        decoration: InputDecoration(
                          hintText: 'Search installed apps...',
                          prefixIcon: Icon(
                            LucideIcons.search,
                            size: 17,
                            color: c.textMuted,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: visible.isEmpty
                            ? Center(
                                child: Text(
                                  available.isEmpty
                                      ? 'No additional apps found on this device'
                                      : 'No matching apps',
                                  style: TingTypography.body(c.textMuted),
                                ),
                              )
                            : ListView.separated(
                                itemCount: visible.length,
                                separatorBuilder: (_, _) =>
                                    Divider(height: 1, color: c.borderSubtle),
                                itemBuilder: (_, i) {
                                  final app = visible[i];
                                  return ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: c.surfaceElevated,
                                        borderRadius: BorderRadius.circular(10),
                                        border:
                                            Border.all(color: c.borderSubtle),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        app.badge,
                                        style: TingTypography.caption(
                                          c.textPrimary,
                                          weight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    title: Text(
                                      app.appName,
                                      style: TingTypography.body(c.textPrimary),
                                    ),
                                    trailing: Icon(
                                      LucideIcons.plus,
                                      size: 18,
                                      color: c.textSecondary,
                                    ),
                                    onTap: () async {
                                      await bridge.addCustomApp(app);
                                      if (ctx.mounted) Navigator.of(ctx).pop();
                                    },
                                  );
                                },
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
}

class _AccessStatusCard extends StatelessWidget {
  const _AccessStatusCard({
    required this.enabled,
    required this.onAction,
  });

  final bool enabled;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final accent = enabled ? c.semanticSafe : c.semanticWarning;
    final bg = enabled ? c.semanticSafeSurface : c.semanticWarningSurface;
    final border = enabled ? c.semanticSafeBorder : c.semanticWarningBorder;

    return TingCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      backgroundColor: bg,
      borderColor: border,
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: Icon(LucideIcons.zap, size: 19, color: accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Notification Access',
                  style: TingTypography.body(
                    c.textPrimary,
                    weight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: enabled ? 'Active' : 'Setup required',
                        style: TingTypography.caption(
                          accent,
                          weight: FontWeight.w600,
                        ),
                      ),
                      TextSpan(
                        text: ' · OTPs ignored',
                        style: TingTypography.caption(c.textMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: onAction,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: enabled ? c.surfaceElevated : c.primary,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: enabled ? c.borderStrong : c.primary,
                ),
              ),
              child: Text(
                enabled ? 'Settings' : 'Enable',
                style: TingTypography.caption(
                  enabled ? c.textPrimary : c.onPrimary,
                  weight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AllowedAppRow extends StatelessWidget {
  const _AllowedAppRow({
    required this.badge,
    required this.name,
    required this.enabled,
    required this.onChanged,
    this.onRemove,
  });

  final String badge;
  final String name;
  final bool enabled;
  final ValueChanged<bool> onChanged;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: c.surfaceElevated,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.borderSubtle),
            ),
            alignment: Alignment.center,
            child: Text(
              badge,
              style: TingTypography.caption(
                c.textPrimary,
                weight: FontWeight.w700,
              ).copyWith(fontSize: 11),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TingTypography.body(
                c.textPrimary,
                weight: FontWeight.w500,
              ),
            ),
          ),
          if (onRemove != null) ...[
            IconButton(
              icon: Icon(LucideIcons.x, size: 15, color: c.textMuted),
              visualDensity: VisualDensity.compact,
              tooltip: 'Remove app',
              onPressed: onRemove,
            ),
          ],
          Switch(
            value: enabled,
            onChanged: onChanged,
            activeTrackColor: c.semanticSafe,
            activeThumbColor: const Color(0xFFF4F6F8),
            inactiveTrackColor: c.surfaceElevated,
            inactiveThumbColor: c.textMuted,
            trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
          ),
        ],
      ),
    );
  }
}
