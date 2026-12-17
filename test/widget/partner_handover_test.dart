import 'package:enfold/app.dart';
import 'package:enfold/features/medication/providers/medication_routine_providers.dart';
import 'package:enfold/features/onboarding/providers/onboarding_providers.dart';
import 'package:enfold/features/partner/providers/handover_providers.dart';
import 'package:enfold/features/settings/widgets/partner_section.dart';
import 'package:enfold/features/today/models/care_log_details.dart';
import 'package:enfold/services/api/api_exception.dart';
import 'package:enfold/services/api/enfold_api_client.dart';
import 'package:enfold/services/api/family_models.dart';
import 'package:enfold/services/auth/auth_providers.dart';
import 'package:enfold/services/auth/auth_session.dart';
import 'package:enfold/services/database/database_provider.dart';
import 'package:enfold/services/push/push_providers.dart';
import 'package:enfold/services/reminders/care_reminder_providers.dart';
import 'package:enfold/services/sync/sync_providers.dart';
import 'package:enfold/services/sync/sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

class _Auth extends AuthSessionNotifier {
  AuthSession _session(String id) => AuthSession(
    token: 'local',
    user: AuthUser(id: id, email: 'parent@example.org', displayName: 'Sam'),
  );

  @override
  Future<AuthSession?> build() async => _session('me');

  void switchTo(String? id) =>
      state = AsyncData(id == null ? null : _session(id));
}

class _Sync extends Fake implements SyncService {
  @override
  Future<SyncResult> syncAll({
    required AuthSession session,
    bool fullHistory = false,
    DateTime? historyStart,
  }) async => const SyncResult(pushed: 0);
}

enum _Link { shared, solo, offline, denied }

final _link = StateProvider((ref) => _Link.shared);

Future<ProviderContainer> _today(
  WidgetTester tester, {
  String language = 'en',
  bool imperial = false,
  bool solo = false,
}) async {
  final db = createTestDatabase();
  final container = ProviderContainer(
    overrides: [
      databaseProvider.overrideWithValue(db),
      authSessionProvider.overrideWith(_Auth.new),
      syncServiceProvider.overrideWithValue(_Sync()),
      onboardingCompletedProvider.overrideWith((ref) async => true),
      pushBootstrapProvider.overrideWith((ref) {}),
      careReminderBootstrapProvider.overrideWith((ref) {}),
      medicationRoutineBootstrapProvider.overrideWith((ref) {}),
      familyInfoProvider.overrideWith((ref) async {
        // Simulate the server changing independently of the current UI.
        final link = ref.read(_link);
        final user = ref.watch(authSessionProvider).valueOrNull?.user;
        if (user == null) return null;
        if (link == _Link.offline) throw ApiException('offline');
        if (link == _Link.denied) throw ApiException('denied', statusCode: 403);
        return FamilyInfo(
          id: 'family',
          members: [
            FamilyMember(
              id: user.id,
              email: user.email,
              displayName: user.displayName,
            ),
            if (link != _Link.solo)
              const FamilyMember(
                id: 'ada',
                email: 'ada@example.org',
                displayName: 'Ada',
              ),
          ],
        );
      }),
    ],
  );
  if (solo) container.read(_link.notifier).state = _Link.solo;
  await db.settingsDao.setLanguageTag(language);
  await db.settingsDao.setUseImperialUnits(imperial);
  await db.settingsDao.setUse24HourTime(true);
  final dao = db.careLogDao;
  final baby = await dao.ensureDefaultBaby();
  final now = DateTime.now();
  Future<void> log(
    String type,
    int minutes,
    CareLogDetails details, {
    String note = '',
    String author = 'ada',
  }) async {
    await dao.insertLog(
      babyId: baby,
      type: type,
      occurredAt: now.subtract(Duration(minutes: minutes)),
      detailsJson: details.toJsonString(),
      note: note,
      loggedByUserId: author,
      loggedByDisplayName: author == 'ada' ? 'Ada' : 'Sam',
    );
  }

  await log('sleep', 245, const CareLogDetails(durationMinutes: 205));
  await log(
    'feeding',
    215,
    const CareLogDetails(feedMode: 'formula', bottleMl: 90),
  );
  await log(
    'feeding',
    200,
    const CareLogDetails(feedMode: 'formula', bottleMl: 90),
    note: 'Settled after the second bottle.',
  );
  await log(
    'feeding',
    120,
    const CareLogDetails(feedMode: 'formula', bottleMl: 130),
    author: 'me',
  );
  await log('diaper', 12, const CareLogDetails(wet: true, dirty: true));
  tester.view.physicalSize = const Size(320, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const EnfoldApp()),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

void _handoverTest(
  String name,
  Future<void> Function(WidgetTester, ProviderContainer) verify, {
  String language = 'en',
  bool imperial = false,
  bool solo = false,
}) {
  testWidgets(name, (tester) async {
    final container = await _today(
      tester,
      language: language,
      imperial: imperial,
      solo: solo,
    );
    final db = container.read(databaseProvider);
    try {
      await verify(tester, container);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(Duration.zero);
      await db.close();
    }
  });
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  _handoverTest(
    'Today shows only partner changes and keeps them until acknowledged',
    (tester, container) async {
      final card = find.byKey(const Key('partner_handover_card'));
      expect(card, findsOneWidget);
      expect(find.text('While you were away'), findsOneWidget);
      expect(find.text('2 feeds · 180ml'), findsOneWidget);
      expect(find.text('1 diaper · 1 mixed'), findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.textContaining('3h 25m')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: card,
          matching: find.textContaining('Settled after', findRichText: true),
        ),
        findsOneWidget,
      );
      await _tap(tester, 'partner_handover_card');
      expect(find.text('Partner handover'), findsOneWidget);
      expect(find.textContaining('Ada · '), findsWidgets);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(card, findsOneWidget);
      await _tap(tester, 'partner_handover_card');
      await _tap(tester, 'handover_mark_read');
      expect(card, findsNothing);
      expect(find.byKey(const Key('partner_handover_button')), findsOneWidget);
      await _tap(tester, 'partner_handover_button');
      expect(find.text('Last 24 hours'), findsOneWidget);
      expect(find.text('2 feeds · 180ml'), findsOneWidget);
      await _tap(tester, 'handover_close');
      final dao = container.read(databaseProvider).careLogDao;
      await dao.insertLog(
        babyId: await dao.ensureDefaultBaby(),
        type: 'diaper',
        occurredAt: DateTime.now().subtract(const Duration(hours: 9)),
        detailsJson: const CareLogDetails(wet: true).toJsonString(),
        loggedByUserId: 'ada',
      );
      await tester.pumpAndSettle();
      expect(card, findsOneWidget);
      expect(find.text('1 diaper · 1 wet'), findsOneWidget);
      expect(find.text('2 feeds · 180ml'), findsNothing);
      await _tap(tester, 'partner_handover_card');
      await tester.tap(find.text('Last 24 hours'));
      await tester.pumpAndSettle();
      expect(find.text('2 feeds · 180ml'), findsOneWidget);
    },
  );

  _handoverTest(
    'Romanian on a narrow phone respects units and read state per user',
    (tester, container) async {
      expect(find.text('Cât ai lipsit'), findsOneWidget);
      expect(find.text('2 mese · 6.1 fl oz'), findsOneWidget);
      expect(find.text('1 scutec · 1 mixt'), findsOneWidget);
      await _tap(tester, 'partner_handover_card');
      expect(find.text('Rezumat de la partener'), findsOneWidget);
      expect(find.text('Am citit'), findsOneWidget);
      await _tap(tester, 'handover_mark_read');
      expect(find.text('Cât ai lipsit'), findsNothing);
      final auth = container.read(authSessionProvider.notifier) as _Auth;
      auth.switchTo('another');
      await tester.pumpAndSettle();
      expect(find.text('Cât ai lipsit'), findsOneWidget);
      auth.switchTo('me');
      await tester.pumpAndSettle();
      expect(find.text('Cât ai lipsit'), findsNothing);
      auth.switchTo(null);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('partner_handover_button')), findsNothing);
    },
    language: 'ro',
    imperial: true,
  );

  _handoverTest('solo families never show old partner activity', (
    tester,
    container,
  ) async {
    expect(container.read(handoverProvider), isNull);
    expect(find.byKey(const Key('partner_handover_button')), findsNothing);
    expect(find.byKey(const Key('partner_handover_card')), findsNothing);
    expect(find.byKey(const Key('log_feed')), findsOneWidget);
  }, solo: true);

  _handoverTest('refresh hides shared details when the partner has left', (
    tester,
    container,
  ) async {
    await _tap(tester, 'partner_handover_card');
    container.read(_link.notifier).state = _Link.solo;
    expect(find.text('Partner handover'), findsOneWidget);
    await _tap(tester, 'handover_refresh');
    expect(find.text('Partner updates are unavailable.'), findsOneWidget);
    expect(find.byKey(const Key('partner_handover_button')), findsNothing);
    expect(find.byKey(const Key('handover_mark_read')), findsNothing);
    expect(find.textContaining('Ada · '), findsNothing);
  });

  _handoverTest(
    'empty handover updates on sync and only a changed note reappears',
    (tester, container) async {
      final db = container.read(databaseProvider);
      await db.delete(db.careEvents).go();
      await tester.pumpAndSettle();
      await _tap(tester, 'partner_handover_button');
      expect(find.textContaining('No partner entries'), findsOneWidget);
      expect(find.byKey(const Key('handover_mark_read')), findsNothing);
      final occurred = DateTime.now().subtract(const Duration(minutes: 10));
      final babyId = await db.careLogDao.ensureDefaultBaby();
      Future<void> receiveNote(String note) async {
        await db.careLogDao.upsertRemoteCareEvents(
          babyId: babyId,
          events: [
            RemoteCareEvent(
              id: 'bottle',
              childId: babyId,
              type: 'feeding',
              occurredAt: occurred,
              details: const {'feed_mode': 'formula', 'bottle_ml': 90},
              note: note,
              createdByUserId: 'ada',
              createdByDisplayName: 'Ada',
            ),
          ],
        );
        await tester.pumpAndSettle();
      }

      await receiveNote('Hungry again');
      expect(find.text('Hungry again'), findsOneWidget);
      await _tap(tester, 'handover_mark_read');
      final card = find.byKey(const Key('partner_handover_card'));
      await receiveNote('Hungry again');
      expect(card, findsNothing);
      await receiveNote('Settled now');
      expect(card, findsOneWidget);
      expect(find.text('1 feed · 90ml'), findsOneWidget);
      expect(
        find.descendant(
          of: card,
          matching: find.textContaining('Settled now', findRichText: true),
        ),
        findsOneWidget,
      );
    },
  );

  _handoverTest(
    'offline fallback is scoped to verified family and cleared on denial',
    (tester, container) async {
      final link = container.read(_link.notifier);
      link.state = _Link.offline;
      container.invalidate(familyInfoProvider);
      await tester.pumpAndSettle();
      expect(find.textContaining('Showing saved entries'), findsOneWidget);
      link.state = _Link.denied;
      container.invalidate(familyInfoProvider);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('partner_handover_button')), findsNothing);
      link.state = _Link.offline;
      container.invalidate(familyInfoProvider);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('partner_handover_card')), findsNothing);
    },
  );
}
