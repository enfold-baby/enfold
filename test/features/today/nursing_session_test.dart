import 'package:enfold/core/datetime/clock_format.dart';
import 'package:enfold/features/today/models/care_log_details.dart';
import 'package:enfold/features/today/models/log_type.dart';
import 'package:enfold/features/today/models/nursing_session.dart';
import 'package:enfold/features/today/providers/today_log_provider.dart';
import 'package:enfold/services/database/database_provider.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_database.dart';

void main() {
  final start = DateTime.utc(2026, 12, 14, 23, 58);

  test('switches accumulate each side and paused time is never counted', () {
    DateTime at(int seconds) => start.add(Duration(seconds: seconds));
    final initial = NursingSession.start(NursingSide.left, start);
    final paused = initial
        .apply(NursingAction.switchSide, at(61))
        .apply(NursingAction.pause, at(90));
    final saved = CareLogDetails.fromNursing(paused).toJsonString();
    final restored = CareLogDetails.fromJsonString(saved).nursing!;
    expect(restored.paused, isTrue);
    expect(restored.at(at(440)).total.inSeconds, 90);
    final selected = restored.apply(NursingAction.switchSide, at(450));
    final stillPaused = NursingSession.fromJson(selected.toJson())!;
    expect(
      stillPaused.apply(NursingAction.finish, at(490)).side,
      NursingSide.right,
    );
    final finished = restored
        .apply(NursingAction.switchSide, at(450))
        .apply(NursingAction.resume, at(500))
        .apply(NursingAction.switchSide, at(560))
        .apply(NursingAction.finish, at(620));
    expect(finished.inProgress, isFalse);
    expect(finished.left.inSeconds, 121);
    expect(finished.right.inSeconds, 89);
    expect(finished.at(at(912)).total.inSeconds, 210);
    final details = CareLogDetails.fromNursing(finished);
    expect(details.feedMode, 'breast');
    expect(details.breastSide, 'both');
    expect(details.breastDelivery, 'direct');
    expect(details.feedDurationMinutes, 3);
    expect(details.nursing!.side, NursingSide.right);
    expect(ClockFormat.timer(finished.total), '03:30');
    expect(ClockFormat.timer(const Duration(seconds: 3661)), '1:01:01');
  });

  test(
    'a paused side selection does not invent time or change the last used side',
    () {
      final paused = NursingSession.start(NursingSide.right, start)
          .apply(NursingAction.pause, start.add(const Duration(seconds: 28)))
          .apply(
            NursingAction.switchSide,
            start.add(const Duration(minutes: 2)),
          );
      final done = paused.apply(
        NursingAction.finish,
        start.add(const Duration(hours: 1)),
      );
      expect(done.breastSide, 'right');
      expect(done.total.inSeconds, 28);
      expect(done.left, Duration.zero);
    },
  );

  test('old feeds still round-trip and elapsed time cannot go negative', () {
    const original =
        '{"feed_mode":"breast","breast_side":"left","feed_duration_minutes":2}';
    final manual = CareLogDetails.fromJsonString(original);
    expect(manual.nursing, isNull);
    expect(manual.toJsonString(), original);
    final session = NursingSession.start(NursingSide.left, start);
    expect(
      session.at(start.subtract(const Duration(minutes: 1))).total,
      Duration.zero,
    );
  });

  test(
    'one active feed survives a restart across midnight without appearing in history',
    () async {
      final db = createTestDatabase();
      addTearDown(db.close);
      final dao = db.careLogDao;
      final baby = await dao.ensureDefaultBaby();
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      final began = DateTime(
        yesterday.year,
        yesterday.month,
        yesterday.day,
        23,
        57,
      );
      final first = createTestContainer(database: db);
      final actions = first.read(careLogActionsProvider);
      await Future.wait([
        actions.startNursing(NursingSide.right, at: began),
        actions.startNursing(NursingSide.left, at: began),
      ]);
      final id = (await dao.getOpenNursing(baby))!.id;
      expect(await dao.pendingUpserts(baby), hasLength(1));
      expect(await dao.getLogsForLastDays(baby, 7), isEmpty);
      first.dispose();

      final second = createTestContainer(database: db);
      addTearDown(second.dispose);
      final open = await second.read(openNursingProvider.future);
      expect(open!.id, id);
      expect(
        open.details.nursing!
            .at(began.add(const Duration(minutes: 4)))
            .total
            .inMinutes,
        4,
      );
      final resumed = second.read(careLogActionsProvider);
      await resumed.changeNursing(
        id,
        NursingAction.pause,
        at: began.add(const Duration(minutes: 5)),
      );
      expect((await dao.getOpenNursing(baby))!.id, id);
      await resumed.changeNursing(
        id,
        NursingAction.finish,
        at: began.add(const Duration(minutes: 15)),
      );
      expect(await resumed.changeNursing(id, NursingAction.resume), isFalse);
      expect(await dao.getOpenNursing(baby), isNull);
      final row = (await dao.getLogsForLastDays(baby, 7)).single;
      expect(row.id, id);
      expect(row.occurredAt, began);
      expect(
        CareLogDetails.fromJsonString(row.detailsJson).feedDurationMinutes,
        5,
      );
    },
  );

  test(
    'last nursing side ignores formula, pumped bottles and an open timer',
    () async {
      final container = createTestContainer();
      addTearDown(container.dispose);
      final dao = container.read(databaseProvider).careLogDao;
      final baby = await dao.ensureDefaultBaby();
      for (final feed in [
        const CareLogDetails(feedMode: 'breast', breastSide: 'right'),
        const CareLogDetails(
          feedMode: 'breast',
          breastDelivery: 'pumped',
          breastSide: 'left',
        ),
        const CareLogDetails(feedMode: 'formula', bottleMl: 80),
      ]) {
        await dao.insertLog(
          babyId: baby,
          type: 'feeding',
          occurredAt: DateTime.now(),
          detailsJson: feed.toJsonString(),
        );
      }
      await container
          .read(careLogActionsProvider)
          .startNursing(NursingSide.left);
      expect(
        await container.read(lastNursingSideProvider.future),
        NursingSide.right,
      );
      final previous = await container.read(
        lastCompletedLogProvider(LogType.feed).future,
      );
      expect(previous!.details.bottleMl, 80);
      expect(await dao.getTodayLogs(baby), hasLength(3));
    },
  );
}
