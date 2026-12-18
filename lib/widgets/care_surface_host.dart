import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/router/app_router.dart';
import '../features/baby/widgets/baby_switcher.dart';
import '../features/logs/providers/logs_providers.dart';
import '../features/logs/widgets/nursing_timer_button.dart';
import '../features/onboarding/providers/onboarding_providers.dart';
import '../features/settings/providers/locale_providers.dart';
import '../features/today/models/nursing_session.dart';
import '../features/today/providers/today_log_provider.dart';
import '../features/today/widgets/quick_diaper_button.dart';
import '../l10n/generated/app_localizations.dart';
import '../services/auth/auth_providers.dart';
import '../services/care_surfaces/care_snapshot.dart';
import '../services/care_surfaces/care_surfaces.dart';
import '../services/database/database_provider.dart';

/// Lets descendants inside a nested tab navigator see root sheets and startup.
class CareSurfaceStatus extends InheritedWidget {
  const CareSurfaceStatus({
    super.key,
    required this.idle,
    required super.child,
  });
  final bool idle;

  static bool idleOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CareSurfaceStatus>()?.idle ==
      true;

  @override
  bool updateShouldNotify(CareSurfaceStatus oldWidget) =>
      oldWidget.idle != idle;
}

/// Lives above all four tabs. Native clocks tick independently while Flutter
/// sleeps. Only a change to the displayed state requires a new snapshot.
class CareSurfaceHost extends ConsumerStatefulWidget {
  const CareSurfaceHost({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<CareSurfaceHost> createState() => _CareSurfaceHostState();
}

class _CareSurfaceHostState extends ConsumerState<CareSurfaceHost> {
  late final AppLifecycleListener _lifecycle;
  String? _published;
  bool _ready = false;
  bool _needsAction = true;
  bool _takingAction = false;
  bool _foreground =
      WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused;

  @override
  void initState() {
    super.initState();
    careChannel.setMethodCallHandler((call) async {
      if (call.method == 'actionReady') {
        ref.read(careLaunchProvider.notifier).state = true;
        _requestAction();
      }
    });
    _lifecycle = AppLifecycleListener(
      onHide: () {
        setState(() => _foreground = false);
        ref.read(careLaunchProvider.notifier).state = false;
      },
      onResume: () {
        _foreground = true;
        ref.invalidate(timerAccessProvider);
        setState(() => _published = null);
        _requestAction();
      },
    );
  }

  @override
  void dispose() {
    careChannel.setMethodCallHandler(null);
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final preference = ref.watch(externalTimersProvider);
    final onboarding = ref.watch(onboardingCompletedProvider);
    final language = ref.watch(localeOverrideProvider);
    final sleep = ref.watch(openSleepProvider);
    final nursing = ref.watch(openNursingProvider);
    final auth = ref.watch(authSessionProvider);
    final l10n = AppL10n.of(context);
    _ready =
        onboarding.valueOrNull == true &&
        !preference.isLoading &&
        !language.isLoading &&
        !auth.isLoading &&
        !sleep.isLoading &&
        !nursing.isLoading;

    if (_ready || onboarding.asData?.value == false) {
      final enabled = _ready && preference.valueOrNull == true;
      final data = CareSnapshot(
        l10n,
        sleep: enabled ? sleep.valueOrNull : null,
        nursing: enabled ? nursing.valueOrNull : null,
        userId: auth.valueOrNull?.user.id,
      ).encode();
      if (data != _published) {
        _published = data;
        unawaited(_publish(data));
      }
      if (_needsAction && _ready) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _takeAction());
      }
    }
    return CareSurfaceStatus(
      idle:
          _foreground &&
          _ready &&
          !_needsAction &&
          !_takingAction &&
          !ref.watch(careLaunchProvider) &&
          ModalRoute.isCurrentOf(context) == true,
      child: widget.child,
    );
  }

  Future<void> _publish(String data) async {
    try {
      await careChannel.invokeMethod<void>('publish', data);
    } on MissingPluginException {
      // Flutter tests and desktop builds have no native surfaces.
    } on PlatformException {
      if (_published == data) _published = null;
    }
  }

  void _requestAction() {
    _needsAction = true;
    if (_ready) unawaited(_takeAction());
  }

  Future<void> _takeAction() async {
    if (!mounted || !_ready || _takingAction || !_needsAction) return;
    _takingAction = true;
    _needsAction = false;
    try {
      final command = await careChannel.invokeMethod<String>('takeAction');
      if (!mounted || command == null || !_ready) return;
      ref.read(careLaunchProvider.notifier).state = true;
      await _handle(command);
    } on MissingPluginException {
      // No native action source.
    } catch (_) {
      if (mounted) _show(AppL10n.of(context).nursingError);
    } finally {
      _takingAction = false;
      if (_needsAction) {
        unawaited(_takeAction());
      } else if (mounted) {
        setState(() {});
      }
    }
  }

  void _show(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _handle(String command) async {
    final router = GoRouter.of(context);
    final l10n = AppL10n.of(context);
    // The launcher has no baby name. Confirm the recipient before opening
    // a logging flow, and read timers for that selection even if the UI
    // streams are still switching. Revision-bound controls stay separate.
    if (const {'feed', 'diaper', 'nurse', 'sleep'}.contains(command)) {
      final dao = ref.read(databaseProvider).careLogDao;
      final multiple = (await dao.profiles()).length > 1;
      if (!mounted) return;
      if (multiple) {
        router.go(AppRoutes.today);
        if (await showBabyPicker(context) != true || !mounted) return;
        if (command == 'sleep' || command == 'nurse') {
          final id = await dao.selectedBabyId();
          final timers = await dao.runningTimers();
          final type = command == 'sleep' ? 'sleep' : 'feeding';
          if (!mounted || timers.any((e) => e.babyId == id && e.type == type)) {
            return;
          }
          if (command == 'nurse') return NursingTimerButton.pick(context, ref);
          router.push(AppRoutes.logSleepAdd);
          return;
        }
      }
    }
    final sleep = ref.read(openSleepProvider).valueOrNull;
    final nursing = ref.read(openNursingProvider).valueOrNull;
    switch (command) {
      case 'feed':
        router.push(AppRoutes.logFeedAdd);
        return;
      case 'diaper':
        router.go(AppRoutes.today);
        return QuickDiaperButton.pick(context, ref);
      case 'nurse' when nursing == null:
        router.go(AppRoutes.today);
        return NursingTimerButton.pick(context, ref);
      case 'sleep' when sleep == null:
        router.push(AppRoutes.logSleepAdd);
        return;
      case 'open' || 'sleep' || 'nurse':
        router.go(AppRoutes.today);
        return;
    }

    final parts = command.split('/');
    if (parts.length != 2 ||
        ref.read(externalTimersProvider).valueOrNull != true) {
      return;
    }
    final target = parts.first == 'wake' ? sleep : nursing;
    final action = switch (parts.first) {
      'pause' => NursingAction.pause,
      'resume' => NursingAction.resume,
      'switch' => NursingAction.switchSide,
      'finish' => NursingAction.finish,
      _ => null,
    };
    if (action == null && parts.first != 'wake') return;
    if (target == null || CareSnapshot.revision(target) != parts.last) {
      _show(l10n.careTimerChanged);
      return;
    }
    final actions = ref.read(careLogActionsProvider);
    router.go(AppRoutes.today);
    final changed = action == null
        ? await actions.wakeFromSleep(
            target.id,
            expectedStart: target.details.sleepStart ?? target.loggedAt,
          )
        : await actions.changeNursing(
            target.id,
            action,
            expected: target.details.nursing,
          );
    if (!mounted) return;
    if (!changed) {
      _show(l10n.careTimerChanged);
    } else if (action == null) {
      _show(l10n.commonWakeUpLogged);
    } else if (action == NursingAction.finish) {
      _show(l10n.logTypeFeedLogged);
    }
  }
}
