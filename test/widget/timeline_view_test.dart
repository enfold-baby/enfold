import 'package:enfold/app.dart';
import 'package:enfold/core/datetime/calendar_day.dart';
import 'package:enfold/features/logs/providers/logs_providers.dart';
import 'package:enfold/features/logs/widgets/active_nursing_banner.dart';
import 'package:enfold/features/logs/widgets/timeline_chart.dart';
import 'package:enfold/features/today/models/care_log_details.dart';
import 'package:enfold/features/today/models/log_type.dart';
import 'package:enfold/features/today/models/nursing_session.dart';
import 'package:enfold/services/api/family_models.dart';
import 'package:enfold/services/database/database_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

void main() {
  late ProviderContainer container;
  late String baby;
  final today = calendarDayStart(DateTime.now());
  final yesterday = DateTime(today.year, today.month, today.day - 1);
  final previous = find.byTooltip('Previous day');

  Future<void> prepare(WidgetTester tester, {bool ro = false}) async {
    container = createTestContainer();
    addTearDown(container.dispose);
    final db = container.read(databaseProvider);
    baby = await db.careLogDao.ensureDefaultBaby();
    await db.settingsDao.setLanguageTag(ro ? 'ro' : 'en');
    await db.settingsDao.setUseImperialUnits(ro);
    await db.settingsDao.setUse24HourTime(ro);
    tester.view.physicalSize = Size(ro ? 320 : 390, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
  }

  Future<String> save(
    LogType type,
    DateTime time,
    CareLogDetails details, {
    String note = '',
  }) => container
      .read(databaseProvider)
      .careLogDao
      .insertLog(
        babyId: baby,
        type: type.apiType,
        occurredAt: time,
        detailsJson: details.toJsonString(),
        note: note,
      );

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, {bool ro = false}) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const EnfoldApp()),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text(ro ? 'Jurnal' : 'Logs'));
    await tap(tester, find.text(ro ? 'Cronologie' : 'Timeline'));
  }

  Finder key(String id) => find.byKey(Key(id));

  testWidgets(
    'choose a day, jump to Today and return to existing list filters',
    (tester) async {
      await prepare(tester);
      final time = DateTime(yesterday.year, yesterday.month, yesterday.day, 14);
      await save(LogType.pumping, time, const CareLogDetails(bottleMl: 90));
      await save(
        LogType.medication,
        time,
        const CareLogDetails(medicationName: 'Vitamin'),
      );
      await save(
        LogType.tummyTime,
        time,
        const CareLogDetails(
          activity: CareLogDetails.tummyTimeActivity,
          durationMinutes: 7,
        ),
      );
      container.read(hubLogTypeFilterProvider.notifier).state = {LogType.sleep};
      await open(tester);
      expect(find.text('No entries for this day'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.chevron_right_rounded),
            )
            .onPressed,
        isNull,
      );
      await tap(tester, previous);
      expect(find.text('3 entries'), findsOneWidget);
      expect(find.text('2:00 PM'), findsNWidgets(3));
      await tap(tester, key('timeline_lane_medication'));
      expect(find.text('1 entry'), findsOneWidget);
      expect(find.text('Vitamin'), findsOneWidget);
      expect(find.text('90ml'), findsNothing);
      await tap(tester, find.textContaining('Show all'));
      expect(find.text('90ml'), findsOneWidget);
      await tap(tester, key('timeline_date'));
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await tap(tester, find.text('OK'));
      await tap(tester, find.byTooltip('Today'));
      expect(find.text('No entries for this day'), findsOneWidget);
      await tap(tester, find.text('List'));
      expect(container.read(hubLogTypeFilterProvider), {LogType.sleep});
    },
  );

  testWidgets(
    'same-minute entries stay distinct beyond one page and partner changes update in place',
    (tester) async {
      await prepare(tester);
      final dao = container.read(databaseProvider).careLogDao;
      Future<int> partner(int ml) => dao.upsertRemoteCareEvents(
        babyId: baby,
        events: [
          RemoteCareEvent(
            id: 'shared',
            childId: baby,
            type: 'feeding',
            occurredAt: today,
            details: {'feed_mode': 'formula', 'bottle_ml': ml},
            note: '',
          ),
        ],
      );
      await partner(60);
      for (var i = 0; i < 12; i++) {
        await save(LogType.diaper, today, const CareLogDetails(wet: true));
      }
      await open(tester);
      expect(find.text('13 entries'), findsOneWidget);
      await tap(tester, key('timeline_lane_feed'));
      expect(find.textContaining('60ml'), findsOneWidget);
      await partner(110);
      await tester.pumpAndSettle();
      expect(find.textContaining('110ml'), findsOneWidget);
      await dao.softDeleteLog('shared');
      await tester.pumpAndSettle();
      expect(find.text('12 entries'), findsOneWidget);
      expect(key('timeline_lane_feed'), findsNothing);
      await dao.restoreLog('shared');
      await tester.pumpAndSettle();
      expect(key('timeline_lane_feed'), findsOneWidget);
      expect(
        tester.widget<TimelineChart>(find.byType(TimelineChart)).timeline.items,
        hasLength(13),
      );
    },
  );

  testWidgets(
    'running sleep spans midnight and opens the existing timer controls',
    (tester) async {
      await prepare(tester);
      final start = today.subtract(const Duration(hours: 1));
      final id = await save(
        LogType.sleep,
        start,
        CareLogDetails(sleepStart: start, sleepInProgress: true),
      );
      await open(tester);
      expect(find.textContaining('sleeping now'), findsOneWidget);
      await tap(tester, previous);
      final chart = tester.widget<TimelineChart>(find.byType(TimelineChart));
      expect(chart.timeline.position(chart.timeline.items.single.end!), 1);
      await tap(tester, find.byTooltip('Next day'));
      await tap(tester, key('timeline_entry_$id'));
      expect(find.text('Sleep logs'), findsOneWidget);
      expect(key('active_sleep_banner'), findsOneWidget);
      expect(key('delete_log_$id'), findsNothing);
    },
  );

  testWidgets(
    'paused nursing shows on its start day and stays reachable after midnight',
    (tester) async {
      await prepare(tester);
      final start = today.subtract(const Duration(minutes: 9));
      final session = NursingSession.start(
        NursingSide.left,
        start,
      ).apply(NursingAction.pause, today);
      final id = await save(
        LogType.feed,
        start,
        CareLogDetails.fromNursing(session),
      );
      await open(tester);
      expect(find.byType(ActiveNursingBanner), findsOneWidget);
      expect(key('timeline_lane_feed'), findsNothing);
      await tap(tester, previous);
      expect(find.textContaining('Paused'), findsOneWidget);
      await tap(tester, key('timeline_entry_$id'));
      expect(find.text('Feed logs'), findsOneWidget);
      expect(find.byType(ActiveNursingBanner), findsOneWidget);
      expect(key('edit_log_$id'), findsNothing);
    },
  );

  testWidgets(
    'Romanian narrow layout uses 24-hour time, local units and accessible saved entry actions',
    (tester) async {
      await prepare(tester, ro: true);
      final id = await save(
        LogType.feed,
        today,
        const CareLogDetails(feedMode: 'formula', bottleMl: 75),
        note: 'lapte',
      );
      await save(LogType.diaper, today, const CareLogDetails(wet: true));
      await open(tester, ro: true);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(find.text('2 înregistrări'), findsOneWidget);
      await tap(tester, key('timeline_lane_feed'));
      expect(find.text('1 înregistrare'), findsOneWidget);
      expect(find.text('00:00'), findsOneWidget);
      expect(
        find.textContaining('formulă · 2.5 fl oz · lapte'),
        findsOneWidget,
      );
      await tap(tester, key('timeline_entry_$id'));
      expect(find.text('Editează'), findsOneWidget);
      expect(find.text('Șterge'), findsOneWidget);
      expect(find.textContaining('2.5 fl oz'), findsNWidgets(2));
      await tap(tester, key('delete_log_$id'));
      await tap(tester, key('delete_log_confirm'));
      expect(key('timeline_lane_feed'), findsNothing);
      await tap(tester, find.byTooltip('Ziua anterioară'));
      expect(find.text('Nicio înregistrare în această zi'), findsOneWidget);
      await tap(tester, find.byTooltip('Ziua următoare'));
      expect(find.text('1 înregistrare'), findsOneWidget);
    },
  );
  testWidgets(
    'pull to refresh retries the selected day and Today follows the calendar',
    (tester) async {
      await prepare(tester);
      final id = await save(
        LogType.diaper,
        yesterday,
        const CareLogDetails(wet: true),
      );
      await open(tester);
      expect(find.text('No entries for this day'), findsOneWidget);
      final calendar = container.read(currentCalendarDayProvider.notifier);
      calendar.state = yesterday;
      await tester.pumpAndSettle();
      expect(key('timeline_entry_$id'), findsOneWidget);
      calendar.state = today;
      await tester.pumpAndSettle();
      expect(key('timeline_entry_$id'), findsNothing);
      await tap(tester, previous);
      final refresh = tester.state<RefreshIndicatorState>(
        key('timeline_pull_to_refresh'),
      );
      final done = refresh.show();
      await tester.pumpAndSettle();
      await done;
      await tester.pumpAndSettle();
      expect(key('timeline_entry_$id'), findsOneWidget);
      expect(find.byTooltip('Today'), findsOneWidget);
    },
  );
}
