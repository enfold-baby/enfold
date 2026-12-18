import 'package:enfold/features/logs/models/daily_timeline.dart';
import 'package:enfold/features/logs/providers/timeline_provider.dart';
import 'package:enfold/features/today/models/care_log_details.dart';
import 'package:enfold/features/today/models/care_log_entry.dart';
import 'package:enfold/features/today/models/log_type.dart';
import 'package:enfold/features/today/models/nursing_session.dart';
import 'package:enfold/services/database/database_provider.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_database.dart';

void main() {
  DateTime at(int hour, [int minute = 0]) =>
      DateTime(2026, 12, 17, hour, minute);

  CareLogEntry sleep(String id, int start, int? end) => CareLogEntry(
    id: id,
    type: LogType.sleep,
    loggedAt: at(end ?? start),
    details: CareLogDetails(
      sleepStart: at(start).toUtc(),
      sleepEnd: end == null ? null : at(end).toUtc(),
      sleepInProgress: end == null,
    ),
    pendingSync: false,
  );

  test('overnight bars clip to the day and keep the original range', () {
    final entries = [
      sleep('night', 22, 30),
      sleep('nap', 12, 13),
      sleep('previous', -3, 5),
      sleep('ends at midnight', -4, 0),
      sleep('tomorrow', 24, 27),
    ];
    final view = DailyTimeline.forDay(at(8), entries, now: at(36));
    expect(view.items.map((i) => i.entry.id), ['previous', 'nap', 'night']);
    expect(view.items.first.start, at(-3));
    expect(view.items.last.end, at(30));
    expect(view.position(at(-3)), 0);
    expect(view.position(at(12)), .5);
    expect(view.position(at(22)), closeTo(22 / 24, 1e-8));
    expect(view.position(at(30)), 1);
    final next = DailyTimeline.forDay(at(24), entries, now: at(36));
    expect(next.items.map((i) => i.entry.id), ['night', 'tomorrow']);
    expect(next.position(next.items.first.end!), .25);
  });

  test(
    'open sleep grows from its actual start and legacy sleep uses duration',
    () {
      final logs = [
        sleep('open', -26, null),
        CareLogEntry(
          id: 'legacy',
          type: LogType.sleep,
          loggedAt: at(9),
          details: const CareLogDetails(durationMinutes: 45),
          pendingSync: false,
        ),
        sleep('future', 14, 15),
      ];
      final view = DailyTimeline.forDay(at(0), logs, now: at(11));
      expect(view.items.length, 2);
      expect(view.items.first.active, isTrue);
      expect(view.items.first.end, at(11));
      expect(view.items.last.start, at(8, 15));
      expect(
        DailyTimeline.forDay(at(0), logs, now: at(12)).items.first.end,
        at(12),
      );
    },
  );

  test('clock changes use local midnight boundaries and elapsed instants', () {
    // These are the two Bucharest clock changes. The test also runs under UTC.
    for (final day in [DateTime(2026, 3, 29), DateTime(2026, 10, 25)]) {
      final next = DateTime(day.year, day.month, day.day + 1);
      final timeline = DailyTimeline.forDay(day, [], now: next);
      expect(timeline.until, next);
      final hours = next.difference(day).inHours;
      for (var h = 0; h <= hours; h++) {
        expect(
          timeline.position(day.add(Duration(hours: h))),
          closeTo(h / hours, 1e-8),
        );
      }
    }
  });

  test(
    'a day watches all six types, including wake-ups after the day and live feeds',
    () async {
      final container = createTestContainer();
      addTearDown(container.dispose);
      final dao = container.read(databaseProvider).careLogDao;
      final baby = await dao.ensureDefaultBaby();
      Future<String> save(
        String type,
        int hour, [
        CareLogDetails details = CareLogDetails.empty,
      ]) => dao.insertLog(
        babyId: baby,
        type: type,
        occurredAt: at(hour),
        detailsJson: details.toJsonString(),
      );

      final nurse = NursingSession.start(
        NursingSide.left,
        at(3),
      ).apply(NursingAction.pause, at(3, 8));
      await save('feeding', 3, CareLogDetails.fromNursing(nurse));
      await save('diaper', 5);
      await save('pumping', 6, const CareLogDetails(durationMinutes: 12));
      await save('medication', 7);
      await save(
        'note',
        8,
        const CareLogDetails(activity: CareLogDetails.tummyTimeActivity),
      );
      await save('sleep', 30, sleep('overnight', 23, 30).details);
      await save('sleep', -1, sleep('open', -1, null).details);
      await save('note', 8);
      await save('feeding', 24);
      await save('diaper', -1);
      await dao.softDeleteLog(await save('feeding', 9));
      final entries = await container.read(
        timelineEntriesProvider(at(0)).future,
      );
      final items = DailyTimeline.forDay(at(0), entries, now: at(33)).items;
      expect(items.map((item) => item.entry.type), [
        LogType.sleep,
        LogType.feed,
        LogType.diaper,
        LogType.pumping,
        LogType.medication,
        LogType.tummyTime,
        LogType.sleep,
      ]);
      expect(items[1].entry.details.nursing!.paused, isTrue);
      expect(items[1].end, isNull);
      expect(items[3].end, isNull);
    },
  );
}
