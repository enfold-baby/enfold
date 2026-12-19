import '../../../core/datetime/calendar_day.dart';
import '../../today/models/care_log_entry.dart';
import '../../today/models/log_type.dart';
import '../../today/models/today_summary.dart';

enum TrendUnit { count, milliseconds, milliliters }

enum TrendMetric {
  sleep(TrendUnit.milliseconds),
  night(TrendUnit.milliseconds),
  naps,
  feeds,
  bottle(TrendUnit.milliliters),
  nursing(TrendUnit.milliseconds),
  left(TrendUnit.milliseconds),
  right(TrendUnit.milliseconds),
  unspecified(TrendUnit.milliseconds),
  diapers,
  wet,
  dirty,
  mixed,
  unspecifiedDiaper,
  milk(TrendUnit.milliliters),
  pumps,
  tummy(TrendUnit.milliseconds),
  tummySessions,
  solidMeals;

  const TrendMetric([this.unit = TrendUnit.count]);
  final TrendUnit unit;
}

const trendGroups = {
  LogType.sleep: [TrendMetric.sleep, TrendMetric.night, TrendMetric.naps],
  LogType.feed: [
    TrendMetric.feeds,
    TrendMetric.bottle,
    TrendMetric.nursing,
    TrendMetric.left,
    TrendMetric.right,
    TrendMetric.unspecified,
  ],
  LogType.diaper: [
    TrendMetric.diapers,
    TrendMetric.wet,
    TrendMetric.dirty,
    TrendMetric.mixed,
    TrendMetric.unspecifiedDiaper,
  ],
  LogType.pumping: [TrendMetric.milk, TrendMetric.pumps],
  LogType.solids: [TrendMetric.solidMeals],
  LogType.tummyTime: [TrendMetric.tummy, TrendMetric.tummySessions],
};

/// A missing measurement stays null. For example, a feed without a bottle
/// amount is a feed, but doesn't count as a measured bottle of zero ml.
class TrendDay {
  TrendDay(this.date);
  final DateTime date;
  final _values = <TrendMetric, int>{};

  int? operator [](TrendMetric key) => _values[key];

  void _add(TrendMetric metric, [int value = 1]) {
    _values[metric] = (_values[metric] ?? 0) + value;
  }

  void _record(CareLogEntry entry) {
    final details = entry.details;
    final ml = details.bottleMl;
    switch (entry.type) {
      case LogType.feed:
        final timer = details.nursing;
        if (timer?.inProgress == true) return;
        _add(TrendMetric.feeds);
        if (timer != null) {
          _add(TrendMetric.nursing, timer.total.inMilliseconds);
          _add(TrendMetric.left, timer.left.inMilliseconds);
          _add(TrendMetric.right, timer.right.inMilliseconds);
        } else if (details.feedMode == 'breast' &&
            details.breastDelivery != 'pumped') {
          final minutes = details.feedDurationMinutes;
          if (minutes == null || minutes <= 0) return;
          final time = Duration(minutes: minutes).inMilliseconds;
          _add(TrendMetric.nursing, time);
          // A combined manual duration can't be split reliably.
          _add(switch (details.breastSide) {
            'left' => TrendMetric.left,
            'right' => TrendMetric.right,
            _ => TrendMetric.unspecified,
          }, time);
        } else if (ml != null && ml > 0) {
          _add(TrendMetric.bottle, ml);
        }
      case LogType.diaper:
        _add(TrendMetric.diapers);
        if (details.wet == true || details.dirty == true) {
          for (final kind in [
            TrendMetric.wet,
            TrendMetric.dirty,
            TrendMetric.mixed,
          ]) {
            _values.putIfAbsent(kind, () => 0);
          }
        }
        _add(switch ((details.wet == true, details.dirty == true)) {
          (true, true) => TrendMetric.mixed,
          (true, false) => TrendMetric.wet,
          (false, true) => TrendMetric.dirty,
          _ => TrendMetric.unspecifiedDiaper,
        });
      case LogType.pumping:
        _add(TrendMetric.pumps);
        if (ml != null && ml > 0) _add(TrendMetric.milk, ml);
      case LogType.solids:
        _add(TrendMetric.solidMeals);
      case LogType.tummyTime:
        _add(TrendMetric.tummySessions);
        final minutes = details.durationMinutes;
        if (minutes != null && minutes > 0) {
          _add(TrendMetric.tummy, Duration(minutes: minutes).inMilliseconds);
        }
      case LogType.sleep:
      case LogType.medication:
        break;
    }
  }

  void _sleep(DateTime start, DateTime end) {
    final morning = DateTime(
      date.year,
      date.month,
      date.day,
      CareTrends.morning,
    );
    final evening = DateTime(
      date.year,
      date.month,
      date.day,
      CareTrends.evening,
    );
    final total = end.difference(start);
    final lightStart = start.isBefore(morning) ? morning : start;
    final lightEnd = end.isAfter(evening) ? evening : end;
    final daytime = lightEnd.isAfter(lightStart)
        ? lightEnd.difference(lightStart)
        : Duration.zero;
    _values.putIfAbsent(TrendMetric.naps, () => 0);
    _add(TrendMetric.sleep, total.inMilliseconds);
    _add(TrendMetric.night, (total - daytime).inMilliseconds);
  }
}

class CareTrends {
  static const morning = 7;
  static const evening = 19;
  static const maxDays = 30;

  CareTrends._(this.days, this.meanSleep);
  final List<TrendDay> days;

  /// Unclipped length of completed sleeps ending in the period.
  final Duration? meanSleep;

  static DateTime startDate(DateTime today, int count) =>
      DateTime(today.year, today.month, today.day - count + 1);

  factory CareTrends.calculate(
    Iterable<CareLogEntry> entries, {
    required DateTime now,
    required int count,
  }) {
    final start = startDate(now.toLocal(), count);
    final days = <DateTime, TrendDay>{};
    for (var i = 0; i < count; i++) {
      final date = DateTime(start.year, start.month, start.day + i);
      days[date] = TrendDay(date);
    }
    final sleeps = <({DateTime start, DateTime end, bool active})>[];
    for (final entry in entries) {
      if (entry.deletedAt != null) continue;
      if (entry.type != LogType.sleep) {
        if (!entry.loggedAt.isAfter(now)) {
          days[calendarDayStart(entry.loggedAt.toLocal())]?._record(entry);
        }
        continue;
      }
      final span = TodaySummary.sleepInterval(entry, now);
      if (span == null) continue;
      final end = span.end.isAfter(now) ? now : span.end;
      if (end.isAfter(start) && end.isAfter(span.start)) {
        sleeps.add((
          start: span.start.toLocal(),
          end: end.toLocal(),
          active:
              entry.details.sleepInProgress == true || span.end.isAfter(now),
        ));
      }
    }

    // Merge overlapping records before clipping to local midnights. Two
    // caregivers may have logged the same nap while offline.
    sleeps.sort((a, b) => a.start.compareTo(b.start));
    var completed = 0;
    var duration = Duration.zero;
    var i = 0;
    while (i < sleeps.length) {
      final first = sleeps[i++];
      var end = first.end;
      var active = first.active;
      while (i < sleeps.length && sleeps[i].start.isBefore(end)) {
        final next = sleeps[i++];
        if (next.end.isAfter(end)) end = next.end;
        active |= next.active;
      }
      if (!active) {
        completed++;
        duration += end.difference(first.start);
      }
      if (!active &&
          first.start.hour >= morning &&
          first.start.hour < evening) {
        days[calendarDayStart(first.start)]?._add(TrendMetric.naps);
      }
      var cursor = first.start.isBefore(start) ? start : first.start;
      while (cursor.isBefore(end)) {
        final date = calendarDayStart(cursor);
        final midnight = calendarDayEnd(date);
        final stop = end.isBefore(midnight) ? end : midnight;
        days[date]?._sleep(cursor, stop);
        cursor = stop;
      }
    }
    return CareTrends._(
      days.values.toList(),
      completed == 0 ? null : duration ~/ completed,
    );
  }

  late final totals = <TrendMetric, int>{
    for (final metric in TrendMetric.values)
      if (days.any((day) => day[metric] != null))
        metric: days.fold<int>(0, (sum, day) => sum + (day[metric] ?? 0)),
  };

  int recordedDays(TrendMetric metric) =>
      days.where((day) => day[metric] != null).length;
}
