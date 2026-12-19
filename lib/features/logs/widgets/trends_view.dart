import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/datetime/clock_format.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/units/volume_units.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../services/sync/sync_providers.dart';
import '../../../widgets/bloom_surface.dart';
import '../../../widgets/sync_refresh.dart';
import '../../settings/providers/time_format_providers.dart';
import '../../settings/providers/units_providers.dart';
import '../../today/models/log_type.dart';
import '../models/care_trends.dart';
import '../providers/trends_provider.dart';
import 'trend_chart.dart';

class TrendsView extends ConsumerStatefulWidget {
  const TrendsView({super.key});

  @override
  ConsumerState<TrendsView> createState() => _TrendsViewState();
}

class _TrendsViewState extends ConsumerState<TrendsView> {
  int _count = 7;
  LogType? _type;
  TrendMetric? _metric;
  DateTime? _date;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _start);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start();
    });
  }

  void _start() {
    ref.invalidate(careTrendsProvider);
    unawaited(
      ref
          .read(syncActionsProvider)
          .syncIfSignedIn(historyStart: ref.read(trendsStartProvider)),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    final entries = ref.watch(trendEntriesProvider);
    final data = ref.watch(careTrendsProvider(_count));
    final type =
        _type ??
        trendGroups.keys.firstWhere(
          (type) => trendGroups[type]!.any(data.totals.containsKey),
          orElse: () => LogType.sleep,
        );
    final metrics = trendGroups[type]!.where(data.totals.containsKey).toList();
    final selected = data.days.indexWhere((day) => day.date == _date);
    final shortDate = DateFormat.MMMd(l10n.localeName);
    final style = Theme.of(context).textTheme;
    final muted = style.bodySmall?.copyWith(
      color: AppColors.mutedText(Theme.of(context).brightness),
      fontSize: 13,
      height: 1.4,
    );
    final clock = ref.watch(use24HourTimeProvider).valueOrNull ?? false;
    String hour(int h) => ClockFormat.formatTime(
      DateTime(
        data.days.last.date.year,
        data.days.last.date.month,
        data.days.last.date.day,
        h,
      ),
      use24Hour: clock,
      locale: l10n.localeName,
    );
    final failed = ref.watch(lastSyncResultProvider)?.ok == false;
    return SyncRefresh(
      indicatorKey: const Key('trends_pull_to_refresh'),
      historyStart: ref.watch(trendsStartProvider),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 110),
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                '${shortDate.format(data.days.first.date)} – ${shortDate.format(data.days.last.date)}',
                style: style.titleMedium,
              ),
              SegmentedButton<int>(
                showSelectedIcon: false,
                style: const ButtonStyle(visualDensity: VisualDensity.compact),
                segments: [
                  ButtonSegment(
                    value: 7,
                    label: Text(l10n.logsPeriodLast7Days),
                  ),
                  ButtonSegment(
                    value: CareTrends.maxDays,
                    label: Text(l10n.logsPeriodLast30Days),
                  ),
                ],
                selected: {_count},
                onSelectionChanged: (value) => setState(() {
                  _type ??= type;
                  _count = value.single;
                  if (_date?.isBefore(
                        CareTrends.startDate(DateTime.now(), _count),
                      ) ==
                      true) {
                    _date = null;
                  }
                }),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final item in trendGroups.keys)
                Expanded(
                  child: _Category(
                    type: item,
                    selected: type == item,
                    onTap: () => setState(() {
                      _type = item;
                      _metric = null;
                    }),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (failed)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(l10n.trendsOffline, style: muted),
            ),
          if (!entries.hasValue && entries.isLoading)
            const LinearProgressIndicator()
          else if (entries.hasError || metrics.isEmpty)
            BloomSurface(
              child: Column(
                children: [
                  Icon(type.icon, size: 36, color: type.color),
                  const SizedBox(height: 12),
                  Text(
                    entries.hasError ? l10n.trendsError : l10n.trendsEmpty,
                    textAlign: TextAlign.center,
                    style: style.titleMedium,
                  ),
                  if (!entries.hasError) ...[
                    const SizedBox(height: 6),
                    Text(
                      l10n.trendsEmptyBody,
                      textAlign: TextAlign.center,
                      style: muted,
                    ),
                  ],
                ],
              ),
            )
          else ...[
            _Report(
              data: data,
              metrics: metrics,
              metric: metrics.contains(_metric) ? _metric! : metrics.first,
              imperial:
                  ref.watch(useImperialUnitsProvider).valueOrNull ?? false,
              selected: selected < 0 ? data.days.length - 1 : selected,
              onDay: (index) => setState(() => _date = data.days[index].date),
              onMetric: (value) => setState(() => _metric = value),
            ),
            const SizedBox(height: 12),
            Text(l10n.trendsHint, style: muted),
            const SizedBox(height: 8),
            Text(l10n.trendsAverageNote, style: muted),
            if (type == LogType.sleep) ...[
              const SizedBox(height: 8),
              if (data.meanSleep case final duration?)
                Text(
                  l10n.trendsMeanSleep(_time(l10n, duration.inMilliseconds)),
                  style: muted,
                ),
              Text(
                l10n.trendsSleepNote(
                  hour(CareTrends.evening),
                  hour(CareTrends.morning),
                ),
                style: muted,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _Category extends StatelessWidget {
  const _Category({
    required this.type,
    required this.selected,
    required this.onTap,
  });

  final LogType type;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final ink = AppColors.readableInk(AppColors.sageDeep, brightness);
    final radius = BorderRadius.circular(16);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? ink.withValues(alpha: .14) : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          key: ValueKey('trends_${type.name}'),
          onTap: onTap,
          borderRadius: radius,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 10),
            child: Column(
              children: [
                Icon(
                  type.icon,
                  color: selected
                      ? ink
                      : AppColors.readableInk(type.color, brightness),
                ),
                const SizedBox(height: 4),
                Text(
                  type.label(AppL10n.of(context)),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: selected ? ink : AppColors.mutedText(brightness),
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _time(AppL10n l10n, num milliseconds) {
  if (milliseconds >= Duration.millisecondsPerMinute) {
    return ClockFormat.shortDuration(
      l10n,
      (milliseconds / Duration.millisecondsPerMinute).round(),
    );
  }
  return milliseconds == 0
      ? l10n.elapsedMinutes(0)
      : l10n.elapsedSeconds((milliseconds / 1000).ceil());
}

class _Report extends StatelessWidget {
  const _Report({
    required this.data,
    required this.metrics,
    required this.metric,
    required this.imperial,
    required this.selected,
    required this.onDay,
    required this.onMetric,
  });

  final CareTrends data;
  final List<TrendMetric> metrics;
  final TrendMetric metric;
  final bool imperial;
  final int selected;
  final ValueChanged<int> onDay;
  final ValueChanged<TrendMetric> onMetric;

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    final theme = Theme.of(context);
    final ink = AppColors.readableInk(AppColors.sageDeep, theme.brightness);
    final muted = AppColors.mutedText(theme.brightness);
    final number = NumberFormat('#,##0.#', l10n.localeName);
    String format(TrendMetric key, num? value) {
      if (value == null) return '—';
      return switch (key.unit) {
        TrendUnit.milliseconds => _time(l10n, value),
        TrendUnit.count => number.format(value),
        TrendUnit.milliliters =>
          imperial
              ? '${number.format(value / VolumeUnits.mlPerFlOz)} fl oz'
              : '${number.format(value)} ml',
      };
    }

    final average = data.totals[metric]! / data.recordedDays(metric);
    final day = data.days[selected];
    final header = theme.textTheme.labelLarge?.copyWith(color: muted);
    return BloomSurface(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(metric.label(l10n), style: theme.textTheme.titleLarge),
          const SizedBox(height: 2),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text(
                format(metric, average),
                key: const Key('trend_average'),
                style: theme.textTheme.headlineLarge?.copyWith(color: ink),
              ),
              Text(l10n.trendsDaily, style: header),
            ],
          ),
          const SizedBox(height: 16),
          TrendChart(
            days: data.days,
            metric: metric,
            selected: selected,
            onSelect: onDay,
            format: (value) => format(metric, value),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
            child: Row(
              children: [
                const Spacer(flex: 4),
                Expanded(
                  flex: 3,
                  child: Text(
                    l10n.trendsDay,
                    textAlign: TextAlign.end,
                    style: header,
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    l10n.trendsTotal,
                    textAlign: TextAlign.end,
                    style: header,
                  ),
                ),
              ],
            ),
          ),
          for (final key in metrics)
            Semantics(
              selected: key == metric,
              button: true,
              child: Material(
                borderRadius: BorderRadius.circular(12),
                color: key == metric
                    ? ink.withValues(alpha: .11)
                    : Colors.transparent,
                child: InkWell(
                  key: ValueKey('metric_${key.name}'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onMetric(key),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                      child: DefaultTextStyle.merge(
                        style: TextStyle(
                          fontWeight: key == metric
                              ? FontWeight.w800
                              : FontWeight.w600,
                          color: key == metric
                              ? ink
                              : theme.colorScheme.onSurface,
                        ),
                        child: Row(
                          children: [
                            Expanded(flex: 4, child: Text(key.label(l10n))),
                            Expanded(
                              flex: 3,
                              child: Text(
                                format(key, day[key]),
                                key: ValueKey('day_${key.name}'),
                                textAlign: TextAlign.end,
                              ),
                            ),
                            Expanded(
                              flex: 3,
                              child: Text(
                                format(key, data.totals[key]),
                                key: ValueKey('total_${key.name}'),
                                textAlign: TextAlign.end,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

extension on TrendMetric {
  String label(AppL10n l10n) => switch (this) {
    TrendMetric.sleep => l10n.trendsSleep,
    TrendMetric.night => l10n.trendsNight,
    TrendMetric.naps => l10n.trendsNaps,
    TrendMetric.feeds => l10n.trendsFeeds,
    TrendMetric.bottle => l10n.trendsBottles,
    TrendMetric.nursing => l10n.nursingTitle,
    TrendMetric.left => l10n.feedSideLeft,
    TrendMetric.right => l10n.feedSideRight,
    TrendMetric.unspecified => l10n.trendsUnspecifiedSide,
    TrendMetric.diapers => l10n.trendsDiapers,
    TrendMetric.wet => l10n.quickDiaperWet,
    TrendMetric.dirty => l10n.todayDiaperDirty,
    TrendMetric.mixed => l10n.todayDiaperMixed,
    TrendMetric.unspecifiedDiaper => l10n.trendsUnspecifiedDiaper,
    TrendMetric.milk => l10n.trendsPumped,
    TrendMetric.pumps || TrendMetric.tummySessions => l10n.trendsSessions,
    TrendMetric.solidMeals => l10n.solidsMeals,
    TrendMetric.tummy => l10n.logEntryTummyTime,
  };
}
