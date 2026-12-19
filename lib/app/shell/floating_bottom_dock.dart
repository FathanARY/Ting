import 'dart:ui';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/ting_colors.dart';

/// Floating 5-slot icon-only Bottom Dock with integrated center `+` button
/// matching docs/DESIGN.md and `ting-dashboard-v4.png`.
class FloatingBottomDock extends StatelessWidget {
  const FloatingBottomDock({
    super.key,
    required this.currentIndex,
    required this.onTabSelected,
    required this.onQuickAddPressed,
  });

  /// Tab index: 0 = Dashboard, 1 = Transactions, 2 = Subscriptions, 3 = Settings.
  final int currentIndex;
  final ValueChanged<int> onTabSelected;
  final VoidCallback onQuickAddPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 14),
        child: Container(
          height: 64,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.10),
                blurRadius: 30,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: Container(
                decoration: BoxDecoration(
                  color: c.dockBackground,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: c.borderSubtle, width: 1),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Material(
                  type: MaterialType.transparency,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _DockTabItem(
                        icon: LucideIcons.layoutGrid,
                        semanticLabel: 'Dashboard',
                        active: currentIndex == 0,
                        onTap: () => onTabSelected(0),
                      ),
                      _DockTabItem(
                        icon: LucideIcons.receiptText,
                        semanticLabel: 'Transactions',
                        active: currentIndex == 1,
                        onTap: () => onTabSelected(1),
                      ),
                      // Center solid primary + quick capture circle (46x46)
                      Semantics(
                        button: true,
                        label: 'New transaction',
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: onQuickAddPressed,
                          child: Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color: c.primary,
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              LucideIcons.plus,
                              size: 22,
                              color: c.onPrimary,
                            ),
                          ),
                        ),
                      ),
                      _DockTabItem(
                        icon: LucideIcons.calendarClock,
                        semanticLabel: 'Subscriptions',
                        active: currentIndex == 2,
                        onTap: () => onTabSelected(2),
                      ),
                      _DockTabItem(
                        icon: LucideIcons.settings,
                        semanticLabel: 'Settings',
                        active: currentIndex == 3,
                        onTap: () => onTabSelected(3),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockTabItem extends StatelessWidget {
  const _DockTabItem({
    required this.icon,
    required this.semanticLabel,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String semanticLabel;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return Semantics(
      button: true,
      selected: active,
      label: semanticLabel,
      child: Tooltip(
        message: semanticLabel,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: 52,
            height: 52,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 22,
                  color: active ? c.textPrimary : c.textSecondary,
                ),
                const SizedBox(height: 4),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: active ? 4 : 0,
                  height: active ? 4 : 0,
                  decoration: BoxDecoration(
                    color: c.textPrimary,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
