import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../widgets/segment_label.dart';
import '../../today/models/nursing_session.dart';
import '../../today/providers/today_log_provider.dart';

class NursingTimerButton extends ConsumerWidget {
  const NursingTimerButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppL10n.of(context);
    return IconButton.filled(
      key: const Key('nursing_timer_button'),
      tooltip: l10n.nursingTimerTitle,
      icon: const Icon(Icons.timer_outlined),
      style: IconButton.styleFrom(
        backgroundColor: AppColors.sageDeep,
        foregroundColor: AppColors.cream,
      ),
      onPressed: () => pick(context, ref),
    );
  }

  static Future<void> pick(BuildContext context, WidgetRef ref) async {
    final side = await showModalBottomSheet<NursingSide>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _StartNursingSheet(),
    );
    if (side == null || !context.mounted) return;
    final l10n = AppL10n.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(careLogActionsProvider).startNursing(side);
    } catch (_) {
      if (messenger.mounted) {
        messenger.showSnackBar(SnackBar(content: Text(l10n.nursingError)));
      }
    }
  }
}

class _StartNursingSheet extends ConsumerWidget {
  const _StartNursingSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppL10n.of(context);
    final theme = Theme.of(context);
    final last = ref.watch(lastNursingSideProvider).valueOrNull;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: AppColors.mutedText(theme.brightness),
    );

    String label(NursingSide side) =>
        side == NursingSide.left ? l10n.feedSideLeft : l10n.feedSideRight;

    Widget start(NursingSide side) => Expanded(
      child: FilledButton.icon(
        key: Key('nursing_start_${side.name}'),
        onPressed: () {
          if (ModalRoute.of(context)?.isCurrent == true) {
            Navigator.pop(context, side);
          }
        },
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 18),
        ),
        icon: const Icon(Icons.play_arrow_rounded),
        label: SegmentLabel(label(side)),
      ),
    );

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.nursingTimerTitle, style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(l10n.nursingChooseSide, style: muted),
            if (last != null) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(Icons.history_rounded, size: 18, color: muted?.color),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${l10n.nursingLastSide} · ${label(last)}',
                      style: theme.textTheme.labelLarge,
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 20),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  start(NursingSide.left),
                  const SizedBox(width: 12),
                  start(NursingSide.right),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
