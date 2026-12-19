import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/datetime/clock_format.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/units/volume_units.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../services/sync/sync_providers.dart';
import '../../../widgets/bloom_surface.dart';
import '../../../widgets/segment_label.dart';
import '../../settings/providers/time_format_providers.dart';
import '../../settings/providers/units_providers.dart';
import '../../settings/widgets/partner_section.dart';
import '../../today/models/care_log_entry.dart';
import '../../today/models/log_type.dart';
import '../models/partner_handover.dart';
import '../providers/handover_providers.dart';

String _time(DateTime value, DateTime now, bool use24Hour) =>
    DateUtils.isSameDay(value, now)
    ? ClockFormat.formatTime(value, use24Hour: use24Hour)
    : ClockFormat.formatWeekdayDateAndTime(value, use24Hour: use24Hour);

String _activity(CareLogEntry entry, AppL10n l10n, bool imperial) {
  final session = entry.details.nursing;
  if (session != null && session.inProgress) {
    return session.paused ? l10n.handoverNursingPaused : l10n.handoverNursing;
  }
  final summary = entry.details.summarize(
    l10n,
    entry.type,
    useImperial: imperial,
  );
  return [entry.type.label(l10n), if (summary.isNotEmpty) summary].join(' · ');
}

Future<void> showPartnerHandover(BuildContext context, HandoverAccess access) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _HandoverSheet(accessKey: access.key),
    );

class PartnerHandoverCard extends ConsumerWidget {
  const PartnerHandoverCard({
    super.key,
    required this.handover,
    required this.access,
  });

  final PartnerHandover handover;
  final HandoverAccess access;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppL10n.of(context);
    final now = handover.reviewed.at!;
    final use24Hour = ref.watch(use24HourTimeProvider).valueOrNull ?? false;
    final previous = handover.previous.at;
    final latestNote = handover.unread
        .where((e) => e.note.trim().isNotEmpty)
        .firstOrNull;
    final ink = AppColors.readableInk(AppColors.sageDeep, theme.brightness);

    return BloomSurface(
      key: const Key('partner_handover_card'),
      color: theme.brightness == Brightness.dark
          ? AppColors.nightCard
          : AppColors.sageMist,
      borderColor: AppColors.sage.withValues(alpha: .22),
      radius: 26,
      padding: const EdgeInsets.all(18),
      onTap: () => showPartnerHandover(context, access),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  previous == null ||
                          previous.isBefore(
                            now.subtract(PartnerHandover.window),
                          )
                      ? l10n.handoverDay
                      : l10n.handoverChecked(_time(previous, now, use24Hour)),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Icon(Icons.arrow_forward_rounded, color: ink, size: 20),
            ],
          ),
          Text(l10n.handoverAway, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 8),
          _Totals(entries: handover.unread, now: now),
          if (latestNote != null) ...[
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                color: AppColors.cardSurface(
                  theme.brightness,
                ).withValues(alpha: .8),
                borderRadius: BorderRadius.circular(14),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${latestNote.loggedByLabel(l10n)}  ',
                      style: TextStyle(fontWeight: FontWeight.w900, color: ink),
                    ),
                    TextSpan(text: latestNote.note.trim()),
                  ],
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ],
          const SizedBox(height: 10),
          _SyncLine(now: now, cached: access.cached),
        ],
      ),
    );
  }
}

class _Totals extends ConsumerWidget {
  const _Totals({required this.entries, required this.now});

  final List<CareLogEntry> entries;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppL10n.of(context);
    final theme = Theme.of(context);
    final imperial = ref.watch(useImperialUnitsProvider).valueOrNull ?? false;
    final counts = HandoverSummary(entries, now);

    Widget line(LogType type, List<String> text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(
            type.icon,
            size: 19,
            color: AppColors.readableInk(type.color, theme.brightness),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text.join(' · '),
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );

    return Column(
      children: [
        if (counts.sleepsLogged > 0)
          line(LogType.sleep, [
            if (counts.sleepMinutes > 0)
              l10n.todaySleptFor(
                ClockFormat.shortDuration(l10n, counts.sleepMinutes),
              )
            else if (!counts.sleeping)
              l10n.handoverSleep(counts.sleepsLogged),
            if (counts.sleeping) l10n.activeSleepTitle,
          ]),
        if (counts.feeds > 0 || counts.nursingPaused != null)
          line(LogType.feed, [
            if (counts.feeds > 0) l10n.handoverFeeds(counts.feeds),
            if (counts.bottleMl > 0)
              VolumeUnits.formatBottleMl(
                counts.bottleMl,
                useImperial: imperial,
              ),
            if (counts.nursingPaused case final paused?)
              paused ? l10n.handoverNursingPaused : l10n.handoverNursing,
          ]),
        if (counts.diapers > 0)
          line(LogType.diaper, [
            l10n.handoverDiapers(counts.diapers),
            if (counts.wet > 0) l10n.handoverWet(counts.wet),
            if (counts.dirty > 0) l10n.handoverDirty(counts.dirty),
            if (counts.mixed > 0) l10n.handoverMixed(counts.mixed),
          ]),
        if (counts.medications > 0)
          line(LogType.medication, [
            l10n.handoverMedications(counts.medications),
          ]),
        if (counts.pumping > 0)
          line(LogType.pumping, [l10n.handoverPumping(counts.pumping)]),
        if (counts.solids > 0)
          line(LogType.solids, [l10n.solidsCount(counts.solids)]),
        if (counts.tummyTime > 0)
          line(LogType.tummyTime, [l10n.handoverTummy(counts.tummyTime)]),
      ],
    );
  }
}

class _SyncLine extends ConsumerWidget {
  const _SyncLine({required this.now, required this.cached});

  final DateTime now;
  final bool cached;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppL10n.of(context);
    final use24Hour = ref.watch(use24HourTimeProvider).valueOrNull ?? false;
    final synced = ref.watch(lastSuccessfulSyncProvider);
    final stale = cached || ref.watch(lastSyncResultProvider)?.ok == false;
    final theme = Theme.of(context);
    final ink = AppColors.mutedText(theme.brightness);
    return Row(
      children: [
        Icon(
          stale ? Icons.cloud_off_outlined : Icons.sync_rounded,
          size: 16,
          color: ink,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            [
              if (stale) l10n.handoverSaved,
              if (synced != null)
                l10n.handoverSynced(_time(synced, now, use24Hour))
              else if (!stale)
                l10n.todaySyncing,
            ].join(' '),
            style: theme.textTheme.labelMedium?.copyWith(color: ink),
          ),
        ),
      ],
    );
  }
}

class _HandoverSheet extends ConsumerStatefulWidget {
  const _HandoverSheet({required this.accessKey});

  final String accessKey;

  @override
  ConsumerState<_HandoverSheet> createState() => _HandoverSheetState();
}

class _HandoverSheetState extends ConsumerState<_HandoverSheet> {
  late final Timer _ticker;
  bool _showAll = false;
  bool _saving = false;
  bool _failed = false;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(
      const Duration(minutes: 1),
      (_) => setState(() {}),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final synced = ref.read(lastSuccessfulSyncProvider);
      if (ref.read(handoverProvider)?.access.cached == true ||
          synced == null ||
          ref.read(lastSyncResultProvider)?.ok == false ||
          DateTime.now().difference(synced) > const Duration(seconds: 10)) {
        _refresh();
      }
    });
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      ref.invalidate(familyInfoProvider);
      await ref.read(syncActionsProvider).syncIfSignedIn();
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _markRead(
    HandoverAccess access,
    HandoverReadState reviewed,
  ) async {
    setState(() => _saving = true);
    try {
      await markHandoverRead(ref, access, reviewed);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppL10n.of(context);
    final data = ref.watch(handoverProvider);
    if (data == null || data.access.key != widget.accessKey) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(l10n.handoverUnavailable),
        ),
      );
    }
    final now = DateTime.now();
    final handover = data.at(now);
    final hasNew = handover.unread.isNotEmpty;
    final entries = _showAll || !hasNew ? handover.all : handover.unread;
    final use24Hour = ref.watch(use24HourTimeProvider).valueOrNull ?? false;
    final imperial = ref.watch(useImperialUnitsProvider).valueOrNull ?? false;

    return SafeArea(
      top: false,
      child: FractionallySizedBox(
        heightFactor: .9,
        child: Column(
          key: const Key('partner_handover_sheet'),
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          l10n.handoverTitle,
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        key: const Key('handover_refresh'),
                        onPressed: _refreshing ? null : _refresh,
                        tooltip: l10n.settingsAccountSyncNow,
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                    ],
                  ),
                  _SyncLine(now: now, cached: data.access.cached),
                  const SizedBox(height: 16),
                  if (hasNew)
                    SegmentedButton<bool>(
                      segments: [
                        ButtonSegment(
                          value: false,
                          label: SegmentLabel(l10n.handoverNew),
                        ),
                        ButtonSegment(
                          value: true,
                          label: SegmentLabel(l10n.handoverDay),
                        ),
                      ],
                      showSelectedIcon: false,
                      selected: {_showAll},
                      onSelectionChanged: (value) =>
                          setState(() => _showAll = value.single),
                    )
                  else
                    Text(l10n.handoverDay, style: theme.textTheme.titleMedium),
                  const SizedBox(height: 14),
                  if (entries.isEmpty)
                    Text(l10n.handoverEmpty)
                  else
                    BloomSurface(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: _Totals(entries: entries, now: now),
                    ),
                  for (final entry in entries) ...[
                    const SizedBox(height: 16),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          entry.type.icon,
                          size: 20,
                          color: AppColors.readableInk(
                            entry.type.color,
                            theme.brightness,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${entry.loggedByLabel(l10n)} · ${entry.listTimeLabel(use24Hour: use24Hour, locale: l10n.localeName)}',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: AppColors.mutedText(theme.brightness),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                _activity(entry, l10n, imperial),
                                style: theme.textTheme.titleSmall,
                              ),
                              if (entry.note.trim().isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(
                                  entry.note.trim(),
                                  style: theme.textTheme.bodyMedium,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (entry != entries.last) ...[
                      const SizedBox(height: 12),
                      const Divider(height: 1),
                    ],
                  ],
                ],
              ),
            ),
            if (_failed) Text(l10n.handoverReadFailed),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: FilledButton.icon(
                key: Key(hasNew ? 'handover_mark_read' : 'handover_close'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                ),
                onPressed: _saving
                    ? null
                    : hasNew
                    ? () => _markRead(data.access, handover.reviewed)
                    : () => Navigator.pop(context),
                icon: const Icon(Icons.done_all_rounded),
                label: Text(
                  hasNew
                      ? l10n.handoverMarkRead
                      : MaterialLocalizations.of(context).closeButtonLabel,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
