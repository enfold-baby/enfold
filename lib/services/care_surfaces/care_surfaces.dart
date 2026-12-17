import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_providers.dart';
import '../reminders/local_notifications.dart';

const careChannel = MethodChannel('baby.enfold.app/care');

/// A widget or notification tap takes priority for this foreground session.
final careLaunchProvider = StateProvider<bool>((ref) => false);

enum TimerAccess { allowed, blocked, unsupported }

final timerAccessProvider = FutureProvider<TimerAccess>((ref) async {
  try {
    final status = await careChannel.invokeMethod<String>('availability');
    return TimerAccess.values.byName(status ?? 'unsupported');
  } on MissingPluginException {
    return TimerAccess.unsupported;
  }
});

final externalTimersProvider = AsyncNotifierProvider<ExternalTimers, bool>(
  ExternalTimers.new,
);

/// Device preference. Nothing about a baby's care leaves the app by default.
class ExternalTimers extends AsyncNotifier<bool> {
  static const _key = 'enfold.externalTimers';

  @override
  Future<bool> build() async {
    try {
      return await ref.read(secureStorageProvider).read(key: _key) == 'on';
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> setEnabled(bool value) async {
    if (value && Platform.isAndroid) {
      final plugin = await ensureLocalNotifications();
      if (plugin != null) await requestLocalNotificationPermission(plugin);
    }
    await ref
        .read(secureStorageProvider)
        .write(key: _key, value: value ? 'on' : 'off');
    ref.invalidate(timerAccessProvider);
    state = AsyncData(value);
  }
}
