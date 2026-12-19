import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/settings/providers/locale_providers.dart';
import '../../l10n/generated/app_localizations.dart';
import '../auth/auth_providers.dart';
import '../database/database_provider.dart';
import 'family_providers.dart';
import 'sync_service.dart';

final syncServiceProvider = Provider<SyncService>((ref) {
  // Rebuilds when the language override loads or changes, so sync errors
  // speak the same language as the rest of the app.
  final override = ref.watch(localeOverrideProvider).valueOrNull;
  return SyncService(
    api: ref.watch(apiClientProvider),
    db: ref.watch(databaseProvider),
    l10n: lookupAppL10n(override ?? resolvedDeviceLocale()),
  );
});

final lastSyncResultProvider = StateProvider<SyncResult?>((ref) {
  ref.watch(authSessionProvider.select((state) => state.valueOrNull?.user.id));
  return null;
});

final lastSuccessfulSyncProvider = StateProvider<DateTime?>((ref) {
  ref.watch(authSessionProvider.select((state) => state.valueOrNull?.user.id));
  return null;
});

final syncActionsProvider = Provider<SyncActions>((ref) => SyncActions(ref));

/// Requests arriving during an upload share one follow-up. Always take a fresh
/// snapshot on that pass and preserve the widest history anyone requested.
class _SyncRequest {
  _SyncRequest(this.user, this.family, this.fullHistory, this.historyStart);

  final String user;
  // A non-null family means a read-only partner refresh. A normal sync also
  // uploads pending writes, so it supersedes any queued read-only refresh.
  String? family;
  bool fullHistory;
  DateTime? historyStart;
  final result = Completer<SyncResult>();

  void include(_SyncRequest next) {
    if (next.family == null) family = null;
    fullHistory |= next.fullHistory;
    final start = next.historyStart;
    if (start != null &&
        (historyStart == null || start.isBefore(historyStart!))) {
      historyStart = start;
    }
  }
}

class SyncActions {
  SyncActions(this._ref) {
    _ref.onDispose(() => _disposed = true);
  }

  final Ref _ref;
  bool _disposed = false;
  bool _busy = false;
  Completer<void>? _idle;
  _SyncRequest? _queued;
  bool get busy => _busy;
  static const _skipped = SyncResult(pushed: 0);

  // Authentication becomes visible to Today before the user has decided
  // whether to upload or clear a different account's local entries.
  bool _choosingAccount = false;
  String? _historyUser;
  Future<SyncResult>? _historyLoad;

  /// Load older entries once per session for all-time views. Family sync covers
  /// all siblings. Pull-to-refresh can always request a fresh full snapshot.
  Future<SyncResult> ensureFullHistory() {
    final user = _ref.read(authSessionProvider).valueOrNull?.user.id;
    if (_choosingAccount || user == null || user == _historyUser) {
      return Future.value(_skipped);
    }
    return _historyLoad ??= syncIfSignedIn(
      fullHistory: true,
    ).whenComplete(() => _historyLoad = null);
  }

  Future<T> duringSignIn<T>(Future<T> Function() prepare) async {
    _choosingAccount = true;
    _historyUser = null;
    try {
      // Finish any old-family uploads before changing account or membership.
      await _idle?.future;
      return await prepare();
    } finally {
      _choosingAccount = false;
    }
  }

  Future<SyncResult> syncIfSignedIn({
    bool fullHistory = false,
    DateTime? historyStart,
  }) => _schedule(fullHistory: fullHistory, historyStart: historyStart);

  Future<SyncResult> refreshPartnerCare(String family) =>
      _schedule(family: family);

  Future<SyncResult> _schedule({
    String? family,
    bool fullHistory = false,
    DateTime? historyStart,
  }) {
    final user = _ref.read(authSessionProvider).valueOrNull?.user.id;
    if (_choosingAccount || user == null) return Future.value(_skipped);
    final request = _SyncRequest(user, family, fullHistory, historyStart);
    final queued = _queued;
    if (queued != null) {
      if (queued.user == user) {
        queued.include(request);
        return queued.result.future;
      }
      queued.result.complete(_skipped);
    }
    _queued = request;
    if (!_busy) unawaited(_drain());
    return request.result.future;
  }

  Future<void> _drain() async {
    _busy = true;
    _idle = Completer<void>();
    while (_queued != null) {
      final request = _queued!;
      _queued = null;
      try {
        request.result.complete(await _run(request));
      } catch (error, stack) {
        request.result.completeError(error, stack);
      }
    }
    _busy = false;
    _idle?.complete();
    _idle = null;
  }

  Future<SyncResult> _run(_SyncRequest request) async {
    if (_disposed) return _skipped;
    final session = _ref.read(authSessionProvider).valueOrNull;
    if (session == null || session.user.id != request.user) return _skipped;
    final family = request.family;
    bool current() =>
        !_disposed &&
        !_choosingAccount &&
        _ref.read(authSessionProvider).valueOrNull?.user.id == request.user &&
        (family == null || _ref.read(linkedFamilyIdProvider) == family);

    if (!current()) return _skipped;
    final service = _ref.read(syncServiceProvider);
    // A previous failure may have left unpushed changes on this phone.
    // A successful download alone must not clear that error.
    final retry = _ref.read(lastSyncResultProvider)?.ok == false;
    final result = family != null && !retry
        ? await service.pullRemote(
            session: session,
            expectedFamily: family,
            canApply: current,
          )
        : await service.syncAll(
            session: session,
            fullHistory: request.fullHistory,
            historyStart: request.historyStart,
          );
    if (current()) {
      if (result.ok) {
        if (request.fullHistory) _historyUser = request.user;
        _ref.read(lastSuccessfulSyncProvider.notifier).state = DateTime.now();
      }
      _ref.read(lastSyncResultProvider.notifier).state = result;
    }
    return result;
  }

  /// After joining a partner family: rebind to their baby, then full pull.
  Future<({SyncResult result, String? babyName})> syncAfterFamilyJoin() async {
    final session = _ref.read(authSessionProvider).valueOrNull;
    if (session == null) {
      return (result: const SyncResult(pushed: 0), babyName: null);
    }

    final babyName = await _ref
        .read(syncServiceProvider)
        .rebindToFamilyPrimaryChild(session: session);
    final result = await syncIfSignedIn(fullHistory: true);
    return (result: result, babyName: babyName);
  }
}
