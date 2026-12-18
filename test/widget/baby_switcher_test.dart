import 'package:enfold/app.dart';
import 'package:enfold/features/baby/providers/baby_profile_providers.dart';
import 'package:enfold/features/growth/providers/growth_providers.dart';
import 'package:enfold/features/logs/providers/logs_providers.dart';
import 'package:enfold/features/logs/providers/timeline_provider.dart';
import 'package:enfold/features/logs/providers/trends_provider.dart';
import 'package:enfold/features/today/models/nursing_session.dart';
import 'package:enfold/features/today/providers/today_log_provider.dart';
import 'package:enfold/services/database/app_database.dart';
import 'package:enfold/services/database/database_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

void main() {
  late ProviderContainer container;
  late AppDatabase db;
  late String first;
  final birthDate = DateTime(2026, 1, 23);
  final now = DateTime.now();
  final day = DateTime(now.year, now.month, now.day);
  Finder key(String value) => find.byKey(Key(value));

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 1));
  }

  Future<void> start(
    WidgetTester tester, {
    bool ro = false,
    bool tall = false,
  }) async {
    container = createTestContainer();
    addTearDown(container.dispose);
    db = container.read(databaseProvider);
    tester.view.physicalSize = Size(
      tall
          ? 430
          : ro
          ? 320
          : 390,
      tall ? 4200 : 840,
    );
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await db.settingsDao.setLanguageTag(ro ? 'ro' : 'en');
    first = await db.careLogDao.ensureDefaultBaby();
    await db.careLogDao.updateBabyProfile(
      babyId: first,
      name: 'Mia',
      birthDate: birthDate,
      isPreemie: false,
    );
    await db.growthDao.insertMeasurement(
      babyId: first,
      measuredAt: now,
      weightKg: 5,
    );
    await db.careLogDao.insertLog(
      babyId: first,
      type: 'diaper',
      occurredAt: now,
      note: 'Mia only',
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const EnfoldApp()),
    );
    await tester.pumpAndSettle();
  }

  for (final ro in [false, true]) {
    testWidgets('add a twin and switch live histories in ${ro ? "RO" : "EN"}', (
      tester,
    ) async {
      await start(tester, ro: ro);
      final actions = container.read(careLogActionsProvider);
      final sleep = await actions.startSleepNow();
      // Keep these providers alive across switches, just like indexed tabs.
      final timeline = timelineEntriesProvider(day);
      container.listen(timeline, (_, _) {});
      container.listen(trendEntriesProvider, (_, _) {});
      container.listen(growthMeasurementsProvider, (_, _) {});
      await tester.pumpAndSettle();
      expect(
        container.read(growthMeasurementsProvider).requireValue,
        hasLength(1),
      );
      expect(container.read(openSleepProvider).requireValue?.id, sleep);
      await tap(tester, key('today_baby_switch'));
      expect(find.text(ro ? 'Schimbă copilul' : 'Switch baby'), findsOneWidget);
      await tap(tester, key('baby_add'));
      await tap(tester, key('baby_create'));
      expect(
        find.text(
          ro ? 'Scrie un nume sau o poreclă.' : 'Enter a name or nickname.',
        ),
        findsOneWidget,
      );
      await tester.enterText(key('baby_new_name'), 'Eva');
      await tap(tester, key('baby_same_birthday'));
      await tap(tester, key('baby_new_preemie'));
      await tap(tester, key('baby_create'));
      final baby = container.read(activeBabyProvider).requireValue;
      expect(baby.id, isNot(first));
      expect(baby.name, 'Eva');
      expect(baby.birthDate, birthDate);
      expect(baby.isPreemie, isTrue);
      expect(await db.careLogDao.ensureDefaultBaby(), baby.id);
      expect(container.read(openSleepProvider).requireValue, isNull);
      expect(container.read(todayLogProvider).requireValue, isEmpty);
      expect(container.read(growthMeasurementsProvider).requireValue, isEmpty);
      expect(container.read(timeline).requireValue, isEmpty);
      expect(container.read(trendEntriesProvider).requireValue, isEmpty);
      await actions.startNursing(NursingSide.right);
      await tester.pumpAndSettle();
      final nursing = container.read(openNursingProvider).requireValue!;
      await tap(tester, find.text(ro ? 'Jurnal' : 'Logs'));
      await tap(tester, key('baby_switch'));
      expect(
        find.textContaining(ro ? 'Doarme acum' : 'Sleeping now'),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          ro ? 'Cronometru de alăptare' : 'Breastfeeding timer',
        ),
        findsOneWidget,
      );
      await tap(tester, key('baby_pick_$first'));
      expect(container.read(openNursingProvider).requireValue, isNull);
      expect(container.read(openSleepProvider).requireValue?.id, sleep);
      expect(
        container.read(growthMeasurementsProvider).requireValue,
        hasLength(1),
      );
      expect(
        container.read(timeline).requireValue.any((e) => e.note == 'Mia only'),
        isTrue,
      );
      expect(
        container
            .read(trendEntriesProvider)
            .requireValue
            .any((e) => e.note == 'Mia only'),
        isTrue,
      );
      expect((await db.careLogDao.getOpenNursing(baby.id))!.id, nursing.id);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Settings keeps an unsaved draft off the next profile', (
    tester,
  ) async {
    await start(tester, tall: true);
    final second = await db.careLogDao.addBaby(name: 'Eva', isPreemie: false);
    await tester.pumpAndSettle();
    await tap(tester, find.text('Settings'));
    expect(tester.widget<TextField>(key('baby_name')).controller!.text, 'Eva');
    await tester.enterText(key('baby_name'), 'unsaved');
    await tap(tester, key('baby_pick_$first'));
    expect(tester.widget<TextField>(key('baby_name')).controller!.text, 'Mia');
    await tester.enterText(key('baby_name'), 'Maria');
    await tap(tester, key('baby_save_profile'));
    expect((await db.careLogDao.getBaby(first))!.name, 'Maria');
    expect((await db.careLogDao.getBaby(second))!.name, 'Eva');
    await tap(tester, key('baby_add'));
    await tap(tester, find.text('Cancel'));
    expect(await db.careLogDao.profiles(), hasLength(2));
  });

  testWidgets('Romanian picker and add sheet scale on small screens', (
    tester,
  ) async {
    await start(tester, ro: true);
    await db.careLogDao.addBaby(name: 'Eva Alexandra Maria', isPreemie: true);
    await tester.pumpAndSettle();
    await tap(tester, key('today_baby_switch'));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    await tap(tester, key('baby_add'));
    await tester.enterText(key('baby_new_name'), 'Vlad');
    await tap(tester, key('baby_create'));
    expect((await db.careLogDao.profiles()), hasLength(3));
    expect(tester.takeException(), isNull);
  });
}
