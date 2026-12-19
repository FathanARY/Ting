import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/ting_colors.dart';
import '../../app/theme/ting_typography.dart';
import '../../app/widgets/ting_primitives.dart';

/// Phase 1 calm OLED placeholder for Subscriptions tab (scheduled for Phase 3 per docs/PRD.md).
class SubscriptionsScreen extends StatelessWidget {
  const SubscriptionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 112),
        children: [
          Text(
            'Subscriptions',
            style: TingTypography.screenTitle(c.textPrimary),
          ),
          const SizedBox(height: 28),
          const Center(
            child: Column(
              children: [
                Text(
                  'Monthly Fixed Cost',
                  style: TextStyle(
                    fontFamily: TingTypography.uiFont,
                    fontSize: 13,
                    color: Color(0xFF7D8590),
                  ),
                ),
                SizedBox(height: 6),
                IdrHeroAmount(amount: 0, suffixText: '/mo'),
              ],
            ),
          ),
          const SizedBox(height: 28),
          TingCard(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
            child: Column(
              children: [
                const CategorySquircle(
                  iconKey: 'repeat',
                  colorHex: '#A78BFA',
                  size: 48,
                  iconSize: 22,
                  radius: 14,
                ),
                const SizedBox(height: 16),
                Text(
                  'Recurring bills arrive in Phase 3',
                  style: TingTypography.sectionTitle(c.textPrimary),
                ),
                const SizedBox(height: 6),
                Text(
                  'Track Spotify, Netflix, iCloud+, and home internet with automatic 3-day billing reminders and monthly cost totals.',
                  textAlign: TextAlign.center,
                  style: TingTypography.caption(c.textMuted),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: c.surfaceElevated,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: c.borderSubtle),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        LucideIcons.bell,
                        size: 13,
                        color: c.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Phase 3 Roadmap',
                        style: TingTypography.caption(c.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
