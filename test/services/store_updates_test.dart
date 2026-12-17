import 'dart:async';
import 'dart:convert';

import 'package:enfold/features/onboarding/providers/onboarding_providers.dart';
import 'package:enfold/features/settings/providers/app_info_provider.dart';
import 'package:enfold/services/updates/store_updates.dart';
import 'package:enfold/services/updates/update_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _channel = MethodChannel('baby.enfold.app/store_updates');
const _ios = StoreUpdates(TargetPlatform.iOS, release: true);
const _play = StoreUpdates(TargetPlatform.android, release: true);

AppPackageInfo _info([String? source]) => AppPackageInfo(
  appName: 'Enfold',
  version: '1.0.9',
  buildNumber: '28',
  installerStore: source,
);

Map<String, dynamic> _listing([Map<String, dynamic>? changes]) => {
  'resultCount': 1,
  'results': [
    {
      'trackId': 6811765288,
      'bundleId': 'baby.enfold.app',
      'version': '1.0.10',
      'minimumOsVersion': '15.0',
      ...?changes,
    },
  ],
};

class _FakeStore extends StoreUpdates {
  _FakeStore() : super(TargetPlatform.android, release: true);
  int checks = 0;
  bool opens = true;
  UpdateStatus status = UpdateStatus.available;
  Completer<UpdateStatus>? pending;

  @override
  Future<UpdateStatus> check(AppPackageInfo info) async {
    checks++;
    return pending?.future ?? status;
  }

  @override
  Future<bool> open() async => opens;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  test('only production installations can prompt automatically', () {
    expect(_ios.automaticAllowed(_info('com.apple')), isTrue);
    expect(_play.automaticAllowed(_info('com.android.vending')), isTrue);
    for (final source in [
      null,
      'com.apple.testflight',
      'com.apple.simulator',
      'sideload',
    ]) {
      expect(_ios.automaticAllowed(_info(source)), isFalse);
      expect(_play.automaticAllowed(_info(source)), isFalse);
    }
    const debug = StoreUpdates(TargetPlatform.android, release: false);
    expect(debug.automaticAllowed(_info('com.android.vending')), isFalse);
  });

  test(
    'Apple compares numeric marketing versions including missing patch and older listings',
    () {
      for (final item in {
        '1.0.9': UpdateStatus.available,
        '1.0.10': UpdateStatus.current,
        '1.1': UpdateStatus.current,
      }.entries) {
        expect(
          StoreUpdates.appleStatus(_listing(), item.key, '15'),
          item.value,
        );
      }
      expect(
        StoreUpdates.appleStatus(_listing({'version': '1.1'}), '1.1.0', '16.2'),
        UpdateStatus.current,
      );
    },
  );

  test(
    'invalid, mismatched and incompatible listings give no recommendation',
    () {
      for (final data in [
        null,
        {},
        {'resultCount': 0, 'results': []},
        _listing({'trackId': 12}),
        _listing({'bundleId': 'wrong.app'}),
        _listing({'minimumOsVersion': '17.0.1'}),
        _listing({'minimumOsVersion': null}),
        _listing({'version': '1.0-beta'}),
        _listing({'version': '1.2.3.4'}),
        _listing({'version': 100}),
      ]) {
        expect(
          StoreUpdates.appleStatus(data, '1.0', '17.0'),
          UpdateStatus.unavailable,
        );
      }
      expect(
        StoreUpdates.appleStatus(_listing(), 'invalid', '15'),
        UpdateStatus.unavailable,
      );
    },
  );

  test(
    'iOS uses the real storefront and sends only the public id and country',
    () async {
      String? country = 'RO';
      messenger.setMockMethodCallHandler(_channel, (call) async {
        expect(call.method, 'storefront');
        return country == null ? null : {'country': country, 'os': '17.2'};
      });
      final urls = <Uri>[];
      Future<UpdateStatus> check(String body) => http.runWithClient(
        () => _ios.check(_info('com.apple')),
        () => MockClient((req) async {
          urls.add(req.url);
          return http.Response(body, 200);
        }),
      );
      expect(await check(jsonEncode(_listing())), UpdateStatus.available);
      expect(
        urls.single,
        Uri.parse('https://itunes.apple.com/lookup?id=6811765288&country=ro'),
      );
      expect(await check('invalid json'), UpdateStatus.unavailable);
      country = null;
      expect(await check(''), UpdateStatus.unavailable);
      expect(urls, hasLength(2));
    },
  );

  test(
    'Android checks Play availability against the installed build code',
    () async {
      int? code;
      messenger.setMockMethodCallHandler(_channel, (call) async {
        expect(call.method, 'checkPlay');
        return code;
      });
      for (final entry in {
        null: UpdateStatus.unavailable,
        0: UpdateStatus.current,
        27: UpdateStatus.current,
        28: UpdateStatus.current,
        29: UpdateStatus.available,
      }.entries) {
        code = entry.key;
        expect(await _play.check(_info()), entry.value);
      }
      messenger.setMockMethodCallHandler(
        _channel,
        (call) async => throw PlatformException(code: 'unavailable'),
      );
      expect(await _play.check(_info()), UpdateStatus.unavailable);
      messenger.setMockMethodCallHandler(
        _channel,
        (call) async => call.method == 'openPlay',
      );
      expect(await _play.open(), isTrue);
    },
  );

  test(
    'the original onboarding state is retained through the first session',
    () async {
      var onboarded = false;
      final container = ProviderContainer(
        overrides: [
          onboardingCompletedProvider.overrideWith((ref) async => onboarded),
        ],
      );
      addTearDown(container.dispose);
      expect(await container.read(onboardedAtLaunchProvider.future), isFalse);
      onboarded = true;
      container.invalidate(onboardingCompletedProvider);
      expect(await container.read(onboardingCompletedProvider.future), isTrue);
      expect(await container.read(onboardedAtLaunchProvider.future), isFalse);
    },
  );

  group('local reminder policy', () {
    late DateTime now;
    late _FakeStore store;
    late ProviderContainer container;
    UpdateController launch() {
      container = ProviderContainer(
        overrides: [
          storeUpdatesProvider.overrideWithValue(store),
          updateClockProvider.overrideWithValue(() => now),
          appPackageInfoProvider.overrideWith(
            (ref) async => _info('com.android.vending'),
          ),
        ],
      );
      addTearDown(container.dispose);
      return container.read(updateNoticeProvider.notifier);
    }

    setUp(() {
      now = DateTime.utc(2026, 12, 16, 9);
      store = _FakeStore();
      FlutterSecureStorage.setMockInitialValues({});
    });

    test(
      'deduplicates automatic checks, including offline attempts and restarts',
      () async {
        store.status = UpdateStatus.unavailable;
        final controller = launch();
        await Future.wait([controller.checkIfDue(), controller.checkIfDue()]);
        expect(container.read(updateNoticeProvider), isFalse);
        now = now.add(const Duration(hours: 23, minutes: 59));
        await launch().checkIfDue();
        expect(store.checks, 1);
        now = now.add(const Duration(minutes: 1));
        store.status = UpdateStatus.available;
        await launch().checkIfDue();
        expect(store.checks, 2);
        expect(container.read(updateNoticeProvider), isTrue);
      },
    );

    test(
      'manual checks and store visits preserve the seven-day snooze',
      () async {
        final first = launch();
        await first.checkIfDue();
        await first.remindLater();
        expect(container.read(updateNoticeProvider), isFalse);
        now = now.add(const Duration(days: 3));
        final settings = launch();
        expect(await settings.checkManually(), UpdateStatus.available);
        expect(container.read(updateNoticeProvider), isFalse);
        expect(await settings.openStore(), isTrue);
        now = now.add(const Duration(days: 3, hours: 23));
        await launch().checkIfDue();
        expect(store.checks, 2);
        now = now.add(const Duration(hours: 1));
        await launch().checkIfDue();
        expect(store.checks, 3);
        expect(container.read(updateNoticeProvider), isTrue);
      },
    );

    test(
      'only successful store handoff dismisses and restarts the daily wait',
      () async {
        final controller = launch();
        await controller.checkIfDue();
        now = now.add(const Duration(hours: 3));
        store.opens = false;
        expect(await controller.openStore(), isFalse);
        expect(container.read(updateNoticeProvider), isTrue);
        store.opens = true;
        expect(await controller.openStore(), isTrue);
        expect(container.read(updateNoticeProvider), isFalse);
        now = now.add(const Duration(hours: 23));
        await launch().checkIfDue();
        expect(store.checks, 1);
      },
    );

    test('an old response cannot bring back a dismissed card', () async {
      final controller = launch();
      store.pending = Completer<UpdateStatus>();
      final checking = controller.checkIfDue();
      await Future<void>.delayed(Duration.zero);
      expect(store.checks, 1);
      await controller.remindLater();
      store.pending!.complete(UpdateStatus.available);
      await checking;
      expect(container.read(updateNoticeProvider), isFalse);
    });
  });
}
