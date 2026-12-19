import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Maps persisted category icon identifiers (`categories.icon`) to Lucide vector icons.
/// Strictly vector-only (zero emojis per docs/DESIGN.md).
class CategoryIconRegistry {
  const CategoryIconRegistry._();

  static const Map<String, IconData> icons = {
    'coffee': LucideIcons.coffee,
    'utensils': LucideIcons.utensils,
    'car': LucideIcons.car,
    'zap': LucideIcons.zap,
    'repeat': LucideIcons.repeat,
    'shopping_bag': LucideIcons.shoppingBag,
    'arrow_left_right': LucideIcons.arrowLeftRight,
    'arrow_down_left': LucideIcons.arrowDownLeft,
    'heart_pulse': LucideIcons.heartPulse,
    'home': LucideIcons.house,
    'gamepad': LucideIcons.gamepad2,
    'graduation_cap': LucideIcons.graduationCap,
    'plane': LucideIcons.plane,
    'gift': LucideIcons.gift,
    'wallet': LucideIcons.wallet,
    'briefcase': LucideIcons.briefcase,
    'music': LucideIcons.music,
    'clapperboard': LucideIcons.clapperboard,
    'wifi': LucideIcons.wifi,
    'cloud': LucideIcons.cloud,
    'tag': LucideIcons.tag,
  };

  static const List<String> colorPalette = [
    '#FB923C', // Food & Drink (Orange)
    '#38BDF8', // Transport (Sky)
    '#FACC15', // Bills & Utilities (Yellow)
    '#A78BFA', // Subscriptions (Violet)
    '#F472B6', // Shopping (Pink)
    '#94A3B8', // Transfer & Others (Slate)
    '#34D399', // Income (Mint)
    '#F87171', // Coral
    '#2DD4BF', // Teal
    '#818CF8', // Indigo
  ];

  static IconData resolve(String key) => icons[key] ?? LucideIcons.tag;
}
