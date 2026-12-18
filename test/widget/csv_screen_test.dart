import 'dart:convert';

import 'package:enfold/app.dart';
import 'package:enfold/core/router/app_router.dart';
import 'package:enfold/services/database/app_database.dart';
import 'package:enfold/services/database/database_provider.dart';
import 'package:enfold/services/export/care_csv.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

void main() {
  const channel = MethodChannel('baby.enfold.app/csv');
  late AppDatabase db;
  late String baby;
  late List<MethodCall> saves;
  Uint8List? input;
  bool tooLarge = false;
  bool cancelSave = false;
  Finder key(String id) => find.byKey(Key('csv_$id'));

  Future<void> tap(WidgetTester tester, Finder target) async {
    if (target.evaluate().isEmpty) {
      await tester.dragUntilVisible(
        target,
        find.byType(ListView).last,
        const Offset(0, -250),
      );
    }
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester, {
    bool ro = false,
    bool settings = false,
  }) async {
    input = null;
    tooLarge = cancelSave = false;
    saves = [];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'open') {
        expect(call.arguments, CareCsv.maxBytes);
        if (tooLarge) throw PlatformException(code: 'too_large');
        return input;
      }
      expect(call.method, 'save');
      saves.add(call);
      return !cancelSave;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final container = createTestContainer();
    addTearDown(container.dispose);
    db = container.read(databaseProvider);
    baby = await db.careLogDao.ensureDefaultBaby();
    await db.settingsDao.setLanguageTag(ro ? 'ro' : 'en');
    tester.view.physicalSize = Size(
      settings
          ? 430
          : ro
          ? 320
          : 390,
      settings ? 3200 : 1100,
    );
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const EnfoldApp()),
    );
    await tester.pumpAndSettle();
    if (settings) {
      await tap(tester, find.text(ro ? 'Setări' : 'Settings'));
      await tap(tester, find.byKey(const Key('settings_csv')));
    } else {
      container.read(appRouterProvider).push(AppRoutes.csv);
      await tester.pumpAndSettle();
    }
  }

  testWidgets('Settings, date filters, private export and empty template', (
    tester,
  ) async {
    await open(tester, settings: true);
    expect(find.text('Care history (CSV)'), findsOneWidget);
    await tap(tester, key('export'));
    expect(find.text('No completed entries in this period.'), findsOneWidget);
    expect(saves, isEmpty);
    final today = DateTime.now();
    for (final days in [0, 6, 7, 30]) {
      await db.careLogDao.insertLog(
        babyId: baby,
        type: 'diaper',
        occurredAt: DateTime(today.year, today.month, today.day - days),
        note: 'day $days',
      );
    }
    for (final (choice, count) in [('week', 2), ('month', 3), ('all', 4)]) {
      await tap(tester, key(choice));
      await tap(tester, key('export'));
      expect(
        saves.last.arguments['name'],
        matches(r'^enfold-\d{4}-\d{2}-\d{2}\.csv$'),
      );
      final rows = CareCsv.decode(saves.last.arguments['bytes'] as Uint8List);
      expect(rows, hasLength(count));
      expect(rows.last.entry!.note, 'day 0');
    }
    await tap(tester, key('custom'));
    expect(find.byType(DateRangePickerDialog), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(key('all')).selected, isTrue);
    await tap(tester, key('template'));
    expect(CareCsv.decode(saves.last.arguments['bytes'] as Uint8List), isEmpty);
  });

  for (final ro in [false, true]) {
    testWidgets(
      'review, cancel, add only new rows and reimport in ${ro ? "RO" : "EN"}',
      (tester) async {
        await open(tester, ro: ro);
        await tap(tester, key('template'));
        expect(
          utf8.decode(saves.single.arguments['bytes'] as Uint8List),
          contains(ro ? 'Data și ora' : 'Date and time'),
        );
        input = utf8.encode(
          'type,occurred_at,note\n'
          'diaper,2026-03-26 16:25,Bună\n'
          'diaper,2026-03-26 16:25,Bună\n'
          'diaper,2026-02-31 16:25,Oops\n',
        );
        await tap(tester, key('open'));
        expect(
          find.text(ro ? 'Verifică importul' : 'Review import'),
          findsOneWidget,
        );
        expect(find.text('Bună'), findsOneWidget);
        await tap(tester, key('invalid'));
        expect(
          find.text(ro ? 'Verifică data și ora.' : 'Check the date and time.'),
          findsOneWidget,
        );
        await tap(tester, key('duplicates'));
        expect(
          find.text(ro ? 'Se repetă în fișier' : 'Repeated in this file'),
          findsOneWidget,
        );
        await tap(tester, find.text(ro ? 'Anulează' : 'Cancel'));
        expect(await db.select(db.careEvents).get(), isEmpty);
        await tap(tester, key('open'));
        expect(
          find.text(ro ? 'Adaugă o înregistrare' : 'Add 1 entry'),
          findsOneWidget,
        );
        await tap(tester, key('apply'));
        expect(
          find.text(ro ? 'S-a adăugat o înregistrare.' : '1 entry added.'),
          findsOneWidget,
        );
        expect((await db.select(db.careEvents).get()).single.note, 'Bună');
        await tap(tester, key('open'));
        expect(key('apply'), findsNothing);
        expect(
          find.text(
            ro
                ? 'Nu există înregistrări noi de adăugat.'
                : 'There are no new entries to add.',
          ),
          findsOneWidget,
        );
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'native cancellations are silent and file errors leave the database alone',
    (tester) async {
      await open(tester);
      await tap(tester, key('open'));
      cancelSave = true;
      await tap(tester, key('template'));
      expect(find.byType(SnackBar), findsNothing);
      input = utf8.encode('unrelated,file\nx,y');
      await tap(tester, key('open'));
      expect(find.textContaining('Couldn’t read this CSV'), findsOneWidget);
      tooLarge = true;
      await tap(tester, key('open'));
      expect(find.textContaining('Choose a shorter period'), findsOneWidget);
      expect(await db.select(db.careEvents).get(), isEmpty);
    },
  );
}
