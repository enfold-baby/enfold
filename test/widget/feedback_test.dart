import 'dart:async';
import 'dart:convert';

import 'package:enfold/app.dart';
import 'package:enfold/features/settings/providers/app_info_provider.dart';
import 'package:enfold/features/today/models/log_type.dart';
import 'package:enfold/features/today/providers/today_log_provider.dart';
import 'package:enfold/l10n/generated/app_localizations.dart';
import 'package:enfold/services/api/enfold_api_client.dart';
import 'package:enfold/services/auth/auth_providers.dart';
import 'package:enfold/services/care_surfaces/care_surfaces.dart';
import 'package:enfold/services/database/database_provider.dart';
import 'package:enfold/services/updates/review_controller.dart';
import 'package:enfold/services/updates/store_updates.dart';
import 'package:enfold/services/updates/update_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../helpers/test_database.dart';

class _Store extends StoreUpdates {
  _Store(super.platform) : super(release: true);
  int visits = 0;
  int requests = 0;
  bool opens = true;

  @override
  bool automaticAllowed(AppPackageInfo info) => true;
  @override
  Future<UpdateStatus> check(AppPackageInfo info) async => UpdateStatus.current;
  @override
  Future<bool> prepareReview() async => true;
  @override
  Future<void> requestReview() async {
    requests++;
  }

  @override
  Future<bool> openReviewListing() async {
    visits++;
    return opens;
  }
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  Finder key(String value) => find.byKey(Key(value));
  late _Store store;
  late DateTime clock;
  late ProviderContainer container;
  late AppL10n l;
  final requests = <http.Request>[];
  late Future<http.Response> Function() reply;

  Future<void> mount(WidgetTester tester, String tag) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(careChannel, (call) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(careChannel, null));
    store = _Store(tag == 'ro' ? TargetPlatform.iOS : TargetPlatform.android);
    l = lookupAppL10n(Locale(tag));
    clock = DateTime.utc(2026, 1, 1);
    requests.clear();
    reply = () async => http.Response('{"status":"sent"}', 200);
    final client = EnfoldApiClient(
      httpClient: MockClient((req) async {
        requests.add(req);
        return reply();
      }),
    );
    container = createTestContainer(
      overrides: [
        storeUpdatesProvider.overrideWithValue(store),
        updateClockProvider.overrideWithValue(() => clock),
        apiClientProvider.overrideWithValue(client),
      ],
    );
    addTearDown(container.dispose);
    final settings = container.read(databaseProvider).settingsDao;
    await settings.setLanguageTag(tag);
    if (tag == 'ro') await settings.setThemeMode(ThemeMode.dark);
    tester.view.physicalSize = const Size(320, 840);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const EnfoldApp()),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.pumpAndSettle();
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> settings(WidgetTester tester) async {
    await tap(tester, find.text(l.navSettings));
    await tester.scrollUntilVisible(
      key('settings_feedback'),
      270,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  for (final tag in ['en', 'ro']) {
    testWidgets(
      '$tag private form, explicit reply address, and independent store controls',
      (tester) async {
        await mount(tester, tag);
        await settings(tester);
        expect(find.text(l.feedbackTitle), findsOneWidget);
        expect(
          find.text(tag == 'ro' ? l.reviewApple : l.reviewGoogle),
          findsOneWidget,
        );
        await tap(tester, key('settings_review_prompts'));
        expect(await container.read(reviewPromptsProvider.future), isFalse);
        await tap(tester, key('settings_feedback'));
        await tap(tester, key('feedback_send'));
        expect(find.text(l.feedbackRequired), findsOneWidget);
        expect(requests, isEmpty);
        await tap(tester, key('feedback_problem'));
        const message = 'Nu se deschide. Încerc din nou.';
        await tester.enterText(key('feedback_message'), '  $message ');
        await tester.enterText(key('feedback_email'), 'invalid');
        await tap(tester, key('feedback_send'));
        expect(find.text(l.settingsAccountInvalidEmail), findsOneWidget);
        expect(requests, isEmpty);
        const email = 'parent@example.org';
        await tester.enterText(key('feedback_email'), email);
        final result = Completer<http.Response>();
        reply = () => result.future;
        await tap(tester, key('feedback_send'));
        expect(find.text(l.feedbackSending), findsOneWidget);
        await tester.tap(key('feedback_send'));
        final sent = requests.single;
        expect(sent.url.path, '/v1/feedback');
        expect(sent.method, 'POST');
        expect(sent.headers.containsKey('Authorization'), isFalse);
        expect(jsonDecode(utf8.decode(sent.bodyBytes)), {
          'category': 'problem',
          'message': message,
          'reply_email': email,
        });
        result.complete(http.Response('{"status":"sent"}', 200));
        await tester.pumpAndSettle();
        expect(find.text(l.feedbackSent), findsOneWidget);
        expect(store.visits, 0);
        expect(store.requests, 0);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tap(tester, key('settings_rate'));
        expect(store.visits, 1);
        expect(store.requests, 0);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '$tag failed delivery keeps a draft without an email at 200% text',
      (tester) async {
        await mount(tester, tag);
        await settings(tester);
        await tap(tester, key('settings_feedback'));
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpAndSettle();
        await tap(tester, key('feedback_other'));
        await tester.enterText(key('feedback_message'), 'Test');
        for (final (code, error) in [
          (429, l.feedbackLimit),
          (503, l.feedbackFailed),
          (200, l.feedbackFailed),
        ]) {
          reply = () async => http.Response('{}', code);
          await tap(tester, key('feedback_send'));
          expect(find.text(error), findsOneWidget);
          expect(find.text('Test'), findsOneWidget);
          expect(key('feedback_copy'), findsOneWidget);
          expect(jsonDecode(requests.last.body), {
            'category': 'other',
            'message': 'Test',
          });
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'a failed store link shows an error without a custom review prompt',
    (tester) async {
      await mount(tester, 'en');
      await settings(tester);
      store.opens = false;
      await tap(tester, key('settings_rate'));
      expect(find.text(l.updateOpenError), findsOneWidget);
      expect(store.requests, 0);
    },
  );

  testWidgets(
    'a late delivery cannot pop another screen after leaving feedback',
    (tester) async {
      await mount(tester, 'en');
      await settings(tester);
      await tap(tester, key('settings_feedback'));
      await tester.enterText(key('feedback_message'), 'Test');
      final result = Completer<http.Response>();
      reply = () => result.future;
      await tap(tester, key('feedback_send'));
      await tester.binding.handlePopRoute();
      await tester.pump();
      result.complete(http.Response('{"status":"sent"}', 200));
      await tester.pumpAndSettle();
      expect(key('settings_feedback'), findsOneWidget);
      expect(find.text(l.feedbackSent), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'only a quiet return from populated Trends can request a review',
    (tester) async {
      await mount(tester, 'en');
      if (tester.binding.lifecycleState != AppLifecycleState.resumed) {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();
      }
      for (var i = 0; i < 7; i++) {
        clock = clock.add(const Duration(days: 1));
        await container.read(reviewPromptsProvider.notifier).recordVisit();
      }
      await tap(tester, find.text(l.navLogs));
      Future<void> explore() async {
        await tap(tester, find.text(l.logsTrends));
        await tap(tester, find.text(l.logsList));
      }

      Future<void> wait() async {
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
      }

      await explore();
      await wait();
      expect(store.requests, 0);
      await container.read(careLogActionsProvider).quickLog(LogType.diaper);
      await tester.pumpAndSettle();
      await explore();
      await tap(tester, find.text(l.navToday));
      await wait();
      expect(store.requests, 0);
      await tap(tester, find.text(l.navLogs));
      await explore();
      expect(store.requests, 0);
      await wait();
      expect(store.requests, 1);
      expect(store.visits, 0);
    },
  );
}
