import 'package:enfold/features/settings/providers/units_providers.dart';
import 'package:enfold/features/today/models/care_log_details.dart';
import 'package:enfold/features/today/models/log_type.dart';
import 'package:enfold/features/today/providers/today_log_provider.dart';
import 'package:enfold/features/today/today_screen.dart';
import 'package:enfold/services/database/database_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/localized_app.dart';
import '../helpers/test_database.dart';

Finder _inTile(String key, String text) =>
    find.descendant(of: find.byKey(Key(key)), matching: find.text(text));

Future<void> _showToday(
  WidgetTester tester,
  ProviderContainer container, {
  String language = 'en',
}) async {
  tester.view.physicalSize = const Size(320, 1500);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: localizedApp(const TodayScreen(), locale: Locale(language)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the latest feed and diaper and the last finished sleep', (
    tester,
  ) async {
    final container = createTestContainer();
    addTearDown(container.dispose);
    final actions = container.read(careLogActionsProvider);
    final now = DateTime.now();
    await actions.detailedLog(
      LogType.feed,
      occurredAt: now.subtract(const Duration(minutes: 84)),
      details: const CareLogDetails(feedMode: 'formula', bottleMl: 118),
    );
    // Saving an older entry later must not displace the most recent one.
    await actions.detailedLog(
      LogType.feed,
      occurredAt: now.subtract(const Duration(hours: 3)),
      details: const CareLogDetails(feedMode: 'formula', bottleMl: 50),
    );
    await actions.detailedLog(
      LogType.diaper,
      occurredAt: now.subtract(const Duration(minutes: 38)),
      details: const CareLogDetails(wet: true),
    );
    await actions.detailedLog(
      LogType.sleep,
      occurredAt: now.subtract(const Duration(hours: 2)),
      details: const CareLogDetails(durationMinutes: 72),
    );
    await actions.startSleepNow();

    await _showToday(tester, container);
    expect(_inTile('log_feed', '1h 24m ago'), findsOneWidget);
    expect(_inTile('log_feed', '118ml'), findsOneWidget);
    expect(_inTile('log_diaper', '38m ago'), findsOneWidget);
    expect(_inTile('log_diaper', 'Wet'), findsOneWidget);
    expect(_inTile('log_sleep', '2h ago'), findsOneWidget);
    expect(_inTile('log_sleep', 'Slept 1h 12m'), findsOneWidget);
    expect(find.byKey(const Key('wake_up_button')), findsOneWidget);
    expect(
      _inTile('log_medication_quick', 'View log · hold to add'),
      findsOneWidget,
    );

    await container.read(unitsActionsProvider).setUseImperial(true);
    await tester.pumpAndSettle();
    expect(_inTile('log_feed', '4 fl oz'), findsOneWidget);
  });

  testWidgets(
    'Romanian tiles show nursing side, mixed diaper and sleep duration',
    (tester) async {
      final container = createTestContainer();
      addTearDown(container.dispose);
      final actions = container.read(careLogActionsProvider);
      await actions.detailedLog(
        LogType.feed,
        occurredAt: DateTime.now().subtract(const Duration(minutes: 22)),
        details: const CareLogDetails(
          feedMode: 'breast',
          breastDelivery: 'direct',
          breastSide: 'right',
          feedDurationMinutes: 15,
        ),
      );
      await actions.detailedLog(
        LogType.diaper,
        details: const CareLogDetails(wet: true, dirty: true),
      );
      final end = DateTime.now().subtract(const Duration(minutes: 50));
      await actions.detailedLog(
        LogType.sleep,
        occurredAt: end,
        details: CareLogDetails(
          sleepStart: end.subtract(const Duration(minutes: 65)),
          sleepEnd: end,
          sleepInProgress: false,
        ),
      );

      await _showToday(tester, container, language: 'ro');
      expect(_inTile('log_feed', 'Acum 22m'), findsOneWidget);
      expect(_inTile('log_feed', 'Dreapta · 15m'), findsOneWidget);
      expect(_inTile('log_diaper', 'Chiar acum'), findsOneWidget);
      expect(_inTile('log_diaper', 'Pipi și caca'), findsOneWidget);
      expect(_inTile('log_sleep', 'Acum 50m'), findsOneWidget);
      expect(_inTile('log_sleep', 'A dormit 1h 5m'), findsOneWidget);
    },
  );

  testWidgets('last entry survives midnight and updates on edit and delete', (
    tester,
  ) async {
    final container = createTestContainer();
    addTearDown(container.dispose);
    final dao = container.read(databaseProvider).careLogDao;
    final baby = await dao.ensureDefaultBaby();
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day, 0, -5);
    await dao.insertLog(
      babyId: baby,
      type: LogType.diaper.apiType,
      occurredAt: yesterday,
      detailsJson: const CareLogDetails(dirty: true).toJsonString(),
    );
    await _showToday(tester, container);
    expect(_inTile('log_diaper', 'Dirty'), findsOneWidget);
    expect(container.read(todayLogProvider).requireValue, isEmpty);
    expect(_inTile('log_feed', 'View log · hold to add'), findsOneWidget);

    final id = await dao.insertLog(
      babyId: baby,
      type: LogType.diaper.apiType,
      occurredAt: now,
      detailsJson: const CareLogDetails(wet: true).toJsonString(),
    );
    await tester.pumpAndSettle();
    expect(_inTile('log_diaper', 'Wet'), findsOneWidget);
    await dao.updateLog(
      logId: id,
      detailsJson: const CareLogDetails(wet: true, dirty: true).toJsonString(),
    );
    await tester.pumpAndSettle();
    expect(_inTile('log_diaper', 'Wet and dirty'), findsOneWidget);
    await dao.softDeleteLog(id);
    await tester.pumpAndSettle();
    expect(_inTile('log_diaper', 'Dirty'), findsOneWidget);
    await dao.restoreLog(id);
    await tester.pumpAndSettle();
    expect(_inTile('log_diaper', 'Wet and dirty'), findsOneWidget);
  });

  testWidgets('a future feed does not hide an older dated entry', (
    tester,
  ) async {
    final container = createTestContainer();
    addTearDown(container.dispose);
    final actions = container.read(careLogActionsProvider);
    await actions.detailedLog(
      LogType.feed,
      occurredAt: DateTime(2024, 4, 9, 15),
      details: const CareLogDetails(feedMode: 'breast', breastSide: 'left'),
    );
    await actions.detailedLog(
      LogType.feed,
      occurredAt: DateTime.now().add(const Duration(hours: 2)),
      details: const CareLogDetails(feedMode: 'formula', bottleMl: 100),
    );
    await _showToday(tester, container);
    expect(_inTile('log_feed', 'Apr 9, 2024'), findsOneWidget);
    expect(_inTile('log_feed', 'Left'), findsOneWidget);
  });
}
