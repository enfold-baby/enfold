import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/datetime/calendar_day.dart';
import '../../../core/datetime/clock_format.dart';
import '../../../core/datetime/log_date_bounds.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../services/auth/auth_providers.dart';
import '../../../services/sync/sync_providers.dart';
import '../../../widgets/bloom_surface.dart';
import '../../../widgets/sync_refresh.dart';
import '../../settings/providers/time_format_providers.dart';
import '../../settings/providers/units_providers.dart';
import '../../today/models/log_type.dart';
import '../../today/providers/today_log_provider.dart';
import '../models/daily_timeline.dart';
import '../providers/timeline_provider.dart';
import 'active_nursing_banner.dart';
import 'log_entry_actions.dart';
import 'timeline_chart.dart';

class TimelineView extends ConsumerStatefulWidget {
  const TimelineView({super.key});

  @override
  ConsumerState<TimelineView> createState() => _TimelineViewState();
}

class _TimelineViewState extends ConsumerState<TimelineView> {
  DateTime? _date; // null follows Today through midnight
  LogType? _filter;
  Timer? _syncTimer;
  Timer? _clock;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refresh();
    });
  }

  void _refresh() {
    setState(() {});
    _syncTimer?.cancel();
    unawaited(
      ref.read(syncActionsProvider).syncIfSignedIn(historyStart: _date),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (TickerMode.valuesOf(context).enabled) {
      _scheduleTick();
    } else {
      _clock?.cancel();
      _clock = null;
    }
  }

  // Keep the current-time marker and live durations aligned with the clock.
  void _scheduleTick() {
    _clock?.cancel();
    final now = DateTime.now();
    final remaining = Duration(
      milliseconds: 60000 - now.millisecondsSinceEpoch % 60000,
    );
    _clock = Timer(remaining, () {
      setState(() {});
      _scheduleTick();
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    _syncTimer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  void _select(DateTime date) {
    final today = ref.read(currentCalendarDayProvider);
    setState(() {
      _filter = null;
      _date = date.isBefore(today) ? date : null;
    });
    // Browse local history immediately. Fetch older changes once navigation
    // settles, without widening the normal partner polling window.
    _syncTimer?.cancel();
    if (_date != null) {
      _syncTimer = Timer(const Duration(milliseconds: 450), _refresh);
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(currentCalendarDayProvider);
    final first = LogDateBounds.firstDate(today);
    final chosen = LogDateBounds.clampInitial(_date ?? today, now: today);
    final day = chosen.isBefore(today) ? chosen : today;
    final l10n = AppL10n.of(context);
    final date = day == today
        ? '${l10n.navToday} · ${DateFormat.MMMd(l10n.localeName).format(day)}'
        : DateFormat.yMMMd(l10n.localeName).format(day);
    final logs = ref.watch(timelineEntriesProvider(day));
    final nursing = day == today
        ? ref.watch(openNursingProvider).valueOrNull
        : null;
    final failed = ref.watch(lastSyncResultProvider)?.ok == false;
    final now = DateTime.now();
    final data = DailyTimeline.forDay(
      day,
      logs.valueOrNull ?? const [],
      now: now,
    );
    final filter = data.items.any((i) => i.entry.type == _filter)
        ? _filter
        : null;
    final visible = filter == null
        ? data.items
        : data.items.where((i) => i.entry.type == filter).toList();
    final use24Hour = ref.watch(use24HourTimeProvider).valueOrNull ?? false;
    final clock = ClockFormat.time(
      use24Hour: use24Hour,
      locale: l10n.localeName,
    );
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.mutedText(theme.brightness),
    );

    final overview = Column(
      children: [
        if (failed)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(l10n.trendsOffline, style: muted),
          ),
        if (nursing != null && nursing.loggedAt.isBefore(day))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ActiveNursingBanner(entry: nursing),
          ),
        BloomSurface(
          padding: const EdgeInsets.fromLTRB(10, 14, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (logs.hasError)
                Text(l10n.logsLoadFailed)
              else if (!logs.hasValue)
                const Center(child: CircularProgressIndicator())
              else if (data.items.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      Icon(
                        Icons.event_note_rounded,
                        size: 32,
                        color: AppColors.accent(theme.brightness),
                      ),
                      const SizedBox(height: 10),
                      Text(l10n.timelineEmpty, textAlign: TextAlign.center),
                    ],
                  ),
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Wrap(
                    alignment: day == today
                        ? WrapAlignment.spaceBetween
                        : WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 10,
                    children: [
                      Text(
                        l10n.timelineCount(visible.length),
                        style: theme.textTheme.titleMedium,
                      ),
                      if (day == today)
                        Text(
                          '${l10n.timelineNow} · ${clock.format(now)}',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: AppColors.readableInk(
                              AppColors.bloomDeep,
                              theme.brightness,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                TimelineChart(
                  timeline: data,
                  now: now,
                  use24Hour: use24Hour,
                  selected: filter,
                  onSelect: (type) => setState(() => _filter = type),
                ),
                if (filter != null)
                  TextButton.icon(
                    icon: const Icon(Icons.close, size: 16),
                    onPressed: () => setState(() => _filter = null),
                    label: Text(
                      '${filter.label(l10n)} · ${l10n.timelineShowAll}',
                    ),
                  )
                else if (data.items.any(
                  (i) => i.entry.type != data.items.first.entry.type,
                ))
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      l10n.timelineHint,
                      style: muted,
                      textAlign: TextAlign.center,
                    ),
                  ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
      ],
    );

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              IconButton(
                tooltip: l10n.trendsPrevious,
                onPressed: day.isAfter(first)
                    ? () => _select(DateTime(day.year, day.month, day.day - 1))
                    : null,
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: Tooltip(
                  message: l10n.timelinePickDay,
                  child: TextButton.icon(
                    key: const Key('timeline_date'),
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: day,
                        firstDate: first,
                        lastDate: today,
                      );
                      if (mounted && picked != null) _select(picked);
                    },
                    icon: const Icon(Icons.calendar_today_outlined, size: 18),
                    label: Text(date, textAlign: TextAlign.center),
                  ),
                ),
              ),
              IconButton(
                tooltip: l10n.trendsNext,
                onPressed: day == today
                    ? null
                    : () => _select(calendarDayEnd(day)),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
              if (day != today)
                IconButton(
                  tooltip: l10n.navToday,
                  onPressed: () => _select(today),
                  icon: const Icon(Icons.today_rounded),
                ),
            ],
          ),
        ),
        Expanded(
          child: SyncRefresh(
            indicatorKey: const Key('timeline_pull_to_refresh'),
            historyStart: day,
            child: ListView.builder(
              key: ValueKey(day),
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
              itemCount: visible.length + 1,
              itemBuilder: (context, index) {
                if (index > 0) {
                  return _Entry(
                    item: visible[index - 1],
                    clock: clock,
                    now: now,
                    first: index == 1,
                    last: index == visible.length,
                  );
                }
                return overview;
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _Entry extends ConsumerWidget {
  const _Entry({
    required this.item,
    required this.clock,
    required this.now,
    required this.first,
    required this.last,
  });

  final TimelineItem item;
  final DateFormat clock;
  final DateTime now;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entry = item.entry;
    final type = entry.type;
    final l10n = AppL10n.of(context);
    final theme = Theme.of(context);
    final muted = AppColors.mutedText(theme.brightness);
    final ink = AppColors.readableInk(type.color, theme.brightness);
    final session = ref.watch(authSessionProvider).valueOrNull;
    final author = entry.loggedByLabel(
      l10n,
      currentUserId: session?.user.id,
      showAttribution: session != null,
    );
    final imperial = ref.watch(useImperialUnitsProvider).valueOrNull ?? false;
    final end = item.end;
    final overnight = end != null && !DateUtils.isSameDay(item.start, end);
    final date = DateFormat.MMMd(l10n.localeName);
    String stamp(DateTime time) => overnight
        ? '${date.format(time)}, ${clock.format(time)}'
        : clock.format(time);
    final time = [
      stamp(item.start),
      if (item.active) l10n.timelineNow else if (end != null) stamp(end),
    ].join(' – ');
    final nursing = entry.details.nursing;
    final detail = [
      if (nursing != null && nursing.inProgress) ...[
        l10n.nursingTitle,
        if (nursing.paused) l10n.nursingPaused,
        ClockFormat.shortDuration(l10n, nursing.at(now).total.inMinutes),
        if (entry.note.isNotEmpty) entry.note,
      ] else ...[
        ?entry.detailSummary(l10n, useImperial: imperial),
        if (item.active)
          ClockFormat.shortDuration(l10n, now.difference(item.start).inMinutes),
      ],
      ?author,
    ].join(' · ');
    return InkWell(
      key: Key('timeline_entry_${entry.id}'),
      borderRadius: BorderRadius.circular(14),
      onTap: () => item.active
          ? context.push(AppRoutes.logList(type))
          : showLogEntryActions(context, ref, entry),
      child: Stack(
        children: [
          Positioned(
            top: first ? 26 : 0,
            bottom: last ? null : 0,
            height: last ? (first ? 0 : 26) : null,
            left: 25,
            child: Container(width: 2, color: muted.withValues(alpha: .18)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 4, 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: Color.alphaBlend(
                    ink.withValues(alpha: .16),
                    theme.scaffoldBackgroundColor,
                  ),
                  child: Icon(type.icon, size: 20, color: ink),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Text(
                            type.label(l10n),
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            time,
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: muted,
                            ),
                          ),
                        ],
                      ),
                      if (detail.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          detail,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: muted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: muted, size: 20),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
