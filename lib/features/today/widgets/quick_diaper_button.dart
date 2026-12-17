import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/care_log_details.dart';
import '../models/log_type.dart';
import '../providers/today_log_provider.dart';

enum _DiaperChoice {
  wet(CareLogDetails(wet: true)),
  dirty(CareLogDetails(dirty: true)),
  both(CareLogDetails(wet: true, dirty: true)),
  details(null);

  const _DiaperChoice(this.entry);

  final CareLogDetails? entry;

  String label(AppL10n l10n) => switch (this) {
    wet => l10n.quickDiaperWet,
    dirty => l10n.todayDiaperDirty,
    both => l10n.quickDiaperBoth,
    details => l10n.quickDiaperDetails,
  };
}

class QuickDiaperButton extends ConsumerWidget {
  const QuickDiaperButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton.filled(
      key: const Key('quick_diaper_button'),
      tooltip: AppL10n.of(context).quickDiaperTooltip,
      icon: const Icon(Icons.add_rounded),
      style: IconButton.styleFrom(
        backgroundColor: AppColors.bloomDeep,
        foregroundColor: AppColors.cream,
      ),
      onPressed: () => pick(context, ref),
    );
  }

  static Future<void> pick(BuildContext context, WidgetRef ref) async {
    final choice = await showModalBottomSheet<_DiaperChoice>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _DiaperSheet(),
    );
    if (!context.mounted || choice == null) return;
    final entry = choice.entry;
    if (entry == null) {
      context.push(AppRoutes.logDiaperAdd);
      return;
    }

    final l10n = AppL10n.of(context);
    final messenger = ScaffoldMessenger.of(context);
    var undoRequested = false;

    Future<bool> offerUndo() async {
      if (!messenger.mounted) return false;
      messenger.hideCurrentSnackBar();
      final bar = messenger.showSnackBar(
        SnackBar(
          content: Text('${l10n.logTypeDiaperLogged} · ${choice.label(l10n)}'),
          duration: const Duration(seconds: 6),
          persist: false,
          action: SnackBarAction(
            label: l10n.commonUndo,
            textColor: AppColors.nightAccent,
            onPressed: () => undoRequested = true,
          ),
        ),
      );
      await bar.closed;
      return undoRequested;
    }

    try {
      await ref
          .read(careLogActionsProvider)
          .saveLog(
            type: LogType.diaper,
            occurredAt: DateTime.now(),
            details: entry,
            offerUndo: offerUndo,
          );
    } catch (_) {
      if (!messenger.mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            undoRequested
                ? l10n.quickDiaperUndoFailed
                : l10n.quickDiaperSaveFailed,
          ),
        ),
      );
    }
  }
}

class _DiaperSheet extends StatelessWidget {
  const _DiaperSheet();

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;

    void choose(_DiaperChoice choice) {
      // Ignore a second tap while the sheet is sliding away.
      if (ModalRoute.isCurrentOf(context) == true) {
        Navigator.pop(context, choice);
      }
    }

    Widget option(_DiaperChoice choice, Color color, Widget icon) {
      return Expanded(
        child: FilledButton(
          key: Key('quick_diaper_${choice.name}'),
          style: FilledButton.styleFrom(
            backgroundColor: color.withValues(alpha: dark ? 0.21 : 0.14),
            foregroundColor: dark ? AppColors.cream : AppColors.bark,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 16),
          ),
          onPressed: () => choose(choice),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              const SizedBox(height: 8),
              Text(choice.label(l10n), textAlign: TextAlign.center),
            ],
          ),
        ),
      );
    }

    final drop = Icon(
      Icons.water_drop_rounded,
      size: 26,
      color: AppColors.readableInk(AppColors.sleepBlue, theme.brightness),
    );
    final bubbles = Icon(
      Icons.bubble_chart_rounded,
      size: 26,
      color: AppColors.readableInk(AppColors.barkSoft, theme.brightness),
    );
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.diaperFormTitleNew, style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              l10n.quickDiaperPrompt,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppColors.mutedText(theme.brightness),
              ),
            ),
            const SizedBox(height: 20),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  option(_DiaperChoice.wet, AppColors.sleepBlue, drop),
                  const SizedBox(width: 8),
                  option(
                    _DiaperChoice.dirty,
                    AppColors.medicationAmber,
                    bubbles,
                  ),
                  const SizedBox(width: 8),
                  option(
                    _DiaperChoice.both,
                    AppColors.bloom,
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [drop, bubbles],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            TextButton.icon(
              key: const Key('quick_diaper_details'),
              onPressed: () => choose(_DiaperChoice.details),
              icon: const Icon(Icons.edit_note_rounded),
              label: Text(l10n.quickDiaperDetails, textAlign: TextAlign.center),
            ),
          ],
        ),
      ),
    );
  }
}
