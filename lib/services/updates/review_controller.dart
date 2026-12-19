import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/settings/providers/app_info_provider.dart';
import '../../features/today/providers/today_log_provider.dart';
import '../auth/auth_providers.dart';
import '../database/database_provider.dart';
import 'update_controller.dart';

final reviewPromptsProvider = AsyncNotifierProvider<ReviewController, bool>(
  ReviewController.new,
);

/// Device-only. Nothing about feedback, a particular baby, or the user's
/// rating is available to this decision. The store can silently skip a request.
class ReviewController extends AsyncNotifier<bool> {
  static const _enabled = 'enfold.review.enabled';
  static const _usage = 'enfold.review.days';
  static const _attempt = 'enfold.review.attempt';
  static const _minimumDays = 7;
  static const _cooldown = Duration(days: 180);
  bool _checking = false;
  bool _recording = false;
  bool _openedListing = false;

  DateTime get _now => ref.read(updateClockProvider)();

  @override
  Future<bool> build() async {
    final value = await ref.read(secureStorageProvider).read(key: _enabled);
    return value == null || value == 'on';
  }

  Future<void> setEnabled(bool enabled) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      await ref
          .read(secureStorageProvider)
          .write(key: _enabled, value: enabled ? 'on' : 'off');
      return enabled;
    });
  }

  Future<({int count, int last})> _days() async {
    final raw = await ref.read(secureStorageProvider).read(key: _usage);
    if (raw == null) return (count: 0, last: 0);
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return (count: map['count'] as int, last: map['last'] as int);
  }

  /// Count real foreground days, independent of imports and partner activity.
  /// Only the count and most recent date are needed. Stop writing at seven.
  Future<void> recordVisit() async {
    if (_recording) return;
    _recording = true;
    try {
      final store = ref.read(storeUpdatesProvider);
      if (!store.release ||
          !await future ||
          !store.automaticAllowed(
            await ref.read(appPackageInfoProvider.future),
          )) {
        return;
      }
      final days = await _days();
      final now = _now;
      final day = now.year * 10000 + now.month * 100 + now.day;
      if (days.count >= _minimumDays || day <= days.last) return;
      await ref
          .read(secureStorageProvider)
          .write(
            key: _usage,
            value: jsonEncode({'count': days.count + 1, 'last': day}),
          );
    } catch (_) {
      // Unavailable storage or package metadata should simply skip a day.
    } finally {
      _recording = false;
    }
  }

  Future<void> _remember(String version) async {
    await ref
        .read(secureStorageProvider)
        .write(
          key: _attempt,
          value: jsonEncode({
            'version': version,
            'time': _now.toUtc().toIso8601String(),
          }),
        );
  }

  /// A deliberate Settings action must work even when prompts are disabled
  /// or the platform would suppress a dialog due to its own quota.
  Future<bool> openListing() async {
    if (!await ref.read(storeUpdatesProvider).openReviewListing()) return false;
    _openedListing = true;
    try {
      await _remember((await ref.read(appPackageInfoProvider.future)).version);
    } catch (_) {
      // The store was still opened.
    }
    return true;
  }

  Future<void> afterTrends({required bool Function() stillIdle}) async {
    if (_checking || !stillIdle()) return;
    _checking = true;
    try {
      bool allowed() =>
          stillIdle() &&
          !_openedListing &&
          state.asData?.value == true &&
          ref.read(onboardedAtLaunchProvider).asData?.value == true &&
          !ref.read(updateNoticeProvider) &&
          ref.read(careWritesProvider) == 0;
      final store = ref.read(storeUpdatesProvider);
      if (!store.release || !await future || !allowed()) return;
      final info = await ref.read(appPackageInfoProvider.future);
      if (!store.automaticAllowed(info) ||
          info.version.isEmpty ||
          (await _days()).count < _minimumDays) {
        return;
      }
      final previous = await ref
          .read(secureStorageProvider)
          .read(key: _attempt);
      if (previous != null) {
        final last = jsonDecode(previous) as Map<String, dynamic>;
        if (last['version'] == info.version ||
            _now.toUtc().difference(DateTime.parse(last['time'] as String)) <
                _cooldown) {
          return;
        }
      }
      final dao = ref.read(databaseProvider).careLogDao;
      if (!allowed() ||
          (await dao.runningTimers()).isNotEmpty ||
          !allowed() ||
          !await store.prepareReview()) {
        return;
      }
      // Play preparation can take time. Recheck all siblings, the visible
      // route and any interaction before handing over to the native UI.
      if (!allowed() || (await dao.runningTimers()).isNotEmpty || !allowed()) {
        return;
      }
      await _remember(info.version);
      if (allowed()) await store.requestReview();
    } catch (_) {
      // No custom prompt, store redirect, or retry loop on failure.
    } finally {
      _checking = false;
    }
  }
}
