import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../api/enfold_api_client.dart';
import 'auth_repository.dart';
import 'auth_session.dart';
import '../../features/settings/providers/locale_providers.dart';
import '../../l10n/generated/app_localizations.dart';

final apiClientProvider = Provider<EnfoldApiClient>((ref) {
  final override = ref.watch(localeOverrideProvider).valueOrNull;
  return EnfoldApiClient(
    l10n: lookupAppL10n(override ?? resolvedDeviceLocale()),
  );
});

final secureStorageProvider = Provider<FlutterSecureStorage>((ref) {
  return const FlutterSecureStorage();
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(
    api: ref.watch(apiClientProvider),
    storage: ref.watch(secureStorageProvider),
  );
});

final authSessionProvider =
    AsyncNotifierProvider<AuthSessionNotifier, AuthSession?>(
      AuthSessionNotifier.new,
    );

class AuthSessionNotifier extends AsyncNotifier<AuthSession?> {
  Future<void> _pending = Future.value();

  @override
  Future<AuthSession?> build() {
    return _serialize(() => ref.read(authRepositoryProvider).loadSession());
  }

  Future<void> checkSession() => _serialize(() async {
    final session = await ref.read(authRepositoryProvider).loadSession();
    final current = state.valueOrNull;
    if (state.hasError ||
        current?.token != session?.token ||
        current?.user.email != session?.user.email ||
        current?.user.displayName != session?.user.displayName) {
      state = AsyncData(session);
    }
  });

  // A foreground restore must finish before a sign-out or account switch
  // changes the stored credentials.
  Future<T> _serialize<T>(Future<T> Function() operation) {
    final result = _pending.then((_) => operation());
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<String?> requestMagicCode(String email) {
    return ref.read(authRepositoryProvider).requestMagicCode(email);
  }

  Future<void> verifyMagicCode({required String email, required String code}) =>
      _serialize(() async {
        final session = await ref
            .read(authRepositoryProvider)
            .verifyMagicCode(email: email, code: code);
        state = AsyncData(session);
      });

  Future<void> signOut() => _serialize(() async {
    await ref.read(authRepositoryProvider).signOut(state.valueOrNull?.token);
    state = const AsyncData(null);
  });

  Future<void> deleteAccount() => _serialize(() async {
    final current = state.valueOrNull;
    if (current == null) return;
    await ref.read(authRepositoryProvider).deleteAccount(current.token);
    state = const AsyncData(null);
  });

  Future<void> updateDisplayName(String displayName) => _serialize(() async {
    final current = state.valueOrNull;
    if (current == null) return;
    final session = await ref
        .read(authRepositoryProvider)
        .updateDisplayName(token: current.token, displayName: displayName);
    state = AsyncData(session);
  });
}
