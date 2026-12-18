import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../widgets/segment_label.dart';
import '../../settings/providers/units_providers.dart';
import '../models/bottle.dart';
import '../models/log_type.dart';
import '../providers/today_log_provider.dart';
import 'quick_log_undo.dart';

typedef _BottleChoice = ({BottleMilk milk, int? ml, String draft});

String _milkLabel(BottleMilk milk, AppL10n l10n) => switch (milk) {
  BottleMilk.formula => l10n.feedModeFormula,
  BottleMilk.expressed => l10n.quickBottleExpressed,
};

class QuickBottleButton extends ConsumerWidget {
  const QuickBottleButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppL10n.of(context);
    return FilledButton.icon(
      key: const Key('quick_bottle_button'),
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.sageDeep,
        foregroundColor: AppColors.cream,
        padding: const EdgeInsets.symmetric(horizontal: 14),
      ),
      onPressed: () => _pick(context, ref),
      icon: const Icon(Icons.add_rounded, size: 20),
      label: Text(l10n.quickBottleButton),
    );
  }

  Future<void> _pick(BuildContext context, WidgetRef ref) async {
    final choice = await showModalBottomSheet<_BottleChoice>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _BottleSheet(),
    );
    if (!context.mounted || choice == null) return;
    final ml = choice.ml;
    if (ml == null) {
      context.push(
        AppRoutes.logFeedAdd,
        extra: {
          'expressed': choice.milk == BottleMilk.expressed,
          'amount': choice.draft,
        },
      );
      return;
    }
    final l10n = AppL10n.of(context);
    final amount = bottleAmountLabel(
      ml,
      imperial: ref.read(useImperialUnitsProvider).requireValue,
      locale: l10n.localeName,
    );
    await saveQuickLogWithUndo(
      context,
      ref,
      type: LogType.feed,
      details: choice.milk.details(ml),
      confirmation:
          '${l10n.quickBottleLogged} · ${_milkLabel(choice.milk, l10n)} · $amount',
      saveFailed: l10n.quickBottleSaveFailed,
      undoFailed: l10n.quickBottleUndoFailed,
    );
  }
}

class _BottleSheet extends ConsumerStatefulWidget {
  const _BottleSheet();

  @override
  ConsumerState<_BottleSheet> createState() => _BottleSheetState();
}

class _BottleSheetState extends ConsumerState<_BottleSheet> {
  final _amount = TextEditingController();
  BottleMilk? _selected;
  bool _invalid = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final units = ref.watch(useImperialUnitsProvider);
    final history = ref.watch(bottleHistoryProvider);
    final l10n = AppL10n.of(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: SingleChildScrollView(
          reverse: keyboard > 0,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.quickBottleTitle,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              if (units.hasError || history.hasError)
                TextButton.icon(
                  onPressed: () {
                    ref.invalidate(bottleHistoryProvider);
                    if (units.hasError) {
                      ref.invalidate(useImperialUnitsProvider);
                    }
                  },
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(l10n.quickBottleLoadRetry),
                )
              else if (units.hasValue && history.hasValue)
                _options(history.requireValue, units.requireValue, l10n)
              else
                const Center(child: CircularProgressIndicator()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _options(BottleHistory history, bool imperial, AppL10n l10n) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final milk = _selected ?? history.initialMilk;
    final amounts = history.suggestions(milk, imperial: imperial);
    final hasLast = history.recent.any(
      (entry) => BottleMilk.fromBottle(entry) == milk,
    );

    void choose(int? ml) {
      // Only a live sheet can submit, even on a double tap or keyboard Done.
      if (ModalRoute.isCurrentOf(context) == true) {
        Navigator.pop(context, (
          milk: milk,
          ml: ml,
          draft: _amount.text.trim(),
        ));
      }
    }

    void submit({bool details = false}) {
      final ml = parseBottleAmount(_amount.text, imperial: imperial);
      if (ml == null && (!details || _amount.text.trim().isNotEmpty)) {
        setState(() => _invalid = true);
        return;
      }
      choose(details ? null : ml);
    }

    Widget shortcut(int index) {
      final ml = amounts[index];
      final last = index == 0 && hasLast;
      final label = bottleAmountLabel(
        ml,
        imperial: imperial,
        locale: l10n.localeName,
      );
      return Expanded(
        child: FilledButton(
          key: Key('quick_bottle_${ml}ml'),
          style: FilledButton.styleFrom(
            backgroundColor: dark
                ? AppColors.nightElevated
                : AppColors.sageMist,
            foregroundColor: dark ? AppColors.nightAccent : AppColors.sageDeep,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
            textStyle: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          onPressed: () => choose(ml),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (last) ...[
                Icon(
                  Icons.history_rounded,
                  size: 18,
                  semanticLabel: l10n.quickBottleLast,
                ),
                const SizedBox(width: 5),
              ],
              Flexible(child: SegmentLabel(label)),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SegmentedButton<BottleMilk>(
          showSelectedIcon: false,
          expandedInsets: EdgeInsets.zero,
          segments: [
            for (final option in BottleMilk.values)
              ButtonSegment(
                value: option,
                label: SegmentLabel(_milkLabel(option, l10n)),
              ),
          ],
          selected: {milk},
          onSelectionChanged: (value) =>
              setState(() => _selected = value.single),
        ),
        const SizedBox(height: 16),
        Text(l10n.quickBottlePrompt, style: theme.textTheme.bodyMedium),
        for (var i = 0; i < amounts.length; i += 2) ...[
          const SizedBox(height: 10),
          Row(
            children: [shortcut(i), const SizedBox(width: 10), shortcut(i + 1)],
          ),
        ],
        const SizedBox(height: 20),
        _customAmount(l10n, imperial, submit),
        const SizedBox(height: 8),
        TextButton.icon(
          key: const Key('quick_bottle_details'),
          onPressed: () => submit(details: true),
          icon: const Icon(Icons.edit_note_rounded),
          label: Text(l10n.quickLogDetails, textAlign: TextAlign.center),
        ),
      ],
    );
  }

  Widget _customAmount(AppL10n l10n, bool imperial, VoidCallback submit) {
    final field = TextField(
      key: const Key('quick_bottle_custom'),
      controller: _amount,
      decoration: InputDecoration(
        labelText: l10n.quickBottleOther,
        suffixText: imperial ? 'fl oz' : 'ml',
        errorText: !_invalid
            ? null
            : imperial
            ? l10n.quickBottleInvalidOz
            : l10n.quickBottleInvalidMl,
        errorMaxLines: 4,
      ),
      keyboardType: TextInputType.numberWithOptions(decimal: imperial),
      textInputAction: TextInputAction.done,
      onChanged: (_) {
        if (_invalid) setState(() => _invalid = false);
      },
      onSubmitted: (_) => submit(),
    );
    final save = FilledButton(
      key: const Key('quick_bottle_save'),
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 54),
        padding: const EdgeInsets.symmetric(horizontal: 14),
      ),
      onPressed: submit,
      child: Text(l10n.commonSave),
    );
    final inputFontSize = MediaQuery.textScalerOf(context).scale(16);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Give the label, entered amount and unit a full line at large text sizes.
        if (constraints.maxWidth < inputFontSize * 15) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [field, const SizedBox(height: 10), save],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: field),
            const SizedBox(width: 10),
            save,
          ],
        );
      },
    );
  }
}
