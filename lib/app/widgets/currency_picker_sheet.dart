import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/currency.dart';
import '../theme/ting_colors.dart';
import '../theme/ting_typography.dart';
import 'ting_primitives.dart';

/// Clean monochromatic ISO-code badge (zero emoji flags, per docs/DESIGN.md).
class CurrencyCodeBadge extends StatelessWidget {
  const CurrencyCodeBadge({
    super.key,
    required this.code,
    this.active = false,
    this.compact = false,
  });

  final String code;
  final bool active;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    return Container(
      width: compact ? 42 : 48,
      height: compact ? 28 : 34,
      decoration: BoxDecoration(
        color: active ? c.primary : c.surfaceElevated,
        borderRadius: BorderRadius.circular(compact ? 8 : 10),
        border: Border.all(
          color: active ? c.primary : c.borderSubtle,
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        code,
        style: TingTypography.caption(
          active ? c.onPrimary : c.textPrimary,
          weight: FontWeight.w700,
        ).copyWith(
          fontSize: compact ? 11 : 12,
          letterSpacing: 0.4,
          fontFeatures: TingTypography.tabularNums,
        ),
      ),
    );
  }
}

/// Searchable modal bottom sheet for picking one of Ting!'s 24 curated currencies.
///
/// When [allowAuto] is true, returns `'Auto'` if the user chooses Auto-detect.
Future<String?> showCurrencyPickerSheet({
  required BuildContext context,
  required String selectedCode,
  String title = 'Select Currency',
  String? subtitle,
  bool allowAuto = false,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _CurrencyPickerSheet(
      selectedCode: selectedCode,
      title: title,
      subtitle: subtitle,
      allowAuto: allowAuto,
    ),
  );
}

class _CurrencyPickerSheet extends StatefulWidget {
  const _CurrencyPickerSheet({
    required this.selectedCode,
    required this.title,
    this.subtitle,
    required this.allowAuto,
  });

  final String selectedCode;
  final String title;
  final String? subtitle;
  final bool allowAuto;

  @override
  State<_CurrencyPickerSheet> createState() => _CurrencyPickerSheetState();
}

class _CurrencyPickerSheetState extends State<_CurrencyPickerSheet> {
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.tingColors;
    final query = _searchCtrl.text.trim().toLowerCase();
    final filtered = CurrencyRegistry.supported.where((spec) {
      if (query.isEmpty) return true;
      return spec.code.toLowerCase().contains(query) ||
          spec.name.toLowerCase().contains(query) ||
          spec.symbol.toLowerCase().contains(query);
    }).toList();

    final maxHeight = MediaQuery.of(context).size.height * 0.78;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            MediaQuery.of(context).viewInsets.bottom + 16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const TingSheetHandle(),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: TingTypography.screenTitle(c.textPrimary)
                              .copyWith(fontSize: 19),
                        ),
                        if (widget.subtitle != null) ...[
                          const SizedBox(height: 3),
                          Text(
                            widget.subtitle!,
                            style: TingTypography.caption(c.textMuted),
                          ),
                        ],
                      ],
                    ),
                  ),
                  TingCircleIconButton(
                    icon: LucideIcons.x,
                    size: 34,
                    iconSize: 16,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _searchCtrl,
                onChanged: (_) => setState(() {}),
                style: TingTypography.body(c.textPrimary),
                decoration: InputDecoration(
                  hintText: 'Search code or currency name...',
                  prefixIcon: Icon(
                    LucideIcons.search,
                    size: 17,
                    color: c.textMuted,
                  ),
                  suffixIcon: query.isNotEmpty
                      ? IconButton(
                          icon: Icon(LucideIcons.x, size: 15, color: c.textMuted),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() {});
                          },
                        )
                      : null,
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: filtered.length + (widget.allowAuto && query.isEmpty ? 1 : 0),
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: c.borderSubtle),
                  itemBuilder: (context, index) {
                    if (widget.allowAuto && query.isEmpty && index == 0) {
                      final active = widget.selectedCode == 'Auto' ||
                          widget.selectedCode.isEmpty;
                      return InkWell(
                        onTap: () => Navigator.of(context).pop('Auto'),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Row(
                            children: [
                              CurrencyCodeBadge(code: 'AUTO', active: active),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Auto-detect',
                                      style: TingTypography.body(
                                        c.textPrimary,
                                        weight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      'Detect from symbols or headers',
                                      style: TingTypography.caption(c.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                              if (active)
                                Icon(
                                  LucideIcons.check,
                                  size: 18,
                                  color: c.primary,
                                ),
                            ],
                          ),
                        ),
                      );
                    }

                    final specIndex =
                        widget.allowAuto && query.isEmpty ? index - 1 : index;
                    final spec = filtered[specIndex];
                    final active = spec.code == widget.selectedCode.toUpperCase();

                    return InkWell(
                      onTap: () => Navigator.of(context).pop(spec.code),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Row(
                          children: [
                            CurrencyCodeBadge(code: spec.code, active: active),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    spec.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TingTypography.body(
                                      c.textPrimary,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    spec.hasDecimals
                                        ? '${spec.symbol} · 2 decimals'
                                        : '${spec.symbol} · Whole units',
                                    style: TingTypography.caption(c.textMuted),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (active)
                              Icon(
                                LucideIcons.check,
                                size: 18,
                                color: c.primary,
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
