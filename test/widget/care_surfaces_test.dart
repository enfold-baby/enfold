import 'dart:convert';

import 'package:enfold/app.dart';
import 'package:enfold/features/logs/providers/logs_providers.dart';
import 'package:enfold/features/settings/providers/locale_providers.dart';
import 'package:enfold/features/today/models/care_log_details.dart';
import 'package:enfold/features/today/models/care_log_entry.dart';
import 'package:enfold/features/today/models/log_type.dart';
import 'package:enfold/features/today/models/nursing_session.dart';
import 'package:enfold/features/today/providers/today_log_provider.dart';
import 'package:enfold/l10n/generated/app_localizations.dart';
import 'package:enfold/services/care_surfaces/care_snapshot.dart';
import 'package:enfold/services/care_surfaces/care_surfaces.dart';
import 'package:enfold/services/database/database_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

class _Bridge {
  String? next;
  final snapshots = <Map<String, dynamic>>[];
  List<dynamic> get timers => snapshots.last['timers'] as List;
  String action(String name) => timers
      .expand((t) => t['actions'] as List)
      .map((a) => a['command'] as String)
      .firstWhere((a) => a.startsWith('$name/'));

  Future<void> send(WidgetTester tester, String command) async {
    next = command;
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      careChannel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('actionReady'),
      ),
      (_) {},
    );
    await tester.pumpAndSettle();
  }

  Future<ProviderContainer> mount(
    WidgetTester tester, {
    String language = 'en',
  }) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(careChannel, (call) async {
      switch (call.method) {
        case 'publish':
          snapshots.add(jsonDecode(call.arguments as String));
        case 'takeAction':
          final command = next;
          next = null;
          return command;
        case 'availability':
          return 'allowed';
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(careChannel, null));
    final container = createTestContainer();
    addTearDown(container.dispose);
    tester.view.physicalSize = const Size(320, 900);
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
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test(
    'a resumed stopwatch excludes pauses, and partner feeds expose no actions or personal data',
    () {
      final start = DateTime.utc(2026, 12, 16, 8);
      final session = NursingSession.start(NursingSide.left, start)
          .apply(NursingAction.pause, start.add(const Duration(seconds: 45)))
          .apply(NursingAction.resume, start.add(const Duration(seconds: 145)))
          .apply(
            NursingAction.switchSide,
            start.add(const Duration(seconds: 180)),
          );
      final feed = CareLogEntry(
        id: 'private-id',
        type: LogType.feed,
        loggedAt: start,
        pendingSync: false,
        loggedByUserId: 'private-user',
        loggedByDisplayName: 'Private name',
        note: 'Private note',
        details: CareLogDetails.fromNursing(session),
      );
      final snapshot = CareSnapshot(
        lookupAppL10n(const Locale('ro')),
        nursing: feed,
        userId: 'other',
      ).encode();
      expect(snapshot.toLowerCase(), isNot(contains('private')));
      final timer = jsonDecode(snapshot)['timers'].single;
      expect(timer['title'], 'Alăptare · Dreapta');
      expect(
        timer['base'],
        start.add(const Duration(seconds: 100)).millisecondsSinceEpoch,
      );
      expect(timer['actions'], isEmpty);
    },
  );

  testWidgets(
    'timers are opt-in, update with language and clear immediately when disabled',
    (tester) async {
      final bridge = _Bridge();
      final container = await bridge.mount(tester);
      final actions = container.read(careLogActionsProvider);
      final start = DateTime.now().subtract(const Duration(hours: 3));
      await actions.startSleepAt(start, note: 'Sensitive');
      await actions.startNursing(NursingSide.left);
      await tester.pumpAndSettle();
      expect(bridge.timers, isEmpty);
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      final toggle = find.byKey(const Key('lock_screen_timers'));
      await tester.scrollUntilVisible(
        toggle,
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(bridge.timers, hasLength(2));
      expect(bridge.timers.last['base'], start.millisecondsSinceEpoch);
      expect(bridge.snapshots.toString(), isNot(contains('Sensitive')));
      await container
          .read(localeOverrideProvider.notifier)
          .setLocale(const Locale('ro'));
      await tester.pumpAndSettle();
      expect(bridge.timers.last['title'], 'Doarme acum');
      expect(bridge.snapshots.last['diaper'], 'Scutec');
      expect(find.text('Cronometre pe ecranul de blocare'), findsOneWidget);
      await container.read(externalTimersProvider.notifier).setEnabled(false);
      await tester.pumpAndSettle();
      expect(bridge.timers, isEmpty);
      expect(container.read(openSleepProvider).requireValue, isNotNull);
      expect(container.read(openNursingProvider).requireValue, isNotNull);
    },
  );

  testWidgets(
    'cold launch nursing shortcut, pause, replay protection, switch, resume and finish',
    (tester) async {
      final bridge = _Bridge()..next = 'nurse';
      final container = await bridge.mount(tester, language: 'ro');
      expect(find.text('Cronometru de alăptare'), findsOneWidget);
      await container.read(externalTimersProvider.notifier).setEnabled(true);
      await tester.tap(find.byKey(const Key('nursing_start_left')));
      await tester.pumpAndSettle();
      final oldFinish = bridge.action('finish');
      await bridge.send(tester, bridge.action('pause'));
      expect(bridge.timers.single['paused'], contains('În pauză'));
      expect(bridge.timers.single['base'], isNull);
      await bridge.send(tester, oldFinish);
      expect(
        container
            .read(openNursingProvider)
            .requireValue!
            .details
            .nursing!
            .paused,
        isTrue,
      );
      await bridge.send(tester, bridge.action('switch'));
      await bridge.send(tester, bridge.action('resume'));
      expect(bridge.timers.single['title'], 'Alăptare · Dreapta');
      await bridge.send(tester, bridge.action('finish'));
      expect(bridge.timers, isEmpty);
      expect(container.read(openNursingProvider).requireValue, isNull);
    },
  );

  testWidgets('a shortcut asks which twin and respects a cancelled choice', (
    tester,
  ) async {
    final bridge = _Bridge();
    final container = await bridge.mount(tester, language: 'ro');
    final db = container.read(databaseProvider);
    final first = await db.careLogDao.ensureDefaultBaby();
    final second = await db.careLogDao.addBaby(name: 'Eva', isPreemie: false);
    await tester.pumpAndSettle();
    await bridge.send(tester, 'diaper');
    expect(find.byKey(const Key('quick_diaper_wet')), findsNothing);
    await tester.tapAt(const Offset(15, 16));
    await tester.pumpAndSettle();
    expect(await db.careLogDao.selectedBabyId(), second);
    expect(await db.select(db.careEvents).get(), isEmpty);
    await bridge.send(tester, 'diaper');
    await tester.tap(find.byKey(Key('baby_pick_$first')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quick_diaper_wet')));
    await tester.pumpAndSettle();
    expect((await db.select(db.careEvents).get()).single.babyId, first);
    await tester.pump(const Duration(seconds: 7)); // Finish the Undo window.    await tester.pumpAndSettle();
    await bridge.send(tester, 'feed');
    await tester.tap(find.byKey(Key('baby_pick_$second')));
    await tester.pumpAndSettle();
    expect(find.text('Eva'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a stale notification cannot wake a later sleep', (tester) async {
    final bridge = _Bridge();
    final container = await bridge.mount(tester);
    await container.read(externalTimersProvider.notifier).setEnabled(true);
    final actions = container.read(careLogActionsProvider);
    final first = await actions.startSleepNow();
    await tester.pumpAndSettle();
    final wake = bridge.action('wake');
    await bridge.send(tester, wake);
    expect(bridge.timers, isEmpty);
    expect(await actions.wakeFromSleep(first), isFalse);
    final second = await actions.startSleepNow();
    await tester.pumpAndSettle();
    await bridge.send(tester, wake);
    expect(container.read(openSleepProvider).requireValue!.id, second);
    await bridge.send(tester, bridge.action('wake'));
    expect(bridge.timers, isEmpty);
  });

  testWidgets('the diaper widget shortcut uses the same quick log and Undo', (
    tester,
  ) async {
    final bridge = _Bridge();
    final container = await bridge.mount(tester);
    await bridge.send(tester, 'diaper');
    await tester.tap(find.byKey(const Key('quick_diaper_wet')));
    await tester.pumpAndSettle();
    expect(
      container.read(todayLogProvider).requireValue.single.details.wet,
      isTrue,
    );
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(container.read(todayLogProvider).requireValue, isEmpty);
  });
}
