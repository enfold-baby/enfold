import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/datetime/clock_format.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../services/auth/auth_providers.dart';
import '../../../widgets/bloom_surface.dart';
import '../../../widgets/segment_label.dart';
import '../../settings/providers/time_format_providers.dart';
import '../../today/models/care_log_entry.dart';
import '../../today/models/nursing_session.dart';
import '../../today/providers/today_log_provider.dart';

class ActiveNursingBanner extends ConsumerStatefulWidget {
  const ActiveNursingBanner({super.key, required this.entry});

  final CareLogEntry entry;

  @override
  ConsumerState<ActiveNursingBanner> createState() =>
      _ActiveNursingBannerState();
}

class _ActiveNursingBannerState extends ConsumerState<ActiveNursingBanner> {
  Timer? _timer;
  late final AppLifecycleListener _lifecycle;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
  }

  void _refresh() => setState(() {});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedule();
  }

  @override
  void didUpdateWidget(ActiveNursingBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    _schedule();
  }

  void _schedule() {
    if (TickerMode.valuesOf(context).enabled &&
        widget.entry.details.nursing?.runningSince != null) {
      _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _act(NursingAction action) async {
    if (_busy) return;
    final entry = widget.entry;
    final l10n = AppL10n.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (action == NursingAction.discard) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(l10n.nursingDiscardTitle),
          content: Text(l10n.nursingDiscardBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l10n.commonCancel),
            ),
            FilledButton(
              key: const Key('nursing_confirm_discard'),
              onPressed: () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.bloomDeep,
                foregroundColor: AppColors.cream,
              ),
              child: Text(l10n.nursingDiscard),
            ),
          ],
        ),
      );
      if (!mounted || discard != true || entry.id != widget.entry.id) return;
    }

    final router = GoRouter.maybeOf(context);
    setState(() => _busy = true);
    try {
      final changed = await ref
          .read(careLogActionsProvider)
          .changeNursing(entry.id, action);
      if (!changed || !messenger.mounted || action != NursingAction.finish) {
        return;
      }
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l10n.logTypeFeedLogged),
            persist: false,
            duration: const Duration(seconds: 6),
            action: router == null
                ? null
                : SnackBarAction(
                    label: l10n.logActionsEdit,
                    textColor: AppColors.nightAccent,
                    onPressed: () =>
                        router.push(AppRoutes.logEdit(entry.type, entry.id)),
                  ),
          ),
        );
    } catch (_) {
      if (messenger.mounted) {
        messenger.showSnackBar(SnackBar(content: Text(l10n.nursingError)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final session = entry.details.nursing!.at(DateTime.now());
    final userId = ref.watch(authSessionProvider).valueOrNull?.user.id;
    final owner =
        entry.loggedByUserId == null || entry.loggedByUserId == userId;
    final l10n = AppL10n.of(context);
    final theme = Theme.of(context);
    final colors = theme.brightness;
    final use24Hour = ref.watch(use24HourTimeProvider).valueOrNull ?? false;
    final started = ClockFormat.formatTime(
      entry.loggedAt,
      use24Hour: use24Hour,
    );
    final status = [
      if (!owner) entry.loggedByLabel(l10n),
      if (session.paused) l10n.nursingPaused,
      l10n.nursingStarted(started),
    ].join(' · ');
    final ink = AppColors.readableInk(AppColors.sageDeep, colors);
    const numbers = [FontFeature.tabularFigures()];
    final switchSide = owner && !_busy
        ? () => _act(NursingAction.switchSide)
        : null;

    Widget sideTile(NursingSide side) {
      final selected = session.side == side;
      final left = side == NursingSide.left;
      final textColor = selected ? AppColors.cream : ink;
      final radius = BorderRadius.circular(16);
      return Expanded(
        child: Semantics(
          selected: selected,
          button: owner && !selected,
          hint: owner && !selected ? l10n.nursingSwitch : null,
          child: Material(
            color: selected
                ? AppColors.sageDeep
                : AppColors.cardSurface(colors),
            borderRadius: radius,
            child: InkWell(
              key: Key('nursing_side_${side.name}'),
              borderRadius: radius,
              onTap: selected ? null : switchSide,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 10,
                  horizontal: 4,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (selected)
                          Icon(
                            session.paused
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            color: textColor,
                            size: 16,
                          ),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              left ? l10n.feedSideLeft : l10n.feedSideRight,
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: textColor,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        ClockFormat.timer(left ? session.left : session.right),
                        key: Key('nursing_elapsed_${side.name}'),
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: textColor,
                          fontFeatures: numbers,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return BloomSurface(
      color: colors == Brightness.dark
          ? AppColors.nightCard
          : AppColors.sageMist,
      borderColor: AppColors.sage.withValues(alpha: 0.26),
      padding: const EdgeInsets.all(16),
      child: Column(
        key: const Key('nursing_banner'),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.nursingTitle, style: theme.textTheme.titleMedium),
                    Text(
                      status,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.mutedText(colors),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * .25,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    ClockFormat.timer(session.total),
                    key: const Key('nursing_elapsed_total'),
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontFeatures: numbers,
                    ),
                  ),
                ),
              ),
              if (owner)
                IconButton(
                  key: const Key('nursing_discard'),
                  onPressed: _busy ? null : () => _act(NursingAction.discard),
                  tooltip: l10n.nursingDiscard,
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
            ],
          ),
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                sideTile(NursingSide.left),
                if (owner)
                  IconButton(
                    key: const Key('nursing_switch'),
                    tooltip: l10n.nursingSwitch,
                    color: ink,
                    onPressed: switchSide,
                    icon: const Icon(Icons.swap_horiz_rounded),
                  )
                else
                  const SizedBox(width: 12),
                sideTile(NursingSide.right),
              ],
            ),
          ),
          if (owner) ...[
            const SizedBox(height: 12),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('nursing_pause_resume'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 12,
                        ),
                      ),
                      onPressed: _busy
                          ? null
                          : () => _act(
                              session.paused
                                  ? NursingAction.resume
                                  : NursingAction.pause,
                            ),
                      icon: Icon(
                        session.paused
                            ? Icons.play_arrow_rounded
                            : Icons.pause_rounded,
                        size: 19,
                      ),
                      label: SegmentLabel(
                        session.paused ? l10n.nursingResume : l10n.nursingPause,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      key: const Key('nursing_finish'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 12,
                        ),
                      ),
                      onPressed: _busy
                          ? null
                          : () => _act(NursingAction.finish),
                      icon: const Icon(Icons.check_rounded, size: 19),
                      label: SegmentLabel(l10n.nursingFinish),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
