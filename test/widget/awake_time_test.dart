import 'package:enfold/features/logs/providers/logs_providers.dart';
import 'package:enfold/features/settings/providers/awake_time_providers.dart';
import 'package:enfold/features/settings/settings_screen.dart';
import 'package:enfold/features/today/models/care_log_details.dart';
import 'package:enfold/features/today/models/log_type.dart';
import 'package:enfold/features/today/providers/today_log_provider.dart';
import 'package:enfold/features/today/today_screen.dart';
import 'package:enfold/services/database/database_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';
import '../helpers/localized_app.dart';

Future<void> _logFinishedSleep(ProviderContainer container, Duration ago) {
  final end = DateTime.now().subtract(ago);
  final start = end.subtract(const Duration(hours: 1));
  return container
      .read(careLogActionsProvider)
      .detailedLog(
        LogType.sleep,
        occurredAt: end,
        details: CareLogDetails(
          sleepStart: start,
          sleepEnd: end,
          sleepInProgress: false,
          durationMinutes: 60,
        ),
      );
}

Future<void> _pumpToday(
  WidgetTester tester,
  ProviderContainer container, {
  Locale locale = const Locale('en'),
}) async {
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: localizedApp(const TodayScreen(), locale: locale),
    ),
  );
  await tester.pump();
  await container.read(openSleepProvider.future);
  await container.read(recentSleepsProvider.future);
  await container.read(showAwakeTimeProvider.future);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Fell asleep starts one sleep at tap time and Wake up ends it', (
    tester,
  ) async {
    final container = createTestContainer();
    addTearDown(container.dispose);
    await _pumpToday(tester, container);

    expect(find.byKey(const Key('awake_time_banner')), findsNothing);
    final start = find.text('Fell asleep');
    final beforeTap = DateTime.now();
    await tester.tap(start);
    final afterTap = DateTime.now();
    // A second tap before the next frame must not create another sleep.
    await tester.tap(start);
    await tester.pumpAndSettle();

    final sleep = container.read(openSleepProvider).requireValue!;
    final savedStart = sleep.details.sleepStart!;
    expect(savedStart.isBefore(beforeTap), isFalse);
    expect(savedStart.isAfter(afterTap), isFalse);
    expect(sleep.details.sleepEnd, isNull);
    expect(container.read(recentSleepsProvider).requireValue, hasLength(1));
    expect(start, findsNothing);
    expect(find.text('Sleeping now'), findsOneWidget);

    await tester.tap(find.text('Wake up'));
    await tester.pumpAndSettle();

    expect(container.read(openSleepProvider).requireValue, isNull);
    expect(find.text('Just woke up'), findsOneWidget);
    expect(start, findsOneWidget);
  });

  testWidgets('A adormit starts sleep from the Romanian awake banner', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final container = createTestContainer();
    addTearDown(container.dispose);
    await _logFinishedSleep(container, const Duration(minutes: 40));
    await _pumpToday(tester, container, locale: const Locale('ro'));

    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('awake_time_banner')),
        matching: find.text('A adormit'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Doarme acum'), findsOneWidget);
    expect(find.text('Trezire'), findsOneWidget);
    expect(find.text('A adormit'), findsNothing);
  });

  testWidgets('Today shows time awake after a finished sleep', (tester) async {
    final container = createTestContainer();
    addTearDown(container.dispose);
    await _logFinishedSleep(container, const Duration(minutes: 40));

    await _pumpToday(tester, container);

    expect(find.byKey(const Key('awake_time_banner')), findsOneWidget);
    expect(find.textContaining('Awake for 40m'), findsOneWidget);
  });

  testWidgets('Today hides time awake when switched off', (tester) async {
    final container = createTestContainer();
    addTearDown(container.dispose);
    await _logFinishedSleep(container, const Duration(minutes: 40));
    await container.read(databaseProvider).settingsDao.setShowAwakeTime(false);

    await _pumpToday(tester, container);

    expect(find.byKey(const Key('awake_time_banner')), findsNothing);
    expect(find.text('Fell asleep'), findsOneWidget);
  });

  testWidgets('Today shows the sleeping banner instead while asleep', (
    tester,
  ) async {
    final container = createTestContainer();
    addTearDown(container.dispose);
    await _logFinishedSleep(container, const Duration(hours: 2));
    await container
        .read(careLogActionsProvider)
        .startSleepAt(DateTime.now().subtract(const Duration(minutes: 10)));

    await _pumpToday(tester, container);

    expect(find.byKey(const Key('active_sleep_banner')), findsOneWidget);
    expect(find.byKey(const Key('awake_time_banner')), findsNothing);
    expect(find.text('Fell asleep'), findsNothing);
  });

  testWidgets('settings can switch time awake off', (tester) async {
    final container = createTestContainer();
    addTearDown(container.dispose);

    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: localizedApp(const SettingsScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    final toggle = find.byKey(const Key('awake_time_toggle'));
    await tester.ensureVisible(toggle);
    await tester.pump();
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);

    await tester.tap(toggle);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(
      await container.read(databaseProvider).settingsDao.showAwakeTime(),
      isFalse,
    );
  });
}
