import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/onboarding/providers/onboarding_providers.dart';
import '../../features/settings/providers/app_info_provider.dart';
import '../auth/auth_providers.dart';
import 'store_updates.dart';

// Capture once before the router starts. Completing onboarding later in this
// process must not trigger an update notice during the first session.
final onboardedAtLaunchProvider = FutureProvider<bool>(
  (ref) => ref.read(onboardingCompletedProvider.future),
);

final storeUpdatesProvider = Provider(
  (ref) => StoreUpdates(defaultTargetPlatform),
);
final updateClockProvider = Provider((ref) => DateTime.now);
final updateNoticeProvider = NotifierProvider<UpdateController, bool>(
  UpdateController.new,
);

class UpdateController extends Notifier<bool> {
  static const _key = 'enfold.update.nextCheckUtc';
  static const _day = Duration(days: 1);
  static const _week = Duration(days: 7);
  DateTime? _next;
  bool _checking = false;
  int _revision = 0;

  @override
  bool build() {
    ref.onDispose(() => _revision++);
    return false;
  }

  DateTime get _now => ref.read(updateClockProvider)().toUtc();

  Future<DateTime?> _deadline() async {
    if (_next != null) return _next;
    final value = await ref.read(secureStorageProvider).read(key: _key);
    final parsed = DateTime.tryParse(value ?? '')?.toUtc();
    // Discard corrupt dates and deadlines made impossible by a clock change.
    if (parsed == null || parsed.isAfter(_now.add(_week))) return null;
    return _next ??= parsed;
  }

  Future<void> _defer(Duration by) async {
    final until = _now.add(by);
    if (_next?.isAfter(until) == true) return;
    _next = until;
    try {
      await ref
          .read(secureStorageProvider)
          .write(key: _key, value: until.toIso8601String());
    } catch (_) {
      // Keep the in-memory deadline if the device store is unavailable.
    }
  }

  Future<void> checkIfDue() async {
    if (_checking || _next?.isAfter(_now) == true) return;
    _checking = true;
    final revision = _revision;
    try {
      final store = ref.read(storeUpdatesProvider);
      if (!store.release || kIsWeb) return;
      final info = await ref.read(appPackageInfoProvider.future);
      if (!store.automaticAllowed(info) || revision != _revision) return;
      final next = await _deadline();
      if (revision != _revision || next?.isAfter(_now) == true) return;
      // Count attempts, including offline attempts, across cold starts.
      state = false;
      await _defer(_day);
      if (revision != _revision) return;
      final status = await store.check(info);
      if (revision == _revision) state = status == UpdateStatus.available;
    } catch (_) {
      // Package metadata and storage failures must stay silent on Today.
      if (revision == _revision) state = false;
    } finally {
      _checking = false;
    }
  }

  Future<UpdateStatus> checkManually() async {
    final revision = ++_revision;
    try {
      final store = ref.read(storeUpdatesProvider);
      if (ref.read(appPackageInfoProvider).hasError) {
        ref.invalidate(appPackageInfoProvider);
      }
      final info = await ref.read(appPackageInfoProvider.future);
      final result = await store.check(info);
      if (revision == _revision && result != UpdateStatus.available) {
        state = false;
      }
      return result;
    } catch (_) {
      if (revision == _revision) state = false;
      return UpdateStatus.unavailable;
    }
  }

  Future<void> remindLater() {
    _revision++;
    state = false;
    return _defer(_week);
  }

  Future<bool> openStore() async {
    if (!await ref.read(storeUpdatesProvider).open()) return false;
    _revision++;
    state = false;
    try {
      // Opening the store manually must never shorten a seven-day reminder.
      await _deadline();
      await _defer(_day);
    } catch (_) {
      _next = _now.add(_day);
    }
    return true;
  }
}
