import 'package:enfold/app.dart';
import 'package:enfold/features/today/models/care_log_details.dart';
import 'package:enfold/features/today/models/log_type.dart';
import 'package:enfold/features/today/models/nursing_session.dart';
import 'package:enfold/features/today/providers/today_log_provider.dart';
import 'package:enfold/services/database/database_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

Future<ProviderContainer> _today(
  WidgetTester tester, {
  String language = 'en',
  bool imperial = false,
}) async {
  final container = createTestContainer();
  addTearDown(container.dispose);
  tester.view.physicalSize = const Size(320, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await container.read(databaseProvider).settingsDao.setLanguageTag(language);
  await container
      .read(databaseProvider)
      .settingsDao
      .setUseImperialUnits(imperial);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const EnfoldApp()),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _open(WidgetTester tester) async {
  final button = find.byKey(const Key('quick_bottle_button'));
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  final custom = find.byKey(const Key('quick_bottle_custom'));

  testWidgets('large Romanian text gives the custom bottle field a full row', (
    tester,
  ) async {
    await _today(tester, language: 'ro', imperial: true);
    await _open(tester);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final save = find.byKey(const Key('quick_bottle_save'));
    for (final scale in [1.3, 2.0]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      await tester.pumpAndSettle();
      expect(tester.getRect(custom).bottom, lessThan(tester.getRect(save).top));
      expect(tester.getSize(custom).width, tester.getSize(save).width);
    }
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  });

  testWidgets(
    'a short screen keeps the custom amount and Save above the keyboard',
    (tester) async {
      final container = await _today(tester, language: 'ro');
      await _open(tester);
      await tester.enterText(custom, '85');
      tester.view.physicalSize = const Size(320, 568);
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      final save = find.byKey(const Key('quick_bottle_save'));
      for (final field in [custom, save]) {
        final bounds = tester.getRect(field);
        expect(bounds.top, greaterThan(0));
        expect(bounds.bottom, lessThanOrEqualTo(568 - 280));
      }
      await tester.tap(save);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(
        container.read(todayLogProvider).requireValue.single.details.bottleMl,
        85,
      );
      await tester.tap(find.text('Anulează'));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'one formula bottle at tap time, Undo leaves a partner feed intact',
    (tester) async {
      final container = await _today(tester);
      final dao = container.read(databaseProvider).careLogDao;
      final baby = await dao.ensureDefaultBaby();
      expect(find.text('Bottle'), findsOneWidget);
      await _open(tester);
      expect(find.text('Log a bottle'), findsOneWidget);
      final amount = tester.getCenter(find.text('120 ml'));
      final before = DateTime.now();
      await tester.tapAt(amount);
      await tester.tapAt(amount);
      await tester.pumpAndSettle();

      final entry = container.read(todayLogProvider).requireValue.single;
      expect(entry.type, LogType.feed);
      expect(entry.details.feedMode, 'formula');
      expect(entry.details.bottleMl, 120);
      expect(entry.details.breastDelivery, isNull);
      expect(
        entry.loggedAt.isBefore(before.subtract(const Duration(seconds: 1))),
        isFalse,
      );
      expect(find.text('Bottle logged · Formula · 120 ml'), findsOneWidget);
      expect(await dao.pendingUpserts(baby), isEmpty);

      final partner = await dao.insertLog(
        babyId: baby,
        type: LogType.feed.apiType,
        occurredAt: DateTime.now(),
        detailsJson: const CareLogDetails(
          feedMode: 'formula',
          bottleMl: 80,
        ).toJsonString(),
        loggedByUserId: 'partner',
      );
      await tester.pumpAndSettle();
      expect((await dao.pendingUpserts(baby)).single.id, partner);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(await dao.getActiveLog(entry.id), isNull);
      expect(container.read(todayLogProvider).requireValue.single.id, partner);
      await _open(tester);
      expect(find.text('80 ml'), findsOneWidget);
    },
  );

  testWidgets(
    'Romanian expressed milk, decimal comma and Undo on a narrow phone',
    (tester) async {
      final container = await _today(tester, language: 'ro', imperial: true);
      expect(find.text('Biberon'), findsOneWidget);
      await _open(tester);
      expect(find.text('Notează un biberon'), findsOneWidget);
      expect(find.text('Formulă'), findsOneWidget);
      await tester.tap(find.text('Lapte muls'));
      await tester.pumpAndSettle();
      await tester.enterText(custom, '3,5');
      await tester.tap(find.text('Salvează'));
      await tester.pumpAndSettle();
      final entry = container.read(todayLogProvider).requireValue.single;
      expect(entry.details.feedMode, 'breast');
      expect(entry.details.breastDelivery, 'pumped');
      expect(entry.details.breastSide, isNull);
      expect(entry.details.bottleMl, 104);
      expect(
        find.text('Biberon notat · Lapte muls · 3,5 fl oz'),
        findsOneWidget,
      );
      await tester.tap(find.text('Anulează'));
      await tester.pumpAndSettle();
      expect(container.read(todayLogProvider).requireValue, isEmpty);
      await _open(tester);
      expect(find.text('3,5 fl oz'), findsNothing);
    },
  );

  testWidgets('custom ml validates, keyboard saves and sync waits out Undo', (
    tester,
  ) async {
    final container = await _today(tester);
    final dao = container.read(databaseProvider).careLogDao;
    final baby = await dao.ensureDefaultBaby();
    await _open(tester);
    for (final value in ['0', '2.5', '-5']) {
      await tester.enterText(custom, value);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a whole number above 0 ml.'), findsOneWidget);
      expect(container.read(todayLogProvider).requireValue, isEmpty);
    }
    await tester.enterText(custom, '135');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsOneWidget);
    expect(await dao.pendingUpserts(baby), isEmpty);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsNothing);
    final entry = container.read(todayLogProvider).requireValue.single;
    expect(entry.details.bottleMl, 135);
    expect((await dao.pendingUpserts(baby)).single.id, entry.id);
    await _open(tester);
    expect(find.text('135 ml'), findsOneWidget);
  });

  testWidgets(
    'history repeats the exact expressed bottle without disturbing a nursing timer',
    (tester) async {
      final container = await _today(tester, imperial: true);
      final actions = container.read(careLogActionsProvider);
      await actions.saveLog(
        type: LogType.feed,
        occurredAt: DateTime.now().subtract(const Duration(minutes: 30)),
        details: const CareLogDetails(
          feedMode: 'breast',
          breastDelivery: 'pumped',
          bottleMl: 60,
        ),
      );
      await actions.startNursing(NursingSide.left);
      await tester.pumpAndSettle();
      final nursing = container.read(openNursingProvider).requireValue!;
      final tile = find.byKey(const Key('log_feed'));
      await tester.scrollUntilVisible(
        tile,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('add_feed_log')), findsOneWidget);
      await _open(tester);
      expect(find.text('2 fl oz'), findsOneWidget);
      await tester.tap(find.byKey(const Key('quick_bottle_60ml')));
      await tester.pumpAndSettle();
      expect(
        find.text('Bottle logged · Expressed milk · 2 fl oz'),
        findsOneWidget,
      );
      final dao = container.read(databaseProvider).careLogDao;
      final baby = await dao.ensureDefaultBaby();
      final rows = await dao.recentBottles(baby);
      expect(rows, hasLength(2));
      final details = CareLogDetails.fromJsonString(rows.first.detailsJson);
      expect(details.breastDelivery, 'pumped');
      expect(details.bottleMl, 60);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(await dao.recentBottles(baby), hasLength(1));
      expect((await dao.getOpenNursing(baby))!.id, nursing.id);
    },
  );

  testWidgets(
    'dismiss does nothing and details keeps milk and amount until the full form saves',
    (tester) async {
      final container = await _today(tester, language: 'ro', imperial: true);
      await _open(tester);
      await tester.tapAt(const Offset(20, 40));
      await tester.pumpAndSettle();
      expect(container.read(todayLogProvider).requireValue, isEmpty);
      await _open(tester);
      await tester.tap(find.text('Lapte muls'));
      await tester.pumpAndSettle();
      await tester.enterText(custom, '2,5');
      await tester.tap(find.text('Schimbă ora sau adaugă detalii'));
      await tester.pumpAndSettle();
      final amount = find.byKey(const Key('feed_amount'));
      await tester.scrollUntilVisible(
        amount,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(amount);
      expect(field.controller!.text, '2,5');
      expect(container.read(todayLogProvider).requireValue, isEmpty);
      await tester.tap(find.byKey(const Key('save_feed_log')));
      await tester.pumpAndSettle();
      final dao = container.read(databaseProvider).careLogDao;
      final row = (await dao.recentBottles(
        await dao.ensureDefaultBaby(),
      )).single;
      final details = CareLogDetails.fromJsonString(row.detailsJson);
      expect(details.breastDelivery, 'pumped');
      expect(details.bottleMl, 74);
    },
  );
}
