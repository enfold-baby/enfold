import 'dart:async';

import 'package:enfold/features/settings/widgets/partner_section.dart';
import 'package:enfold/services/api/enfold_api_client.dart';
import 'package:enfold/services/api/family_models.dart';
import 'package:enfold/services/auth/auth_providers.dart';
import 'package:enfold/services/auth/auth_session.dart';
import 'package:enfold/services/push/fcm_token_source.dart';
import 'package:enfold/services/push/push_providers.dart';
import 'package:enfold/services/sync/periodic_sync.dart';
import 'package:enfold/services/sync/sync_providers.dart';
import 'package:enfold/services/sync/sync_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/localized_app.dart';

class _Auth extends AuthSessionNotifier {
  static const session = AuthSession(
    token: 'test',
    user: AuthUser(id: 'me', email: '', displayName: ''),
  );
  @override
  Future<AuthSession?> build() async => session;

  @override
  Future<void> checkSession() async {}

  @override
  Future<void> signOut() async => state = const AsyncData(null);
}

class _Activity extends NoOpFcmTokenSource {
  final messages = StreamController<void>.broadcast(sync: true);

  @override
  Stream<void> partnerActivity() => messages.stream;
}

class _Sync extends Fake implements SyncService {
  int downloads = 0;
  int fullSyncs = 0;
  bool offline = false;
  bool running = false;
  bool overlapping = false;
  String? family;
  Completer<void>? gate;
  DateTime? start;
  bool entireHistory = false;

  Future<SyncResult> _perform() async {
    if (running) overlapping = true;
    running = true;
    if (gate != null) await gate!.future;
    running = false;
    return SyncResult(pushed: 0, error: offline ? 'offline' : null);
  }

  @override
  Future<SyncResult> syncAll({
    required AuthSession session,
    bool fullHistory = false,
    DateTime? historyStart,
  }) {
    fullSyncs++;
    start = historyStart;
    entireHistory = fullHistory;
    return _perform();
  }

  @override
  Future<SyncResult> pullRemote({
    required AuthSession session,
    bool fullHistory = false,
    DateTime? historyStart,
    String? expectedFamily,
    bool Function()? canApply,
  }) {
    if (canApply!()) family = expectedFamily;
    downloads++;
    return _perform();
  }
}

class _Harness {
  final sync = _Sync();
  final activity = _Activity();
  bool shared = true;
  late final ProviderContainer container;
  late final PeriodicSyncController controller;
  SyncActions get actions => container.read(syncActionsProvider);

  Future<void> pump(WidgetTester tester, {String language = 'en'}) async {
    container = ProviderContainer(
      overrides: [
        authSessionProvider.overrideWith(_Auth.new),
        syncServiceProvider.overrideWithValue(sync),
        fcmTokenSourceProvider.overrideWithValue(activity),
        familyInfoProvider.overrideWith((ref) async {
          final signedIn = ref.watch(authSessionProvider).valueOrNull != null;
          if (!signedIn) return null;
          return FamilyInfo(
            id: 'family',
            members: [
              const FamilyMember(id: 'me', email: '', displayName: ''),
              if (shared)
                const FamilyMember(id: 'partner', email: '', displayName: ''),
            ],
          );
        }),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(activity.messages.close);
    await container.read(authSessionProvider.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: localizedApp(
          Scaffold(body: SingleChildScrollView(child: _Host(this))),
          locale: Locale(language),
        ),
      ),
    );
    await tester.pumpAndSettle();
    controller.start();
  }
}

class _Host extends ConsumerStatefulWidget {
  const _Host(this.harness);
  final _Harness harness;
  @override
  ConsumerState<_Host> createState() => _HostState();
}

class _HostState extends ConsumerState<_Host> {
  @override
  void initState() {
    super.initState();
    widget.harness.controller = PeriodicSyncController(ref);
  }

  @override
  void dispose() {
    widget.harness.controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const PartnerSection();
}

void main() {
  for (final lang in ['en', 'ro']) {
    testWidgets(
      'linked households refresh care only every ten seconds ($lang)',
      (tester) async {
        final h = _Harness();
        await h.pump(tester, language: lang);
        expect(
          find.textContaining(
            lang == 'en'
                ? 'even with notifications off'
                : 'chiar și cu notificările oprite',
          ),
          findsOneWidget,
        );
        await tester.pump(const Duration(seconds: 9));
        expect(h.sync.downloads, 0);
        await tester.pump(const Duration(seconds: 1));
        expect(h.sync.downloads, 1);
        expect(h.sync.family, "family");
        expect(h.sync.fullSyncs, 0);
        expect(h.container.read(lastSuccessfulSyncProvider), isNotNull);
        await tester.pump(const Duration(seconds: 35));
        expect(h.sync.fullSyncs, 1);
      },
    );
  }

  testWidgets(
    'notifications coalesce, even during a slow request, and polling pauses in background',
    (tester) async {
      final h = _Harness();
      await h.pump(tester);
      final gate = h.sync.gate = Completer<void>();
      for (var i = 0; i < 5; i++) {
        h.activity.messages.add(null);
      }
      await tester.pump(const Duration(milliseconds: 400));
      expect(h.sync.downloads, 1);
      h.activity.messages.add(null);
      await tester.pump(const Duration(milliseconds: 400));
      h.activity.messages.add(null);
      await tester.pump(const Duration(seconds: 11));
      expect(h.sync.downloads, 1);
      gate.complete();
      await tester.pump();
      expect(h.sync.downloads, 2);
      expect(h.sync.overlapping, isFalse);
      expect(h.sync.fullSyncs, 0);
      h.controller.didChangeAppLifecycleState(AppLifecycleState.paused);
      h.activity.messages.add(null);
      await tester.pump(const Duration(minutes: 2));
      expect(h.sync.downloads, 2);
      expect(h.sync.fullSyncs, 0);
      h.controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(h.sync.fullSyncs, 1);
      h.controller.dispose();
      expect(h.activity.messages.hasListener, isFalse);
      await tester.pump(const Duration(minutes: 2));
      expect(h.sync.fullSyncs, 1);
    },
  );

  testWidgets(
    'only current linked members get faster refresh and sign-out stops all work',
    (tester) async {
      final h = _Harness()..shared = false;
      await h.pump(tester);
      h.activity.messages.add(null);
      await tester.pump(const Duration(seconds: 20));
      expect(h.sync.downloads, 0);
      h.shared = true;
      h.container.invalidate(familyInfoProvider);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 10));
      expect(h.sync.downloads, 1);
      h.activity.messages.add(null);
      h.shared = false;
      h.container.invalidate(familyInfoProvider);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 11));
      expect(h.sync.downloads, 1);
      await h.container.read(authSessionProvider.notifier).signOut();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 2));
      expect(h.sync.downloads, 1);
      expect(h.sync.fullSyncs, 0);
      expect(h.container.read(lastSuccessfulSyncProvider), isNull);
    },
  );

  testWidgets(
    'offline retries include uploads, back off and return to fast reads on recovery',
    (tester) async {
      final h = _Harness();
      await h.pump(tester);
      h.sync.offline = true;
      await tester.pump(const Duration(seconds: 10));
      expect(h.sync.downloads, 1);
      expect(h.container.read(lastSyncResultProvider)?.ok, isFalse);
      var retries = 0;
      for (final delay in [5, 10, 20, 45, 45]) {
        await tester.pump(Duration(seconds: delay - 1));
        expect(h.sync.fullSyncs, retries);
        await tester.pump(const Duration(seconds: 1));
        expect(h.sync.fullSyncs, ++retries);
      }
      expect(h.sync.downloads, 1);
      h.sync.offline = false;
      await h.actions.syncIfSignedIn();
      await tester.pumpAndSettle();
      expect(h.container.read(lastSyncResultProvider)?.ok, isTrue);
      await tester.pump(const Duration(seconds: 10));
      expect(h.sync.downloads, 2);
    },
  );

  testWidgets(
    'pending saves, history and partner reads share a serialized follow-up',
    (tester) async {
      final h = _Harness();
      await h.pump(tester);
      final gate = h.sync.gate = Completer<void>();
      final first = h.actions.syncIfSignedIn();
      final requests = [
        h.actions.refreshPartnerCare('family'),
        h.actions.syncIfSignedIn(historyStart: DateTime(2026, 1, 7)),
        h.actions.syncIfSignedIn(historyStart: DateTime(2026, 1, 1)),
        h.actions.syncIfSignedIn(),
      ];
      expect(h.sync.fullSyncs, 1);
      gate.complete();
      await Future.wait([first, ...requests]);
      expect(h.sync.start, DateTime(2026, 1, 1));
      expect(h.sync.fullSyncs, 2);
      expect(h.sync.downloads, 0);
      h.sync.gate = Completer<void>();
      final current = h.actions.syncIfSignedIn();
      final full = h.actions.syncIfSignedIn(fullHistory: true);
      final recent = h.actions.syncIfSignedIn();
      h.sync.gate!.complete();
      await Future.wait([current, full, recent]);
      expect(h.sync.entireHistory, isTrue);
      expect(h.sync.fullSyncs, 4);
    },
  );
}
