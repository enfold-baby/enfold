import 'dart:async';

import 'package:enfold/app.dart';
import 'package:enfold/features/logs/providers/logs_providers.dart';
import 'package:enfold/features/settings/providers/app_info_provider.dart';
import 'package:enfold/features/today/models/nursing_session.dart';
import 'package:enfold/features/today/providers/today_log_provider.dart';
import 'package:enfold/l10n/generated/app_localizations.dart';
import 'package:enfold/services/care_surfaces/care_surfaces.dart';
import 'package:enfold/services/database/database_provider.dart';
import 'package:enfold/services/updates/store_updates.dart';
import 'package:enfold/services/updates/update_controller.dart';
import 'package:enfold/widgets/store_update_notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

class _Store extends StoreUpdates {
  _Store() : super(TargetPlatform.android, release: true);
  int checks = 0;
  int visits = 0;
  bool opens = true;
  UpdateStatus status = UpdateStatus.available;
  Completer<UpdateStatus>? pending;

  @override
  bool automaticAllowed(AppPackageInfo info) => true;

  @override
  Future<UpdateStatus> check(AppPackageInfo info) async {
    checks++;
    return pending?.future ?? status;
  }

  @override
  Future<bool> open() async {
    visits++;
    return opens;
  }
}

Future<ProviderContainer> _mount(
  WidgetTester tester,
  _Store store, {
  String language = 'en',
  bool firstSession = false,
  bool shortcut = false,
  bool sleeping = false,
}) async {
  final container = createTestContainer(
    overrides: [
      storeUpdatesProvider.overrideWithValue(store),
      if (firstSession)
        onboardedAtLaunchProvider.overrideWith((ref) async => false),
    ],
  );
  addTearDown(container.dispose);
  tester.view.physicalSize = const Size(320, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final settings = container.read(databaseProvider).settingsDao;
  await settings.setLanguageTag(language);
  if (language == 'ro') await settings.setThemeMode(ThemeMode.dark);
  if (sleeping) await container.read(careLogActionsProvider).startSleepNow();
  final messenger = tester.binding.defaultBinaryMessenger;
  var pending = shortcut;
  messenger.setMockMethodCallHandler(careChannel, (call) async {
    if (call.method == 'takeAction' && pending) {
      pending = false;
      return 'open';
    }
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(careChannel, null));
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const EnfoldApp()),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _scroll(WidgetTester tester, Finder target) async {
  await tester.scrollUntilVisible(
    target,
    270,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  for (final language in ['en', 'ro']) {
    final l10n = lookupAppL10n(Locale(language));
    testWidgets(
      '$language Today can snooze, Settings checks manually and opens the store',
      (tester) async {
        final store = _Store();
        await _mount(tester, store, language: language);
        expect(store.checks, 1);
        await _scroll(tester, find.text(l10n.updateLater));
        expect(find.text(l10n.updateTitle), findsOneWidget);
        expect(find.text(l10n.updateBody), findsOneWidget);
        expect(find.text(l10n.updateOpen), findsOneWidget);
        await tester.tap(find.text(l10n.updateLater));
        await tester.pumpAndSettle();
        expect(find.byType(StoreUpdateNotice), findsNothing);
        expect(store.visits, 0);
        await tester.tap(find.text(l10n.navSettings));
        await tester.pumpAndSettle();
        final check = find.text(l10n.updateCheck);
        await _scroll(tester, check);
        store.status = UpdateStatus.unavailable;
        await tester.tap(check);
        await tester.pumpAndSettle();
        expect(find.text(l10n.updateUnavailable), findsOneWidget);
        expect(find.text(l10n.updateCurrent), findsNothing);
        store.status = UpdateStatus.current;
        await tester.tap(check);
        await tester.pumpAndSettle();
        expect(find.text(l10n.updateCurrent), findsOneWidget);
        store.pending = Completer<UpdateStatus>();
        await tester.tap(check);
        await tester.pump();
        expect(find.text(l10n.updateChecking), findsOneWidget);
        store.pending!.complete(UpdateStatus.available);
        await tester.pumpAndSettle();
        expect(store.checks, 4);
        final open = find.text(l10n.updateOpen);
        await _scroll(tester, open);
        expect(find.text(l10n.updateLater), findsNothing);
        await tester.tap(open);
        await tester.pumpAndSettle();
        expect(store.visits, 1);
        expect(find.byType(StoreUpdateNotice), findsNothing);
        await tester.tap(find.text(l10n.navToday));
        await tester.pumpAndSettle();
        expect(store.checks, 4);
        expect(find.byType(StoreUpdateNotice), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'a failed store launch leaves the Today card available to retry',
    (tester) async {
      final store = _Store()..opens = false;
      await _mount(tester, store, language: 'ro');
      final open = find.text('Actualizează');
      await _scroll(tester, open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(find.textContaining('Nu am putut deschide'), findsOneWidget);
      store.opens = true;
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(store.visits, 2);
      expect(find.byType(StoreUpdateNotice), findsNothing);
    },
  );

  testWidgets('a store response during a new sleep waits until wake-up', (
    tester,
  ) async {
    final store = _Store()..pending = Completer<UpdateStatus>();
    final container = await _mount(tester, store);
    expect(store.checks, 1);
    final actions = container.read(careLogActionsProvider);
    final sleepId = await actions.startSleepNow();
    await tester.pumpAndSettle();
    store.pending!.complete(UpdateStatus.available);
    await tester.pumpAndSettle();
    expect(container.read(updateNoticeProvider), isTrue);
    expect(find.byType(StoreUpdateNotice), findsNothing);
    await actions.wakeFromSleep(sleepId);
    await tester.pumpAndSettle();
    await _scroll(tester, find.byType(StoreUpdateNotice));
    expect(store.checks, 1);
  });

  testWidgets('first session is quiet', (tester) async {
    final store = _Store();
    await _mount(tester, store, firstSession: true);
    expect(store.checks, 0);
    expect(find.byType(StoreUpdateNotice), findsNothing);
  });

  testWidgets(
    'a shortcut suppresses checks until an ordinary foreground session',
    (tester) async {
      final store = _Store();
      await _mount(tester, store, shortcut: true);
      expect(store.checks, 0);
      for (final state in [
        AppLifecycleState.resumed,
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        if (tester.binding.lifecycleState != state) {
          tester.binding.handleAppLifecycleStateChanged(state);
          await tester.pump();
        }
      }
      await tester.pumpAndSettle();
      expect(store.checks, 1);
    },
  );

  testWidgets(
    'sleep, active and paused nursing, sheets and quick diaper Undo take priority',
    (tester) async {
      final store = _Store();
      final container = await _mount(tester, store, sleeping: true);
      final actions = container.read(careLogActionsProvider);
      expect(store.checks, 0);
      await actions.startNursing(NursingSide.left);
      await tester.pumpAndSettle();
      await actions.wakeFromSleep(
        container.read(openSleepProvider).requireValue!.id,
      );
      await tester.pumpAndSettle();
      expect(store.checks, 0);
      final feed = container.read(openNursingProvider).requireValue!;
      await actions.changeNursing(feed.id, NursingAction.pause);
      await tester.pumpAndSettle();
      expect(store.checks, 0);
      await actions.changeNursing(feed.id, NursingAction.finish);
      await tester.pumpAndSettle();
      expect(store.checks, 1);
      tester.view.physicalSize = const Size(320, 1680);
      await tester.pumpAndSettle();
      expect(find.byType(StoreUpdateNotice), findsOneWidget);
      final diaper = find.byKey(const Key('quick_diaper_button'));
      await tester.ensureVisible(diaper);
      await tester.pumpAndSettle();
      await tester.tap(diaper);
      await tester.pumpAndSettle();
      expect(find.byType(StoreUpdateNotice), findsNothing);
      await tester.tap(find.byKey(const Key('quick_diaper_wet')));
      await tester.pumpAndSettle();
      expect(find.byType(StoreUpdateNotice), findsNothing);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      await _scroll(tester, find.byType(StoreUpdateNotice));
      expect(store.checks, 1);
    },
  );
}
