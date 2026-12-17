import 'dart:convert';

import 'package:enfold/app.dart';
import 'package:enfold/features/today/models/care_log_details.dart';
import 'package:enfold/features/today/models/log_type.dart';
import 'package:enfold/features/today/models/nursing_session.dart';
import 'package:enfold/features/today/providers/today_log_provider.dart';
import 'package:enfold/services/api/family_models.dart';
import 'package:enfold/services/database/database_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

Future<ProviderContainer> _today(
  WidgetTester tester, {
  String language = 'en',
}) async {
  final container = createTestContainer();
  addTearDown(container.dispose);
  tester.view.physicalSize = const Size(320, 920);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await container.read(databaseProvider).settingsDao.setLanguageTag(language);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const EnfoldApp()),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _tap(WidgetTester tester, String key) async {
  final widget = find.byKey(Key(key));
  await tester.ensureVisible(widget);
  await tester.pumpAndSettle();
  await tester.tap(widget);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'start, pause, switch, resume and finish a single breastfeed on Today',
    (tester) async {
      final container = await _today(tester);
      final dao = container.read(databaseProvider).careLogDao;
      final baby = await dao.ensureDefaultBaby();
      await _tap(tester, 'nursing_timer_button');
      expect(find.text('Breastfeeding timer'), findsOneWidget);
      await _tap(tester, 'nursing_start_left');
      expect(find.text('Breastfeeding'), findsOneWidget);
      final id = container.read(openNursingProvider).requireValue!.id;
      expect(container.read(todayLogProvider).requireValue, isEmpty);
      expect(await dao.getTodayLogs(baby), isEmpty);
      expect(find.byKey(const Key('nursing_elapsed_total')), findsOneWidget);
      await _tap(tester, 'nursing_pause_resume');
      expect(find.textContaining('Paused'), findsOneWidget);
      await _tap(tester, 'nursing_switch');
      final paused = container
          .read(openNursingProvider)
          .requireValue!
          .details
          .nursing!;
      expect(paused.side, NursingSide.right);
      expect(paused.paused, isTrue);
      await _tap(tester, 'nursing_pause_resume');
      expect(find.text('Pause'), findsOneWidget);
      await _tap(tester, 'nursing_finish');
      expect(find.byKey(const Key('nursing_banner')), findsNothing);
      expect(find.text('Feed logged'), findsOneWidget);
      final feed = container.read(todayLogProvider).requireValue.single;
      expect(feed.id, id);
      expect(feed.type, LogType.feed);
      expect(feed.details.breastSide, 'both');
      expect(feed.details.nursing!.inProgress, isFalse);
      await _tap(tester, 'nursing_timer_button');
      expect(find.text('Last side · Right'), findsOneWidget);
      await tester.tapAt(const Offset(20, 72));
      await tester.pumpAndSettle();
      await tester.pump(Duration.zero); // Let Drift close the last-side query.
      expect(await dao.getOpenNursing(baby), isNull);
    },
  );

  testWidgets(
    'Romanian timer works from feed history and asks before discarding',
    (tester) async {
      final container = await _today(tester, language: 'ro');
      await _tap(tester, 'log_feed');
      await _tap(tester, 'nursing_timer_button');
      expect(find.text('Cronometru de alăptare'), findsOneWidget);
      expect(find.text('Stânga'), findsOneWidget);
      expect(find.text('Dreapta'), findsOneWidget);
      await _tap(tester, 'nursing_start_right');
      expect(find.text('Alăptare'), findsOneWidget);
      expect(find.text('Încheie'), findsOneWidget);
      expect(find.byTooltip('Schimbă sânul'), findsOneWidget);
      await _tap(tester, 'nursing_side_left');
      await _tap(tester, 'nursing_pause_resume');
      expect(find.text('Reia'), findsOneWidget);
      await _tap(tester, 'nursing_discard');
      expect(find.text('Renunți la cronometrare?'), findsOneWidget);
      await tester.tap(find.text('Anulează'));
      await tester.pumpAndSettle();
      final feed = container.read(openNursingProvider).requireValue!;
      expect(feed.details.nursing!.side, NursingSide.left);
      await _tap(tester, 'nursing_discard');
      await _tap(tester, 'nursing_confirm_discard');
      expect(find.byKey(const Key('nursing_banner')), findsNothing);
      expect(container.read(todayLogProvider).requireValue, isEmpty);
      final row = await container
          .read(databaseProvider)
          .careLogDao
          .getLog(feed.id);
      expect(row!.deletedAt, isNotNull);
      expect(
        CareLogDetails.fromJsonString(row.detailsJson).nursing!.inProgress,
        isFalse,
      );
    },
  );

  testWidgets(
    'a synced timer is visible to the partner without owner controls',
    (tester) async {
      final container = await _today(tester);
      final dao = container.read(databaseProvider).careLogDao;
      final baby = await dao.ensureDefaultBaby();
      final began = DateTime.now().subtract(const Duration(minutes: 8));
      final timer = NursingSession.start(NursingSide.left, began);
      Future<void> receive(NursingSession session) async {
        await dao.upsertRemoteCareEvents(
          babyId: baby,
          events: [
            RemoteCareEvent(
              id: 'other-feed',
              childId: 'server-baby',
              type: 'feeding',
              occurredAt: began,
              details: jsonDecode(
                CareLogDetails.fromNursing(session).toJsonString(),
              ),
              note: '',
              createdByUserId: 'partner',
              createdByDisplayName: 'Ada',
            ),
          ],
        );
        await tester.pumpAndSettle();
      }

      await receive(timer);
      expect(find.textContaining('Ada'), findsOneWidget);
      expect(find.byKey(const Key('nursing_finish')), findsNothing);
      expect(find.byKey(const Key('nursing_timer_button')), findsNothing);
      final success = await container
          .read(careLogActionsProvider)
          .changeNursing('other-feed', NursingAction.discard);
      expect(success, isFalse);
      await receive(
        timer.apply(NursingAction.pause, began.add(const Duration(minutes: 2))),
      );
      expect(find.textContaining('Paused'), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('nursing_elapsed_total')))
            .data,
        '02:00',
      );
      await receive(
        timer.apply(
          NursingAction.finish,
          began.add(const Duration(minutes: 5)),
        ),
      );
      expect(find.byKey(const Key('nursing_banner')), findsNothing);
      expect(
        container
            .read(lastCompletedLogProvider(LogType.feed))
            .requireValue!
            .details
            .feedDurationMinutes,
        5,
      );
    },
  );

  testWidgets('editing notes keeps exact left and right durations', (
    tester,
  ) async {
    final container = await _today(tester);
    final actions = container.read(careLogActionsProvider);
    final now = DateTime.now();
    await actions.startNursing(
      NursingSide.left,
      at: now.subtract(const Duration(minutes: 3)),
    );
    await tester.pumpAndSettle();
    final id = container.read(openNursingProvider).requireValue!.id;
    await actions.changeNursing(
      id,
      NursingAction.switchSide,
      at: now.subtract(const Duration(seconds: 64)),
    );
    await actions.changeNursing(id, NursingAction.pause, at: now);
    await tester.pumpAndSettle();
    expect(find.text('01:56'), findsOneWidget);
    expect(find.text('01:04'), findsOneWidget);
    await _tap(tester, 'nursing_finish');
    await tester.tap(find.byType(SnackBarAction));
    await tester.pumpAndSettle();
    final note = find.byKey(const Key('feed_note'));
    await tester.scrollUntilVisible(
      note,
      190,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(note, 'Quiet morning');
    await _tap(tester, 'save_feed_log');
    final row = (await container.read(databaseProvider).careLogDao.getLog(id))!;
    final details = CareLogDetails.fromJsonString(row.detailsJson);
    expect(row.note, 'Quiet morning');
    expect(details.nursing!.left.inSeconds, 116);
    expect(details.nursing!.right.inSeconds, 64);
  });
}
