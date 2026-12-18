import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_providers.dart';
import '../push/push_providers.dart';
import 'family_providers.dart';
import 'sync_providers.dart';

/// AppShell owns these timers. Only verified partners need the extra reads.
/// The slower pass still covers growth, pending uploads and membership changes.
class PeriodicSyncController with WidgetsBindingObserver {
  PeriodicSyncController(this._ref);

  static const interval = Duration(seconds: 45);
  static const partnerInterval = Duration(seconds: 10);
  static const _retrySeconds = [5, 10, 20, 45];

  final WidgetRef _ref;
  final _listeners = <ProviderSubscription<dynamic>>[];
  StreamSubscription<void>? _messages;
  Timer? _regular;
  Timer? _partner;
  Timer? _hint;
  Timer? _retry;
  int _failures = 0;
  bool _started = false;
  bool _foreground = false;
  bool get _active => _started && _foreground;

  void start() {
    if (_started) return;
    _started = true;
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    _foreground =
        binding.lifecycleState == null ||
        binding.lifecycleState == AppLifecycleState.resumed;
    _listeners.add(
      _ref.listenManual(
        authSessionProvider.select((s) => (s.valueOrNull?.user.id, s.hasError)),
        (_, _) => _reset(),
      ),
    );
    _listeners.add(
      _ref.listenManual(linkedFamilyIdProvider, (_, family) {
        _hint?.cancel();
        _schedulePartner(family);
      }),
    );
    _listeners.add(
      _ref.listenManual(lastSyncResultProvider, (_, result) {
        if (!_active || result == null) return;
        if (result.ok) {
          if (_failures > 0) _reset();
        } else {
          _backOff();
        }
      }),
    );
    _messages = _ref
        .read(fcmTokenSourceProvider)
        .partnerActivity()
        .listen(
          (_) => _onPartnerActivity(),
          onError: (_) {}, // Foreground polling also works without Firebase.
        );
    _reset();
  }

  void dispose() {
    if (!_started) return;
    _started = false;
    WidgetsBinding.instance.removeObserver(this);
    _stopTimers();
    _messages?.cancel();
    for (final listener in _listeners) {
      listener.close();
    }
    _listeners.clear();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_foreground == resumed) return;
    _foreground = resumed;
    _reset();
    if (resumed) unawaited(_sync(resumed: true));
  }

  void _stopTimers() {
    _regular?.cancel();
    _partner?.cancel();
    _hint?.cancel();
    _retry?.cancel();
  }

  void _reset() {
    _stopTimers();
    _failures = 0;
    if (!_active) return;
    final auth = _ref.read(authSessionProvider);
    if (auth.valueOrNull == null && !auth.hasError) return;
    _regular = Timer.periodic(interval, (_) => unawaited(_sync()));
    _schedulePartner(_ref.read(linkedFamilyIdProvider));
  }

  void _schedulePartner(String? family) {
    _partner?.cancel();
    if (!_active || _failures > 0 || family == null) return;
    _partner = Timer.periodic(partnerInterval, (_) {
      if (!_ref.read(syncActionsProvider).busy && _hint?.isActive != true) {
        unawaited(_sync(careOnly: true));
      }
    });
  }

  void _onPartnerActivity() {
    if (!_active || _ref.read(linkedFamilyIdProvider) == null) return;
    // A burst of notifications needs one fresh pull after the last write.
    _hint?.cancel();
    _hint = Timer(const Duration(milliseconds: 350), () {
      unawaited(_sync(careOnly: true));
    });
  }

  void _backOff() {
    _stopTimers();
    final delay = _retrySeconds[_failures.clamp(0, _retrySeconds.length - 1)];
    _failures++;
    _retry = Timer(Duration(seconds: delay), () => unawaited(_sync()));
  }

  Future<void> _sync({bool resumed = false, bool careOnly = false}) async {
    if (!_active) return;
    try {
      final auth = _ref.read(authSessionProvider.notifier);
      if (resumed || _ref.read(authSessionProvider).hasError) {
        await auth.checkSession();
      }
      if (!_active || _ref.read(authSessionProvider).valueOrNull == null) {
        return;
      }
      final actions = _ref.read(syncActionsProvider);
      if (careOnly) {
        final family = _ref.read(linkedFamilyIdProvider);
        if (family != null) await actions.refreshPartnerCare(family);
        return;
      }
      if (!_ref.read(familyInfoProvider).isLoading) {
        _ref.invalidate(familyInfoProvider);
      }
      final result = await actions.syncIfSignedIn();
      if (_active && !resumed && !result.ok) await auth.checkSession();
    } catch (_) {
      // Unexpected errors must not leave the app without a retry timer.
      if (_active && _retry?.isActive != true) _backOff();
    }
  }
}
