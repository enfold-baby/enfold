import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_providers.dart';
import '../auth/auth_session.dart';
import '../care_surfaces/care_surfaces.dart';
import '../database/database_provider.dart';
import 'fcm_token_source.dart';
import 'firebase_fcm_token_source.dart';
import 'push_service.dart';

final fcmTokenSourceProvider = Provider<FcmTokenSource>((ref) {
  return const FirebaseFcmTokenSource();
});

final pushServiceProvider = Provider<PushService>((ref) {
  return PushService(api: ref.watch(apiClientProvider));
});

final pushActionsProvider = Provider<PushActions>((ref) => PushActions(ref));

/// Activates partner-push registration when a session appears.
/// No-op until [fcmTokenSourceProvider] returns a real token.
final pushBootstrapProvider = Provider<void>((ref) {
  ref.listen(authSessionProvider, (previous, next) {
    final session = next.valueOrNull;
    if (session == null) return;
    if (previous?.valueOrNull?.token == session.token) return;
    ref.read(pushActionsProvider).syncPartnerPushIfEnabled(session: session);
  });

  final source = ref.read(fcmTokenSourceProvider);
  if (source is FirebaseFcmTokenSource) {
    final opens = source.notificationOpens().listen((_) {
      ref.read(careLaunchProvider.notifier).state = true;
    }, onError: (_) {});
    ref.onDispose(opens.cancel);
    final sub = source.tokenRefreshes().listen((_) {
      final session = ref.read(authSessionProvider).valueOrNull;
      if (session == null) return;
      unawaited(
        ref.read(pushActionsProvider).syncPartnerPushIfEnabled(session: session),
      );
    });
    ref.onDispose(sub.cancel);
  }
});

class PushActions {
  PushActions(this._ref);

  final Ref _ref;

  Future<void> syncPartnerPushIfEnabled({required AuthSession session}) async {
    final enabled = await _ref
        .read(databaseProvider)
        .settingsDao
        .partnerActivityPushEnabled();
    if (!enabled) return;

    final token = await _ref.read(fcmTokenSourceProvider).getToken();
    await _ref.read(pushServiceProvider).registerIfPossible(
          session: session,
          fcmToken: token,
          platform: _platformLabel(),
        );
  }

  Future<void> unregisterPartnerPush({required AuthSession session}) async {
    final token = await _ref.read(fcmTokenSourceProvider).getToken();
    await _ref.read(pushServiceProvider).unregisterIfPossible(
          session: session,
          fcmToken: token,
        );
  }
}

String _platformLabel() {
  if (kIsWeb) return 'web';
  if (Platform.isIOS) return 'ios';
  if (Platform.isAndroid) return 'android';
  return 'unknown';
}