import 'dart:async';

import 'package:enfold/features/settings/providers/app_info_provider.dart';
import 'package:enfold/features/today/providers/today_log_provider.dart';
import 'package:enfold/services/database/database_provider.dart';
import 'package:enfold/services/updates/review_controller.dart';
import 'package:enfold/services/updates/store_updates.dart';
import 'package:enfold/services/updates/update_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

class _Store extends StoreUpdates {
  _Store() : super(TargetPlatform.android, release: true);
  int requests = 0;
  int visits = 0;
  Completer<bool>? preparation;
  final preparing = Completer<void>();

  @override
  Future<bool> prepareReview() async {
    if (!preparing.isCompleted) preparing.complete();
    return preparation?.future ?? true;
  }

  @override
  Future<UpdateStatus> check(AppPackageInfo info) async =>
      UpdateStatus.available;

  @override
  Future<void> requestReview() async {
    requests++;
  }

  @override
  Future<bool> openReviewListing() async {
    visits++;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Store store;
  late DateTime clock;
  late ProviderContainer container;
  late ReviewController reviews;
  bool active = true;

  Future<void> start({
    String version = '1.3.0',
    String? source = 'com.android.vending',
    bool returning = true,
  }) async {
    final db = createTestDatabase();
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        appPackageInfoProvider.overrideWith(
          (ref) async => AppPackageInfo(
            appName: 'Enfold',
            version: version,
            buildNumber: '31',
            installerStore: source,
          ),
        ),
        storeUpdatesProvider.overrideWithValue(store),
        updateClockProvider.overrideWithValue(() => clock),
        onboardedAtLaunchProvider.overrideWith((ref) async => returning),
      ],
    );
    final current = container;
    addTearDown(() async {
      current.dispose();
      await db.close();
    });
    await container.read(onboardedAtLaunchProvider.future);
    reviews = container.read(reviewPromptsProvider.notifier);
    await container.read(reviewPromptsProvider.future);
  }

  Future<void> days(int n) async {
    for (var i = 0; i < n; i++) {
      await reviews.recordVisit();
      clock = clock.add(const Duration(days: 1));
    }
  }

  Future<void> pause() => reviews.afterTrends(stillIdle: () => active);

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    store = _Store();
    clock = DateTime.utc(2026, 1, 1, 12);
    active = true;
  });

  test(
    'seven distinct days, once per version and at least 180 days between attempts',
    () async {
      await start();
      for (var i = 0; i < 10; i++) {
        await reviews.recordVisit();
      }
      await days(6);
      await pause();
      expect(store.requests, 0);
      await days(1);
      await Future.wait([pause(), pause()]);
      expect(store.requests, 1);
      await start(version: '1.4.0');
      clock = clock.add(const Duration(days: 179));
      await pause();
      expect(store.requests, 1);
      clock = clock.add(const Duration(days: 1));
      await pause();
      expect(store.requests, 2);
      clock = clock.add(const Duration(days: 365));
      await start(version: '1.4.0');
      await pause();
      expect(store.requests, 2);
    },
  );

  test(
    'opt-out persists and the manual link stays available independently',
    () async {
      await start();
      await days(7);
      await reviews.setEnabled(false);
      await start();
      expect(await container.read(reviewPromptsProvider.future), isFalse);
      await pause();
      expect(store.requests, 0);
      expect(await reviews.openListing(), isTrue);
      expect(store.visits, 1);
      await reviews.setEnabled(true);
      await start();
      await pause();
      expect(store.requests, 0);
    },
  );

  test(
    'no automatic requests on first session, sideload, active writes or a pending update',
    () async {
      await start(returning: false);
      await days(7);
      await pause();
      await start(source: 'sideload');
      await pause();
      await start();
      container.read(careWritesProvider.notifier).state = 1;
      await pause();
      container.read(careWritesProvider.notifier).state = 0;
      await container.read(updateNoticeProvider.notifier).checkIfDue();
      expect(container.read(updateNoticeProvider), isTrue);
      await pause();
      expect(store.requests, 0);
    },
  );

  test('a timer on a sibling blocks a request', () async {
    await start();
    await days(7);
    final dao = container.read(databaseProvider).careLogDao;
    final id = await dao.ensureDefaultBaby();
    await dao.insertLog(
      babyId: id,
      type: 'sleep',
      occurredAt: clock,
      detailsJson: '{"sleep_in_progress":true}',
    );
    await dao.addBaby(name: 'Sam', isPreemie: false);
    expect(await dao.runningTimers(), hasLength(1));
    await pause();
    expect(store.requests, 0);
  });

  test(
    'cancel if the user leaves during Play preparation, with no redirect or consumed attempt',
    () async {
      await start();
      await days(7);
      store.preparation = Completer<bool>();
      await container.read(databaseProvider).careLogDao.ensureDefaultBaby();
      final pending = pause();
      await store.preparing.future;
      active = false;
      store.preparation!.complete(true);
      await pending;
      expect(store.requests, 0);
      expect(store.visits, 0);
      active = true;
      await pause();
      expect(store.requests, 1);
    },
  );

  test(
    'Play preparation and listing use separate methods and iOS skips preparation',
    () async {
      const channel = MethodChannel('baby.enfold.app/store_updates');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return call.method == 'requestReview' ? null : true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      const android = StoreUpdates(TargetPlatform.android);
      const ios = StoreUpdates(TargetPlatform.iOS);
      expect(await android.openReviewListing(), isTrue);
      expect(await android.prepareReview(), isTrue);
      await android.requestReview();
      expect(await ios.prepareReview(), isTrue);
      await ios.requestReview();
      expect(calls, [
        'openPlay',
        'prepareReview',
        'requestReview',
        'requestReview',
      ]);
    },
  );
}
