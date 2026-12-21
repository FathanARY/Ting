import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/ting_colors.dart';
import '../../../app/theme/ting_typography.dart';
import '../../../app/widgets/ting_primitives.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/database/default_seeds.dart';
import '../../../core/parser/owner_name_matcher.dart';

/// Optional one-time first-launch bottom sheet asking for the device owner's
/// full name (PRD F6). Users may save a name or skip; never shown again once
/// dismissed.
Future<void> showOwnerNameOnboardingSheet(
  BuildContext context,
  WidgetRef ref,
) async {
  var markedPrompted = false;

  Future<void> markPrompted() async {
    if (markedPrompted || !context.mounted) return;
    markedPrompted = true;
    await ref
        .read(databaseProvider)
        .setConfig(AppConfigKeys.ownerNamePrompted, 'true');
  }

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => TingTextControllerHost(
      initialTexts: const [''],
      builder: (ctx, controllers) {
        final nameCtrl = controllers.first;
        final c = ctx.tingColors;

        Future<void> saveAndClose() async {
          final trimmed = nameCtrl.text.trim();
          final db = ref.read(databaseProvider);
          if (trimmed.isNotEmpty) {
            await db.setConfig(AppConfigKeys.ownerName, trimmed);
          }
          await markPrompted();
          if (ctx.mounted) Navigator.of(ctx).pop();
        }

        return SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              0,
              20,
              MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const TingSheetHandle(),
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
                    LucideIcons.user,
                    size: 20,
                    color: c.textPrimary,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  "What's your name?",
                  style: TingTypography.screenTitle(c.textPrimary)
                      .copyWith(fontSize: 19),
                ),
                const SizedBox(height: 6),
                Text(
                  'Optional. Helps Ting! recognize transfers sent to you as income and skip self-transfers between your own accounts.',
                  style: TingTypography.caption(c.textMuted),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: nameCtrl,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  style: TingTypography.body(c.textPrimary),
                  onSubmitted: (_) => saveAndClose(),
                  decoration: const InputDecoration(
                    hintText: 'Full name on bank accounts',
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'You can edit this or add bank aliases anytime in Settings.',
                  style: TingTypography.caption(c.textMuted),
                ),
                const SizedBox(height: 18),
                TingPrimaryButton(
                  label: 'Save',
                  onPressed: saveAndClose,
                ),
                const SizedBox(height: 6),
                Center(
                  child: TextButton(
                    onPressed: () async {
                      await markPrompted();
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
                    child: Text(
                      'Skip for now',
                      style: TingTypography.body(
                        c.textMuted,
                        weight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );

  // Ensure dismissing via barrier tap or drag also marks prompted so it never nags.
  await markPrompted();
}

/// Settings bottom sheet for editing the local Account Owner Primary Name
/// and optional bank/e-wallet Aliases.
Future<void> showOwnerProfileEditorSheet(
  BuildContext context,
  WidgetRef ref,
  OwnerProfile current,
) async {
  var aliases = List<String>.from(current.aliases);

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => TingTextControllerHost(
      initialTexts: [current.primaryName, ''],
      builder: (ctx, controllers) {
        final primaryCtrl = controllers[0];
        final aliasCtrl = controllers[1];

        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final c = ctx.tingColors;

            void addAliasFromField() {
              final next = aliasCtrl.text.trim();
              if (next.isEmpty) return;
              final exists =
                  aliases.any((a) => a.toLowerCase() == next.toLowerCase());
              if (!exists) {
                setModalState(() {
                  aliases = [...aliases, next];
                });
              }
              aliasCtrl.clear();
            }

            Future<void> saveProfile() async {
              final pendingAlias = aliasCtrl.text.trim();
              final finalAliases = List<String>.from(aliases);
              if (pendingAlias.isNotEmpty &&
                  !finalAliases
                      .any((a) => a.toLowerCase() == pendingAlias.toLowerCase())) {
                finalAliases.add(pendingAlias);
              }
              final db = ref.read(databaseProvider);
              await db.setConfig(
                AppConfigKeys.ownerName,
                primaryCtrl.text.trim(),
              );
              await db.setConfig(
                AppConfigKeys.ownerNameAliases,
                OwnerProfile.encodeAliases(finalAliases),
              );
              await db.setConfig(AppConfigKeys.ownerNamePrompted, 'true');
              if (ctx.mounted) Navigator.of(ctx).pop();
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
                    Text(
                      'Your Name',
                      style: TingTypography.screenTitle(c.textPrimary)
                          .copyWith(fontSize: 18),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Detects transfers sent to you as income and skips self-transfers between your own accounts. Stays strictly on this device.',
                      style: TingTypography.caption(c.textMuted),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Primary Name',
                      style: TingTypography.caption(
                        c.textSecondary,
                        weight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: primaryCtrl,
                      textCapitalization: TextCapitalization.words,
                      style: TingTypography.body(c.textPrimary),
                      decoration: const InputDecoration(
                        hintText: 'Full name on bank accounts',
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Aliases (optional)',
                      style: TingTypography.caption(
                        c.textSecondary,
                        weight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Add nicknames or short names shown on other banks or e-wallets.',
                      style: TingTypography.caption(c.textMuted),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: aliasCtrl,
                            textCapitalization: TextCapitalization.words,
                            textInputAction: TextInputAction.done,
                            style: TingTypography.body(c.textPrimary),
                            onSubmitted: (_) => addAliasFromField(),
                            decoration: const InputDecoration(
                              hintText: 'Add alias',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: addAliasFromField,
                          child: Container(
                            height: 48,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(
                              color: c.surfaceElevated,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: c.borderSubtle),
                            ),
                            alignment: Alignment.center,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.plus,
                                  size: 15,
                                  color: c.textPrimary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Add',
                                  style: TingTypography.caption(
                                    c.textPrimary,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (aliases.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: aliases.map((alias) {
                          return Container(
                            padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                            decoration: BoxDecoration(
                              color: c.surfaceElevated,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: c.borderSubtle),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  alias,
                                  style: TingTypography.caption(
                                    c.textPrimary,
                                    weight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                GestureDetector(
                                  onTap: () {
                                    setModalState(() {
                                      aliases = aliases
                                          .where((a) => a != alias)
                                          .toList();
                                    });
                                  },
                                  child: Icon(
                                    LucideIcons.x,
                                    size: 14,
                                    color: c.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 20),
                    TingPrimaryButton(
                      label: 'Save Name',
                      onPressed: saveProfile,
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
