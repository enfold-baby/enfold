import '../../../core/datetime/calendar_day.dart';
import '../../today/models/care_log_entry.dart';
import '../../today/models/log_type.dart';
import '../../today/models/today_summary.dart';

/// The list retains the original timestamps. Only the plot clips at midnight.
class TimelineItem {
  const TimelineItem(this.entry, this.start, this.end);

  final CareLogEntry entry;
  final DateTime start;
  final DateTime? end;

  bool get active =>
      entry.details.sleepInProgress == true ||
      entry.details.nursing?.inProgress == true;
}

class DailyTimeline {
  DailyTimeline._(this.day, this.until, this.items);

  final DateTime day;
  final DateTime until;
  final List<TimelineItem> items;

  // Use elapsed time between local midnights. On clock-change days the two
  // occurrences of a repeated hour have distinct positions.
  double position(DateTime time) =>
      (time.difference(day).inMicroseconds /
              until.difference(day).inMicroseconds)
          .clamp(0.0, 1.0);

  factory DailyTimeline.forDay(
    DateTime date,
    Iterable<CareLogEntry> entries, {
    required DateTime now,
  }) {
    final day = calendarDayStart(date.toLocal());
    final until = calendarDayEnd(day);
    final items = <TimelineItem>[];
    for (final entry in entries) {
      if (entry.deletedAt != null) continue;
      // Only sleep has reliable endpoints. In particular, a nursing total
      // excludes pauses, so adding it to the start would invent a finish time.
      final sleep = entry.type == LogType.sleep
          ? TodaySummary.sleepInterval(entry, now)
          : null;
      final start = (sleep?.start ?? entry.loggedAt).toLocal();
      if (!start.isBefore(until) || start.isAfter(now)) continue;
      final end = sleep?.end.toLocal();
      if (end != null && end.isAfter(start)) {
        if (end.isAfter(day)) items.add(TimelineItem(entry, start, end));
      } else if (!start.isBefore(day)) {
        items.add(TimelineItem(entry, start, null));
      }
    }
    items.sort((a, b) {
      final order = a.start.compareTo(b.start);
      return order != 0 ? order : a.entry.id.compareTo(b.entry.id);
    });
    return DailyTimeline._(day, until, items);
  }
}
