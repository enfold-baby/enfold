import 'package:enfold/app.dart';
import 'package:enfold/features/today/models/care_log_details.dart';
import 'package:enfold/features/today/models/log_type.dart';
import 'package:enfold/features/today/providers/today_log_provider.dart';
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
  tester.view.physicalSize = const Size(320, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await container.read(databaseProvider).settingsDao.setLanguageTag(language);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const EnfoldApp()),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('quick_diaper_button')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Wet saves once at tap time and Undo removes only that change', (
    tester,
  ) async {
    final container = await _today(tester);
    final dao = container.read(databaseProvider).careLogDao;
    final baby = await dao.ensureDefaultBaby();
    final previous = await dao.insertLog(
      babyId: baby,
      type: LogType.diaper.apiType,
      occurredAt: DateTime.now().subtract(const Duration(minutes: 20)),
      detailsJson: const CareLogDetails(dirty: true).toJsonString(),
    );
    await tester.pumpAndSettle();

    await _open(tester);
    final wet = tester.getCenter(find.byKey(const Key('quick_diaper_wet')));
    final before = DateTime.now();
    await tester.tapAt(wet);
    await tester.tapAt(wet);
    await tester.pumpAndSettle();

    final entry = container
        .read(lastCompletedLogProvider(LogType.diaper))
        .requireValue!;
    expect(entry.details.wet, isTrue);
    expect(entry.details.dirty, isNull);
    expect(
      entry.loggedAt.isBefore(before.subtract(const Duration(seconds: 1))),
      isFalse,
    );
    expect(await dao.getLogsForLastDays(baby, 2), hasLength(2));
    expect(find.text('Diaper logged · Wet'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect((await dao.getLog(entry.id))!.deletedAt, isNotNull);
    expect((await dao.getLogsForLastDays(baby, 2)).single.id, previous);
    expect(
      container.read(lastCompletedLogProvider(LogType.diaper)).requireValue!.id,
      previous,
    );
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('Undo leaves a newer diaper from another caregiver intact', (
    tester,
  ) async {
    final container = await _today(tester);
    final dao = container.read(databaseProvider).careLogDao;
    await _open(tester);
    await tester.tap(find.text('Wet'));
    await tester.pumpAndSettle();
    final quick = container.read(todayLogProvider).requireValue.single;
    final other = await dao.insertLog(
      babyId: await dao.ensureDefaultBaby(),
      type: LogType.diaper.apiType,
      occurredAt: DateTime.now(),
      detailsJson: const CareLogDetails(dirty: true).toJsonString(),
      loggedByUserId: 'partner',
    );
    await tester.pumpAndSettle();
    expect(
      container.read(lastCompletedLogProvider(LogType.diaper)).requireValue!.id,
      other,
    );

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(await dao.getActiveLog(quick.id), isNull);
    expect(container.read(todayLogProvider).requireValue.single.id, other);
  });

  testWidgets('Romanian choices and Undo work on a narrow phone', (
    tester,
  ) async {
    final container = await _today(tester, language: 'ro');
    await _open(tester);
    expect(find.text('Pipi'), findsOneWidget);
    expect(find.text('Caca'), findsOneWidget);
    expect(find.text('Schimbă ora sau adaugă detalii'), findsOneWidget);
    await tester.tap(find.text('Ambele'));
    await tester.pumpAndSettle();
    final entry = container.read(todayLogProvider).requireValue.single;
    expect(entry.details.wet, isTrue);
    expect(entry.details.dirty, isTrue);
    expect(find.text('Scutec notat · Ambele'), findsOneWidget);
    expect(find.text('Pipi și caca'), findsOneWidget);
    await tester.tap(find.text('Anulează'));
    await tester.pumpAndSettle();
    expect(container.read(todayLogProvider).requireValue, isEmpty);
  });

  testWidgets('Dirty stays logged when the six-second Undo expires', (
    tester,
  ) async {
    final container = await _today(tester);
    final dao = container.read(databaseProvider).careLogDao;
    final baby = await dao.ensureDefaultBaby();
    await _open(tester);
    await tester.tap(find.text('Dirty'));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsOneWidget);
    expect(await dao.pendingUpserts(baby), isEmpty);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsNothing);
    final entry = container.read(todayLogProvider).requireValue.single;
    expect((await dao.pendingUpserts(baby)).single.id, entry.id);
    expect(entry.type, LogType.diaper);
    expect(entry.details.dirty, isTrue);
    expect(entry.details.wet, isNull);
  });

  testWidgets('dismissing the sheet or choosing details never quick saves', (
    tester,
  ) async {
    final container = await _today(tester);
    await _open(tester);
    await tester.tapAt(const Offset(20, 40));
    await tester.pumpAndSettle();
    expect(container.read(todayLogProvider).requireValue, isEmpty);
    await _open(tester);
    await tester.tap(find.byKey(const Key('quick_diaper_details')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('diaper_wet_toggle')), findsOneWidget);
    expect(find.byKey(const Key('diaper_note')), findsOneWidget);
    expect(container.read(todayLogProvider).requireValue, isEmpty);
  });

  testWidgets('the tile still opens history and a long press opens the form', (
    tester,
  ) async {
    await _today(tester);
    final tile = find.byKey(const Key('log_diaper'));
    await tester.longPress(tile);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('diaper_wet_toggle')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('add_diaper_log')), findsOneWidget);
  });
}
