import 'package:material_ui/material_ui.dart';

import '../../core/models/currency.dart';
import '../../core/utils/money_formatter.dart';
import '../theme/ting_colors.dart';
import '../theme/ting_typography.dart';
import 'category_icon_registry.dart';

/// Standard Level-1 OLED card (`#14171A`, 20px radius, 1px hairline border, zero drop shadow).
class TingCard extends StatelessWidget {
  const TingCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.backgroundColor,
    this.borderColor,
    this.radius = 20,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? backgroundColor;
  final Color? borderColor;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final box = Container(
      decoration: BoxDecoration(
        color: backgroundColor ?? c.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? c.borderSubtle, width: 1),
      ),
      child: Padding(padding: padding, child: child),
    );
    if (onTap == null) return box;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: box,
      ),
    );
  }
}

/// 40x40 (default) rounded squircle with 14% category accent fill and 100% vector icon.
class CategorySquircle extends StatelessWidget {
  const CategorySquircle({
    super.key,
    required this.iconKey,
    required this.colorHex,
    this.size = 40,
    this.iconSize = 20,
    this.radius = 12,
    this.onTap,
    this.semanticLabel,
  });

  final String iconKey;
  final String colorHex;
  final double size;
  final double iconSize;
  final double radius;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final accent = TingColors.fromHex(colorHex);
    final child = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(radius),
      ),
      alignment: Alignment.center,
      child: Icon(
        CategoryIconRegistry.resolve(iconKey),
        size: iconSize,
        color: accent,
      ),
    );
    if (onTap == null) return child;
    return Semantics(
      button: true,
      label: semanticLabel ?? 'Change category',
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: child,
      ),
    );
  }
}

/// Centered hero monetary numeral with muted smaller currency prefix
/// (e.g. `Rp 4.285.000`, `$1,250.50`, `S$420.00`).
///
/// When [onTapPrefix] is provided (e.g. Dashboard Hero), tapping the muted
/// currency prefix opens the quick Base Currency switcher without adding chrome.
class MoneyHeroAmount extends StatelessWidget {
  const MoneyHeroAmount({
    super.key,
    required this.amount,
    this.currency = CurrencyRegistry.defaultCode,
    this.signPrefix = '',
    this.prefixText,
    this.displayNumberOverride,
    this.onTapPrefix,
    this.amountColor,
    this.prefixColor,
    this.fontSize = 36,
    this.prefixFontSize = 20,
    this.suffixText,
  });

  final int amount;
  final String currency;
  final String signPrefix;
  final String? prefixText;
  final String? displayNumberOverride;
  final VoidCallback? onTapPrefix;
  final Color? amountColor;
  final Color? prefixColor;
  final double fontSize;
  final double prefixFontSize;
  final String? suffixText;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final spec = CurrencyRegistry.of(currency);
    final effectivePrefix = prefixText ?? '$signPrefix${spec.symbol}';
    final formattedNum = displayNumberOverride ??
        MoneyFormatter.formatNumber(amount, spec.code);

    Widget prefixWidget = Text(
      effectivePrefix,
      style: TingTypography.heroPrefix(prefixColor ?? c.textMuted)
          .copyWith(fontSize: prefixFontSize),
    );
    if (onTapPrefix != null) {
      prefixWidget = Semantics(
        button: true,
        label: 'Switch currency (${spec.code})',
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTapPrefix,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: prefixWidget,
          ),
        ),
      );
    }

    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          prefixWidget,
          SizedBox(width: spec.spaceAfterSymbol || onTapPrefix != null ? 6 : 3),
          Text(
            formattedNum,
            style: TingTypography.heroAmount(amountColor ?? c.textPrimary)
                .copyWith(fontSize: fontSize),
          ),
          if (suffixText != null) ...[
            const SizedBox(width: 4),
            Text(
              suffixText!,
              style: TingTypography.body(c.textMuted),
            ),
          ],
        ],
      ),
    );
  }
}

/// Legacy IDR wrapper over [MoneyHeroAmount] for backwards compatibility.
class IdrHeroAmount extends StatelessWidget {
  const IdrHeroAmount({
    super.key,
    required this.amount,
    this.prefixText = 'Rp',
    this.amountColor,
    this.prefixColor,
    this.fontSize = 36,
    this.prefixFontSize = 20,
    this.suffixText,
  });

  final int amount;
  final String prefixText;
  final Color? amountColor;
  final Color? prefixColor;
  final double fontSize;
  final double prefixFontSize;
  final String? suffixText;

  @override
  Widget build(BuildContext context) {
    return MoneyHeroAmount(
      amount: amount,
      currency: CurrencyRegistry.defaultCode,
      prefixText: prefixText,
      amountColor: amountColor,
      prefixColor: prefixColor,
      fontSize: fontSize,
      prefixFontSize: prefixFontSize,
      suffixText: suffixText,
    );
  }
}

/// Pill segmented control (e.g. Today | Week | Month, Expense | Income, Categories | Keyword Rules).
class TingSegmentedControl<T> extends StatelessWidget {
  const TingSegmentedControl({
    super.key,
    required this.items,
    required this.selected,
    required this.onChanged,
    this.expand = false,
  });

  final List<({T value, String label})> items;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final children = items.map((item) {
      final active = item.value == selected;
      final pill = GestureDetector(
        onTap: () => onChanged(item.value),
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.symmetric(
            horizontal: expand ? 12 : 16,
            vertical: 8,
          ),
          decoration: BoxDecoration(
            color: active ? c.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          alignment: Alignment.center,
          child: Text(
            item.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TingTypography.caption(
              active ? c.onPrimary : c.textSecondary,
              weight: active ? FontWeight.w600 : FontWeight.w500,
            ).copyWith(fontSize: 13),
          ),
        ),
      );
      return expand ? Expanded(child: pill) : pill;
    }).toList();

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.borderSubtle, width: 1),
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: children,
      ),
    );
  }
}

/// Tactile drag handle for Ting modal bottom sheets (`36 x 4px`, `#323942`).
class TingSheetHandle extends StatelessWidget {
  const TingSheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return Center(
      child: Container(
        width: 36,
        height: 4,
        margin: const EdgeInsets.only(top: 10, bottom: 14),
        decoration: BoxDecoration(
          color: c.borderStrong,
          borderRadius: BorderRadius.circular(999),
        ),
      ),
    );
  }
}

/// Circular subtle icon button (`36 x 36px`, surfaceElevated fill, 1px hairline border).
class TingCircleIconButton extends StatelessWidget {
  const TingCircleIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.iconColor,
    this.tooltip,
    this.size = 38,
    this.iconSize = 18,
  });

  final IconData icon;
  final VoidCallback onTap;
  final Color? iconColor;
  final String? tooltip;
  final double size;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final button = InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: c.surfaceElevated,
          shape: BoxShape.circle,
          border: Border.all(color: c.borderSubtle, width: 1),
        ),
        alignment: Alignment.center,
        child: Icon(icon, size: iconSize, color: iconColor ?? c.textSecondary),
      ),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}

/// Full-width primary pill button (`#F4F6F8` dark / `#111315` light).
class TingPrimaryButton extends StatelessWidget {
  const TingPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.enabled = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final isInteractive = enabled && onPressed != null;
    final fg = isInteractive ? c.onPrimary : c.textMuted;
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: TextButton(
        onPressed: isInteractive ? onPressed : null,
        style: TextButton.styleFrom(
          backgroundColor:
              isInteractive ? c.primary : c.surfaceElevated,
          foregroundColor: fg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 17, color: fg),
              const SizedBox(width: 8),
            ],
            Text(
              label,
              style: TingTypography.sectionTitle(fg),
            ),
          ],
        ),
      ),
    );
  }
}

/// Owns one or more [TextEditingController]s for the exact mounted lifetime
/// of a modal bottom sheet or dialog, disposing them in [State.dispose] ONLY
/// after route exit animations unmount the widgets (preventing mid-dismiss
/// "used after disposed" crashes).
class TingTextControllerHost extends StatefulWidget {
  const TingTextControllerHost({
    super.key,
    required this.initialTexts,
    required this.builder,
  });

  final List<String> initialTexts;
  final Widget Function(
    BuildContext context,
    List<TextEditingController> controllers,
  ) builder;

  @override
  State<TingTextControllerHost> createState() => _TingTextControllerHostState();
}

class _TingTextControllerHostState extends State<TingTextControllerHost> {
  late final List<TextEditingController> _controllers;

  @override
  void initState() {
    super.initState();
    _controllers = [
      for (final text in widget.initialTexts) TextEditingController(text: text),
    ];
  }

  @override
  void dispose() {
    for (final ctrl in _controllers) {
      ctrl.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _controllers);
}
