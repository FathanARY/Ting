import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/ting_colors.dart';
import '../../app/theme/ting_typography.dart';
import '../../app/widgets/ting_primitives.dart';
import '../ingestion/ios_shortcut_bridge.dart';

/// iOS Quick Capture & Apple Shortcuts setup screen strictly matching
/// Stitch `ting-ios-shortcuts-clean.png`.
class IosQuickCaptureScreen extends ConsumerWidget {
  const IosQuickCaptureScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tingColors;
    final status = ref.watch(iosShortcutsStatusProvider).valueOrNull ??
        const IosShortcutsStatus(appIntentsAvailable: true);
    final isReady = status.appIntentsAvailable;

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
                      'iOS Quick Capture',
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
                  // Apple Shortcuts Ready Status Card
                  TingCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: const Color(0xFFA78BFA)
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              alignment: Alignment.center,
                              child: const Icon(
                                LucideIcons.sparkles,
                                size: 19,
                                color: Color(0xFFA78BFA),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Apple Shortcuts',
                                    style: TingTypography.body(
                                      c.textPrimary,
                                      weight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '3 actions available',
                                    style: TingTypography.caption(c.textMuted),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: isReady
                                    ? c.semanticSafeSurface
                                    : c.surfaceElevated,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: isReady
                                      ? c.semanticSafeBorder
                                      : c.borderSubtle,
                                ),
                              ),
                              child: Text(
                                isReady ? 'Ready' : 'iOS 16+',
                                style: TingTypography.caption(
                                  isReady ? c.semanticSafe : c.textMuted,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: const [
                            _ActionChip('Scan Screenshot'),
                            _ActionChip('Log Text'),
                            _ActionChip('Quick Entry'),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Back Tap Capture Card + Add Shortcut CTA
                  TingCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Back Tap Capture',
                          style: TingTypography.sectionTitle(c.textPrimary),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Double-tap the back of your iPhone after paying to log from a screenshot.',
                          style: TingTypography.body(c.textSecondary)
                              .copyWith(height: 1.45),
                        ),
                        const SizedBox(height: 16),
                        TingPrimaryButton(
                          label: 'Add Shortcut ↗',
                          onPressed: () async {
                            final opened = await ref
                                .read(iosShortcutBridgeProvider)
                                .openShortcutsTemplate();
                            if (!opened && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Open Apple Shortcuts and add "Take Screenshot" → "Ting! — Log Screenshot"',
                                  ),
                                ),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),

                  // SETUP STEPS
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Text(
                      'SETUP STEPS',
                      style: TingTypography.caption(
                        c.textMuted,
                        weight: FontWeight.w600,
                      ).copyWith(letterSpacing: 0.8, fontSize: 11),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TingCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        const _SetupStepRow(
                          step: '1',
                          title: 'Open Settings → Accessibility',
                          subtitle: 'Touch → Back Tap',
                        ),
                        Divider(height: 1, indent: 56, color: c.borderSubtle),
                        const _SetupStepRow(
                          step: '2',
                          title: 'Select Double Tap',
                          subtitle: 'Or Action Button',
                        ),
                        Divider(height: 1, indent: 56, color: c.borderSubtle),
                        const _SetupStepRow(
                          step: '3',
                          title: 'Choose "Ting! — Log Screenshot"',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Share Sheet tip card
                  TingCard(
                    radius: 16,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          LucideIcons.share,
                          size: 17,
                          color: c.textSecondary,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'You can also share any receipt or PDF directly to Ting!.',
                            style: TingTypography.caption(c.textSecondary)
                                .copyWith(fontSize: 13),
                          ),
                        ),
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
}

class _ActionChip extends StatelessWidget {
  const _ActionChip(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.borderSubtle),
      ),
      child: Text(
        label,
        style: TingTypography.caption(c.textSecondary),
      ),
    );
  }
}

class _SetupStepRow extends StatelessWidget {
  const _SetupStepRow({
    required this.step,
    required this.title,
    this.subtitle,
  });

  final String step;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: c.surfaceElevated,
              shape: BoxShape.circle,
              border: Border.all(color: c.borderSubtle),
            ),
            alignment: Alignment.center,
            child: Text(
              step,
              style: TingTypography.caption(
                c.textPrimary,
                weight: FontWeight.w700,
              ).copyWith(fontFeatures: TingTypography.tabularNums),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TingTypography.body(
                    c.textPrimary,
                    weight: FontWeight.w600,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: TingTypography.caption(c.textMuted),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
