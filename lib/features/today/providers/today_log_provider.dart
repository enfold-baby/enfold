import 'dart:async';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../baby/providers/active_baby_provider.dart';
import '../../../core/auth/display_name.dart';
import '../../../services/auth/auth_providers.dart';
import '../../../services/database/database_provider.dart';
import '../../../services/sync/sync_providers.dart';
import '../../logs/providers/logs_providers.dart' show mapCareEvents;
import '../models/bottle.dart';
import '../models/care_log_details.dart';
import '../models/care_log_entry.dart';
import '../models/log_type.dart';
import '../models/nursing_session.dart';
import '../models/today_summary.dart';
import '../../../core/datetime/calendar_day.dart';

final openNursingProvider = StreamProvider<CareLogEntry?>((ref) {
  final dao = ref.watch(databaseProvider).careLogDao;
  return Stream.fromFuture(ref.watch(activeBabyIdProvider.future)).asyncExpand(
    (babyId) => dao
        .watchOpenNursing(babyId)
        .map(
          (rows) => mapCareEvents(rows)
              .where((entry) => entry.details.nursing?.inProgress == true)
              .firstOrNull,
        ),
  );
});

final bottleHistoryProvider = FutureProvider.autoDispose<BottleHistory>((
  ref,
) async {
  final dao = ref.watch(databaseProvider).careLogDao;
  final rows = await dao.recentBottles(await ref.watch(activeBabyIdProvider.future));
  return BottleHistory([
    for (final row in rows) CareLogDetails.fromJsonString(row.detailsJson),
  ]);
});

final lastNursingSideProvider = StreamProvider.autoDispose<NursingSide?>((ref) {
  final dao = ref.watch(databaseProvider).careLogDao;
  return Stream.fromFuture(ref.watch(activeBabyIdProvider.future)).asyncExpand(
    (babyId) => dao.watchLastBreastfeed(babyId).map((row) {
      if (row == null) return null;
      final details = CareLogDetails.fromJsonString(row.detailsJson);
      return details.nursing?.side ??
          switch (details.breastSide) {
            'left' => NursingSide.left,
            'right' => NursingSide.right,
            _ => null,
          };
    }),
  );
});

final lastCompletedLogProvider = StreamProvider.autoDispose
    .family<CareLogEntry?, LogType>((ref, type) {
      final dao = ref.read(databaseProvider).careLogDao;
      return Stream.fromFuture(ref.watch(activeBabyIdProvider.future)).asyncExpand(
        (babyId) => dao
            .watchLastCompletedLog(babyId, type.apiType)
            .map((rows) => mapCareEvents(rows).firstOrNull),
      );
    });

final todayLogProvider = StreamProvider<List<CareLogEntry>>((ref) {
  final db = ref.read(databaseProvider);
  // Re-subscribe after midnight so "today" moves with the calendar.
  final dayStart = ref.watch(currentCalendarDayProvider);
  return Stream.fromFuture(ref.watch(activeBabyIdProvider.future)).asyncExpand(
    (babyId) => db.careLogDao
        .watchTodayLogs(babyId)
        .map(mapCareEvents)
        .map((entries) => entriesForToday(entries, dayStart: dayStart)),
  );
});

/// Keeps the entries that belong on the Today screen: anything logged today,
/// plus a sleep that began yesterday and is still running (its row is stamped
/// with its start, so the plain date filter would drop it and Today would
/// show 0 sleep at 6am after a night that started at 22:00).
List<CareLogEntry> entriesForToday(
  List<CareLogEntry> entries, {
  required DateTime dayStart,
  DateTime? now,
}) {
  final clock = now ?? DateTime.now();
  return [
    for (final entry in entries)
      if (!entry.loggedAt.isBefore(dayStart) ||
          (entry.type == LogType.sleep &&
              entry.details.sleepInProgress == true &&
              (TodaySummary.sleepInterval(entry, clock)?.end ?? clock)
                  .isAfter(dayStart)))
        entry,
  ];
}

// Includes the quick log Undo window and overlapping saves.
final careWritesProvider = StateProvider<int>((ref) => 0);

final careLogActionsProvider = Provider<CareLogActions>((ref) {
  return CareLogActions(ref);
});

class CareLogActions {
  CareLogActions(this._ref);

  final Ref _ref;

  Future<T> _saving<T>(Future<T> Function() save) async {
    final writes = _ref.read(careWritesProvider.notifier);
    writes.state++;
    try {
      return await save();
    } finally {
      if (writes.mounted) writes.state--;
    }
  }

  Future<void> quickLog(LogType type) async {
    await saveLog(
      type: type,
      occurredAt: DateTime.now(),
      details: CareLogDetails.empty,
    );
  }

  Future<void> detailedLog(
    LogType type, {
    required CareLogDetails details,
    String note = '',
    DateTime? occurredAt,
  }) async {
    await saveLog(
      type: type,
      occurredAt: occurredAt ?? DateTime.now(),
      details: details,
      note: note,
    );
  }

  ({String? userId, String? displayName}) _authorStamp() {
    final session = _ref.read(authSessionProvider).valueOrNull;
    if (session == null) return (userId: null, displayName: null);
    return (
      userId: session.user.id,
      displayName: authorLabelForUser(session.user),
    );
  }

  Future<void> saveLog({
    required LogType type,
    required DateTime occurredAt,
    required CareLogDetails details,
    String note = '',
    Future<bool> Function()? offerUndo,
    String? forBabyId,
  }) => _saving(() async {
    final db = _ref.read(databaseProvider);
    final babyId = forBabyId ?? await db.careLogDao.ensureDefaultBaby();
    final author = _authorStamp();
    final id = await db.careLogDao.insertLog(
      babyId: babyId,
      type: type.apiType,
      occurredAt: occurredAt,
      detailsJson: details.toJsonString(),
      note: note,
      loggedByUserId: author.userId,
      loggedByDisplayName: author.displayName,
    );
    if (offerUndo != null) {
      await db.careLogDao.resolveUndo(id, offerUndo());
    }
    await _ref.read(syncActionsProvider).syncIfSignedIn();
  });

  Future<void> startNursing(NursingSide side, {DateTime? at}) => _saving(() async {
    final now = at ?? DateTime.now();
    final db = _ref.read(databaseProvider);
    final babyId = await db.careLogDao.ensureDefaultBaby();
    final author = _authorStamp();
    final session = NursingSession.start(side, now);
    await db.transaction(() async {
      if (await db.careLogDao.getOpenNursing(babyId) != null) return;
      await db.careLogDao.insertLog(
        babyId: babyId,
        type: LogType.feed.apiType,
        occurredAt: now,
        detailsJson: CareLogDetails.fromNursing(session).toJsonString(),
        loggedByUserId: author.userId,
        loggedByDisplayName: author.displayName,
      );
    });
    unawaited(_ref.read(syncActionsProvider).syncIfSignedIn());
  });

  Future<bool> changeNursing(
    String id,
    NursingAction action, {
    DateTime? at,
    NursingSession? expected,
  }) => _saving(() async {
    final now = at ?? DateTime.now();
    final db = _ref.read(databaseProvider);
    final userId = _authorStamp().userId;
    final changed = await db.transaction(() async {
      final row = await db.careLogDao.getActiveLog(id);
      if (row == null || row.babyId != await db.careLogDao.selectedBabyId() || row.type != LogType.feed.apiType) return false;
      if (row.loggedByUserId != null && row.loggedByUserId != userId) {
        return false;
      }
      final session = CareLogDetails.fromJsonString(row.detailsJson).nursing;
      if (session == null || !session.inProgress) return false;
      if (expected != null && !mapEquals(expected.toJson(), session.toJson())) {
        return false;
      }
      final updated = session.apply(action, now);
      await db.careLogDao.updateLog(
        logId: id,
        detailsJson: CareLogDetails.fromNursing(updated).toJsonString(),
      );
      // Restoring a discarded timer should restore the captured duration,
      // never restart the clock with days of unwanted elapsed time.
      if (action == NursingAction.discard) {
        await db.careLogDao.softDeleteLog(id);
      }
      return true;
    });
    if (changed) unawaited(_ref.read(syncActionsProvider).syncIfSignedIn());
    return changed;
  });

  Future<String> startSleepNow() => startSleepAt(DateTime.now());

  /// Open a sleep that started in the past (or just now) and is still going.
  Future<String> startSleepAt(DateTime start, {String note = ''}) => _saving(() async {
    final db = _ref.read(databaseProvider);
    final babyId = await db.careLogDao.ensureDefaultBaby();
    final began = start.isAfter(DateTime.now()) ? DateTime.now() : start;
    final details = CareLogDetails(
      sleepStart: began,
      sleepInProgress: true,
    );
    final author = _authorStamp();
    final id = await db.careLogDao.insertLog(
      babyId: babyId,
      type: LogType.sleep.apiType,
      occurredAt: began,
      detailsJson: details.toJsonString(),
      note: note,
      loggedByUserId: author.userId,
      loggedByDisplayName: author.displayName,
    );
    await _ref.read(syncActionsProvider).syncIfSignedIn();
    return id;
  });

  Future<bool> wakeFromSleep(String logId, {DateTime? expectedStart}) => _saving(() async {
    final db = _ref.read(databaseProvider);
    final author = _authorStamp();
    final end = DateTime.now();
    final changed = await db.transaction(() async {
      final row = await db.careLogDao.getActiveLog(logId);
      if (row == null || row.babyId != await db.careLogDao.selectedBabyId() || row.type != LogType.sleep.apiType) return false;
      final details = CareLogDetails.fromJsonString(row.detailsJson);
      final start = details.sleepStart ?? row.occurredAt;
      if (details.sleepInProgress != true || start.isAfter(end) ||
          (expectedStart != null && !start.isAtSameMomentAs(expectedStart))) {
        return false;
      }
      final updated = CareLogDetails(
        sleepStart: start,
        sleepEnd: end,
        sleepInProgress: false,
        durationMinutes: end.difference(start).inMinutes,
      );
      await db.careLogDao.updateLog(
        logId: logId,
        occurredAt: end,
        detailsJson: updated.toJsonString(),
        loggedByUserId: author.userId,
        loggedByDisplayName: author.displayName,
      );
      return true;
    });
    if (changed) unawaited(_ref.read(syncActionsProvider).syncIfSignedIn());
    return changed;
  });

  Future<void> updateLogEntry({
    required String logId,
    required LogType type,
    required DateTime occurredAt,
    required CareLogDetails details,
    String note = '',
  }) => _saving(() async {
    final db = _ref.read(databaseProvider);
    final author = _authorStamp();
    await db.careLogDao.updateLog(
      logId: logId,
      type: type.apiType,
      occurredAt: occurredAt,
      detailsJson: details.toJsonString(),
      note: note,
      loggedByUserId: author.userId,
      loggedByDisplayName: author.displayName,
    );
    await _ref.read(syncActionsProvider).syncIfSignedIn();
  });

  Future<void> softDeleteLog(String logId) async {
    final db = _ref.read(databaseProvider);
    await db.careLogDao.softDeleteLog(logId);
    await _ref.read(syncActionsProvider).syncIfSignedIn();
  }

  Future<void> restoreLog(String logId) async {
    final db = _ref.read(databaseProvider);
    await db.careLogDao.restoreLog(logId);
    await _ref.read(syncActionsProvider).syncIfSignedIn();
  }

  Future<bool> permanentDeleteLog(String logId) async {
    final db = _ref.read(databaseProvider);
    final row = await db.careLogDao.getLog(logId);
    if (row == null || row.deletedAt == null) return false;

    if (row.pendingSync) {
      await _ref.read(syncActionsProvider).syncIfSignedIn();
    }

    return db.careLogDao.hardDeleteLog(logId);
  }

  Future<int> purgeExpiredSoftDeletes() async {
    final db = _ref.read(databaseProvider);
    return db.careLogDao.purgeExpiredSoftDeletes();
  }
}
