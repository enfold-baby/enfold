import 'package:enfold/features/logs/models/care_trends.dart';
import 'package:enfold/features/today/models/care_log_details.dart';
import 'package:enfold/features/today/models/care_log_entry.dart';
import 'package:enfold/features/today/models/log_type.dart';
import 'package:enfold/features/today/models/nursing_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 17, 15, 30);
  CareLogEntry log(
    LogType type,
    CareLogDetails details, {
    DateTime? at,
    bool deleted = false,
  }) => CareLogEntry(
    id: 'log',
    type: type,
    loggedAt: at ?? now,
    pendingSync: true,
    details: details,
    deletedAt: deleted ? now : null,
  );
  CareLogEntry sleep(DateTime start, [DateTime? end]) => log(
    LogType.sleep,
    CareLogDetails(
      sleepStart: start,
      sleepEnd: end,
      sleepInProgress: end == null,
    ),
    at: end ?? start,
  );
  CareTrends series(List<CareLogEntry> logs, {int count = 7}) =>
      CareTrends.calculate(logs, now: now, count: count);
  int minutes(int count) => Duration(minutes: count).inMilliseconds;

  test(
    'sleep is clipped to each local day, overlaps merged and active time counted',
    () {
      final data = series([
        sleep(DateTime(2026, 12, 16, 22), DateTime(2026, 12, 17, 8)),
        sleep(DateTime(2026, 12, 17, 7, 30), DateTime(2026, 12, 17, 9)),
        sleep(DateTime(2026, 12, 17, 12), DateTime(2026, 12, 17, 13)),
        sleep(DateTime(2026, 12, 17, 15)),
      ]);
      expect(data.days[5][TrendMetric.sleep], minutes(120));
      expect(data.days.last[TrendMetric.sleep], minutes(630));
      expect(data.totals[TrendMetric.night], minutes(540));
      expect(data.totals[TrendMetric.naps], 1);
      expect(data.meanSleep, const Duration(hours: 6));
      expect(data.recordedDays(TrendMetric.sleep), 2);
      expect(data.days.first[TrendMetric.sleep], isNull);
    },
  );

  test(
    'the left boundary includes only the overlap and handles legacy duration-only sleep',
    () {
      final data = series([
        sleep(DateTime(2026, 12, 10, 20), DateTime(2026, 12, 11, 1)),
        log(LogType.sleep, const CareLogDetails(durationMinutes: 45)),
        sleep(DateTime(2026, 12, 19)),
        sleep(DateTime(2026, 12, 17, 12), DateTime(2026, 12, 17, 11)),
      ]);
      expect(data.days.first[TrendMetric.sleep], minutes(60));
      expect(data.totals[TrendMetric.sleep], minutes(105));
      expect(data.totals[TrendMetric.naps], 1);
    },
  );

  test(
    '30 calendar days include a clock change without skipping or duplicating a date',
    () {
      final end = DateTime(2026, 4, 2, 8);
      final start = DateTime(2026, 3, 28, 22);
      final wake = DateTime(2026, 3, 29, 8);
      final data = CareTrends.calculate(
        [sleep(start, wake)],
        now: end,
        count: 30,
      );
      expect(data.days.first.date, DateTime(2026, 3, 4));
      expect(data.days.map((d) => d.date).toSet().length, 30);
      expect(
        data.totals[TrendMetric.sleep],
        wake.difference(start).inMilliseconds,
      );
      expect(
        data.totals[TrendMetric.night],
        DateTime(2026, 3, 29, 7).difference(start).inMilliseconds,
      );
    },
  );

  test(
    'finished nursing keeps seconds and sides without duplicating combined or paused time',
    () {
      final start = now.subtract(const Duration(minutes: 10));
      final left = NursingSession.start(NursingSide.left, start);
      final paused = left.apply(
        NursingAction.pause,
        start.add(const Duration(seconds: 45)),
      );
      final finished = paused
          .apply(
            NursingAction.switchSide,
            start.add(const Duration(minutes: 6)),
          )
          .apply(NursingAction.resume, start.add(const Duration(minutes: 6)))
          .apply(NursingAction.finish, now);
      final data = series([
        for (final timer in [left, paused, finished])
          log(LogType.feed, CareLogDetails.fromNursing(timer)),
        log(
          LogType.feed,
          const CareLogDetails(
            feedMode: 'breast',
            breastSide: 'both',
            feedDurationMinutes: 8,
          ),
        ),
        log(
          LogType.feed,
          const CareLogDetails(
            feedMode: 'breast',
            breastSide: 'left',
            feedDurationMinutes: 3,
          ),
        ),
        log(
          LogType.feed,
          const CareLogDetails(
            feedMode: 'breast',
            breastDelivery: 'pumped',
            bottleMl: 120,
            feedDurationMinutes: 9,
          ),
        ),
        log(
          LogType.feed,
          const CareLogDetails(feedMode: 'formula', bottleMl: 90),
        ),
        log(
          LogType.feed,
          const CareLogDetails(feedMode: 'bottle', bottleMl: 60),
        ),
      ]);
      expect(data.totals[TrendMetric.feeds], 6);
      expect(data.totals[TrendMetric.bottle], 270);
      expect(data.totals[TrendMetric.left], minutes(3) + 45000);
      expect(data.totals[TrendMetric.right], minutes(4));
      expect(data.totals[TrendMetric.unspecified], minutes(8));
      expect(data.totals[TrendMetric.nursing], minutes(15) + 45000);
    },
  );

  test('each diaper has one category, missing flags stay unspecified', () {
    final data = series([
      for (final d in const [
        CareLogDetails(wet: true),
        CareLogDetails(dirty: true),
        CareLogDetails(wet: true, dirty: true),
        CareLogDetails(),
      ])
        log(LogType.diaper, d),
    ]);
    expect(data.totals[TrendMetric.diapers], 4);
    for (final metric in [
      TrendMetric.wet,
      TrendMetric.dirty,
      TrendMetric.mixed,
      TrendMetric.unspecifiedDiaper,
    ]) {
      expect(data.totals[metric], 1);
    }
  });

  test(
    'pumping, bottle feeds and tummy time are separate, missing measurements stay absent',
    () {
      final data = series([
        log(LogType.feed, const CareLogDetails(feedMode: 'formula')),
        log(LogType.pumping, const CareLogDetails(bottleMl: 150)),
        log(LogType.pumping, const CareLogDetails(bottleMl: 30)),
        log(LogType.tummyTime, const CareLogDetails(durationMinutes: 8)),
        log(LogType.tummyTime, const CareLogDetails(durationMinutes: 10)),
        log(LogType.medication, const CareLogDetails(bottleMl: 50)),
      ]);
      expect(data.totals[TrendMetric.feeds], 1);
      expect(data.totals[TrendMetric.bottle], isNull);
      expect(data.totals[TrendMetric.pumps], 2);
      expect(data.totals[TrendMetric.milk], 180);
      expect(data.totals[TrendMetric.tummySessions], 2);
      expect(data.totals[TrendMetric.tummy], minutes(18));
    },
  );

  test(
    'exclude deleted, future and out-of-range entries, keep offline changes',
    () {
      final logs = [
        log(LogType.feed, CareLogDetails.empty, deleted: true),
        log(
          LogType.feed,
          CareLogDetails.empty,
          at: now.add(const Duration(minutes: 2)),
        ),
        log(
          LogType.feed,
          CareLogDetails.empty,
          at: DateTime(2026, 11, 17, 23, 59),
        ),
        log(LogType.feed, CareLogDetails.empty, at: DateTime(2026, 11, 18)),
      ];
      expect(series(logs).totals, isEmpty);
      expect(series(logs, count: 30).totals[TrendMetric.feeds], 1);
    },
  );
}
