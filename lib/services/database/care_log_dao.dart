import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../features/logs/log_retention.dart';
import '../api/family_models.dart';
import 'app_database.dart';
import 'tables.dart';

part 'care_log_dao.g.dart';

@DriftAccessor(tables: [Babies, CareEvents])
class CareLogDao extends DatabaseAccessor<AppDatabase> with _$CareLogDaoMixin {
  CareLogDao(super.db);

  static const _uuid = Uuid();

  Expression<bool> _isActive($CareEventsTable e) => e.deletedAt.isNull();

  Expression<T> _detail<T extends Object>($CareEventsTable e, String path) =>
      FunctionCallExpression<T>('json_extract', [
        e.detailsJson,
        Constant(path),
      ]);

  // A paused or running feed is durable and syncable, but it doesn't belong
  // in completed history, daily counts or the visit PDF yet.
  Expression<bool> _isLogged($CareEventsTable e) =>
      _isActive(e) & _detail<bool>(e, r'$.nursing.in_progress').isNotValue(true);

  SimpleSelectStatement<$CareEventsTable, CareEvent> _openNursing(
    String babyId,
  ) => select(careEvents)
    ..where(
      (e) =>
          _isActive(e) &
          e.babyId.equals(babyId) &
          e.type.equals('feeding') &
          _detail<bool>(e, r'$.nursing.in_progress').equals(true),
    )
    ..orderBy([(e) => OrderingTerm.desc(e.occurredAt)])
    ..limit(1);

  Stream<List<CareEvent>> watchOpenNursing(String babyId) =>
      _openNursing(babyId).watch();

  Future<CareEvent?> getOpenNursing(String babyId) =>
      _openNursing(babyId).getSingleOrNull();

  /// Use a snapshot so partner edits cannot move an amount under a
  /// caregiver's finger while the quick bottle sheet is open.
  Future<List<CareEvent>> recentBottles(String babyId) {
    return (select(careEvents)
          ..where((e) {
            final mode = _detail<String>(e, r'$.feed_mode');
            final delivery = _detail<String>(e, r'$.breast_delivery');
            return _isLogged(e) &
                e.babyId.equals(babyId) &
                e.type.equals('feeding') &
                e.occurredAt.isSmallerOrEqual(currentDateAndTime) &
                _detail<int>(e, r'$.bottle_ml').isBiggerThanValue(0) &
                (mode.isIn(['formula', 'bottle']) |
                    (mode.equals('breast') & delivery.equals('pumped')));
          })
          ..orderBy([
            (e) => OrderingTerm.desc(e.occurredAt),
            (e) => OrderingTerm.desc(e.clientUpdatedAt),
            (e) => OrderingTerm.desc(e.rowId),
          ])
          ..limit(30))
        .get();
  }

  Stream<CareEvent?> watchLastBreastfeed(String babyId) =>
      (select(careEvents)
            ..where(
              (e) =>
                  _isLogged(e) &
                  e.babyId.equals(babyId) &
                  e.type.equals('feeding') &
                  e.occurredAt.isSmallerOrEqual(currentDateAndTime) &
                  _detail<String>(e, r'$.feed_mode').equals('breast') &
                  _detail<String>(e, r'$.breast_delivery').isNotValue('pumped'),
            )
            ..orderBy([
              (e) => OrderingTerm.desc(e.occurredAt),
              (e) => OrderingTerm.desc(e.rowId),
            ])
            ..limit(1))
          .watchSingleOrNull();

  Future<String>? _ensureDefaultBabyInFlight;

  /// Keep the v16 placeholder and its ID on first launch after upgrading.
  static const defaultBabyName = 'Baby';

  Future<String> ensureDefaultBaby() {
    final inFlight = _ensureDefaultBabyInFlight;
    if (inFlight != null) return inFlight;
    final future = _ensureDefaultBabyOnce().whenComplete(() {
      _ensureDefaultBabyInFlight = null;
    });
    _ensureDefaultBabyInFlight = future;
    return future;
  }

  SimpleSelectStatement<$BabiesTable, Baby> _profiles() =>
      select(babies)..orderBy([
        (b) => OrderingTerm.asc(b.isAdditional),
        (b) => OrderingTerm.asc(b.createdAt),
        (b) => OrderingTerm.asc(b.id),
      ]);

  Future<List<Baby>> profiles() => _profiles().get();
  Stream<List<Baby>> watchProfiles() => _profiles().watch();

  // Read the selection and profiles in one query. A missing or stale setting
  // falls back to the original profile. Changing a preference never relinks it.
  Selectable<Baby> _selected() {
    final settings = attachedDatabase.appSettings;
    final query = select(babies).join([
      leftOuterJoin(settings, settings.id.equals(1), useColumns: false),
    ])..orderBy([
      OrderingTerm.desc(babies.id.equalsExp(settings.activeBabyId)),
      OrderingTerm.asc(babies.isAdditional),
      OrderingTerm.asc(babies.createdAt),
      OrderingTerm.asc(babies.id),
    ])..limit(1);
    return query.map((row) => row.readTable(babies));
  }

  Future<String?> selectedBabyId() async => (await _selected().getSingleOrNull())?.id;

  Stream<Baby> watchSelectedBaby() async* {
    await ensureDefaultBaby();
    yield* _selected().watchSingle().distinct();
  }

  Future<String> _ensureDefaultBabyOnce() async {
    final existing = await _selected().getSingleOrNull();
    if (existing != null) return existing.id;
    final id = _uuid.v4();
    await into(babies).insert(
      BabiesCompanion.insert(id: id, name: defaultBabyName, createdAt: DateTime.now()),
    );
    return id;
  }

  Future<void> selectBaby(String id) async {
    if (await getBaby(id) == null) throw StateError('Unknown baby');
    final settings = attachedDatabase.appSettings;
    await attachedDatabase.settingsDao.ensureSettings();
    await (update(settings)..where((s) => s.id.equals(1))).write(
      AppSettingsCompanion(activeBabyId: Value(id)),
    );
  }

  Future<String> addBaby({
    required String name,
    DateTime? birthDate,
    required bool isPreemie,
  }) async {
    if (name.trim().isEmpty || name.trim().runes.length > 120) {
      throw ArgumentError('Invalid baby name');
    }
    await ensureDefaultBaby();
    return transaction(() async {
      final id = _uuid.v4();
      await into(babies).insert(BabiesCompanion.insert(
        id: id,
        name: name.trim(),
        createdAt: DateTime.now(),
        birthDate: Value(birthDate),
        isPreemie: Value(isPreemie),
        isAdditional: const Value(true),
        profilePending: const Value(true),
      ));
      await selectBaby(id);
      return id;
    });
  }

  /// The latest completed entry, independent of the calendar day and filters
  /// on the history screens. Completed sleeps are stamped at wake-up.
  Stream<List<CareEvent>> watchLastCompletedLog(String babyId, String type) {
    final query = select(careEvents)
      ..where(
        (e) =>
            _isLogged(e) &
            e.babyId.equals(babyId) &
            e.type.equals(type) &
            e.occurredAt.isSmallerOrEqual(currentDateAndTime),
      )
      ..orderBy([
        (e) => OrderingTerm.desc(e.occurredAt),
        (e) => OrderingTerm.desc(e.clientUpdatedAt),
        (e) => OrderingTerm.desc(e.rowId),
      ])
      ..limit(1);
    if (type == 'sleep') {
      // Older completed sleeps don't have a sleep_in_progress field.
      query.where(
        (e) => _detail<bool>(e, r'$.sleep_in_progress').isNotValue(true),
      );
    }
    return query.watch();
  }

  /// Today's rows plus yesterday's, so an overnight sleep that is still in
  /// progress (stamped with its start time) reaches the Today provider, which
  /// trims the list down with `entriesForToday`.
  Stream<List<CareEvent>> watchTodayLogs(String babyId) {
    final range = _todayRange();
    final start = range.start.subtract(const Duration(days: 1));
    return (select(careEvents)
          ..where(
            (e) =>
                _isLogged(e) &
                e.babyId.equals(babyId) &
                e.occurredAt.isBiggerOrEqualValue(start) &
                e.occurredAt.isSmallerThanValue(range.end),
          )
          ..orderBy([(e) => OrderingTerm.desc(e.occurredAt)]))
        .watch();
  }

  Future<List<CareEvent>> getTodayLogs(String babyId) {
    final range = _todayRange();
    return (select(careEvents)
          ..where(
            (e) =>
                _isLogged(e) &
                e.babyId.equals(babyId) &
                e.occurredAt.isBiggerOrEqualValue(range.start) &
                e.occurredAt.isSmallerThanValue(range.end),
          )
          ..orderBy([(e) => OrderingTerm.desc(e.occurredAt)]))
        .get();
  }

  Future<List<CareEvent>> getLogsForLastDays(String babyId, int days) {
    final end = _todayRange().end;
    final start = DateTime(end.year, end.month, end.day - days);
    return (select(careEvents)
          ..where(
            (e) =>
                _isLogged(e) &
                e.babyId.equals(babyId) &
                e.occurredAt.isBiggerOrEqualValue(start) &
                e.occurredAt.isSmallerThanValue(end),
          )
          ..orderBy([(e) => OrderingTerm.desc(e.occurredAt)]))
        .get();
  }

  Stream<List<CareEvent>> watchLogsForLastDays(String babyId, int days) {
    final range = dateRangeForDays(days);
    return watchLogsInRange(
      babyId: babyId,
      start: range.start,
      end: range.end,
    );
  }

  /// Keep live feeds in this view. A finished sleep is stamped at wake-up,
  /// possibly after the selected day. Dart clips spans using local time.
  Stream<List<CareEvent>> watchTimelineLogs(
    String babyId,
    DateTime start,
    DateTime end,
  ) {
    return (select(careEvents)
          ..where((e) {
            final inDay = e.occurredAt.isBiggerOrEqualValue(start) &
                e.occurredAt.isSmallerThanValue(end);
            final sleep = e.type.equals('sleep');
            final open = _detail<bool>(e, r'$.sleep_in_progress').equals(true);
            final tummy = e.type.equals('note') &
                _detail<String>(e, r'$.activity').equals('tummy_time');
            final point = e.type.isIn([
              'feeding', 'diaper', 'pumping', 'medication',
            ]) | tummy;
            // Avoid reading every later night when browsing old dates.
            // ISO starts may be UTC or local. Leave a day of margin and
            // keep duration-only legacy sleeps for exact clipping in Dart.
            final began = _detail<String>(e, r'$.sleep_start');
            final cutoff = DateTime(end.year, end.month, end.day + 1);
            final possibleOverlap = e.occurredAt.isBiggerOrEqualValue(start) &
                (began.isNull() | began.isSmallerThanValue(cutoff.toIso8601String()));
            return _isActive(e) &
                e.babyId.equals(babyId) &
                ((point & inDay) | (sleep & (open | possibleOverlap)));
          }))
        .watch();
  }

  /// Finished sleeps are stamped at wake-up. An open sleep is stamped
  /// at its start and can overlap the left edge of the chart.
  Stream<List<CareEvent>> watchTrendLogs(String babyId, DateTime start) {
    return (select(careEvents)
          ..where((e) {
            final activity = _detail<String>(e, r'$.activity');
            final tracked = e.type.isIn(['feeding', 'diaper', 'sleep', 'pumping', 'solids']) |
                (e.type.equals('note') & activity.equals('tummy_time'));
            final openSleep = e.type.equals('sleep') &
                _detail<bool>(e, r'$.sleep_in_progress').equals(true);
            return _isLogged(e) & e.babyId.equals(babyId) & tracked &
                (e.occurredAt.isBiggerOrEqualValue(start) | openSleep);
          }))
        .watch();
  }

  Stream<List<CareEvent>> watchSolidMeals(String babyId) =>
      (select(careEvents)
            ..where((e) => _isActive(e) & e.babyId.equals(babyId) & e.type.equals('solids'))
            ..orderBy([
              (e) => OrderingTerm.desc(e.occurredAt),
              (e) => OrderingTerm.desc(e.rowId),
            ]))
          .watch();

  Stream<List<CareEvent>> watchLogsInRange({
    required String babyId,
    required DateTime start,
    required DateTime end,
    String? type,
  }) {
    return (select(careEvents)
          ..where(
            (e) => _rangeWhere(e, babyId: babyId, start: start, end: end, type: type),
          )
          ..orderBy([(e) => OrderingTerm.desc(e.occurredAt)]))
        .watch();
  }

  Future<List<CareEvent>> getLogsInRange({
    required String babyId,
    required DateTime start,
    required DateTime end,
    String? type,
  }) {
    return (select(careEvents)
          ..where(
            (e) => _rangeWhere(e, babyId: babyId, start: start, end: end, type: type),
          )
          ..orderBy([(e) => OrderingTerm.desc(e.occurredAt)]))
        .get();
  }

  Expression<bool> _rangeWhere(
    $CareEventsTable e, {
    required String babyId,
    required DateTime start,
    required DateTime end,
    String? type,
  }) {
    var expr = _isLogged(e) &
        e.babyId.equals(babyId) &
        e.occurredAt.isBiggerOrEqualValue(start) &
        e.occurredAt.isSmallerThanValue(end);
    if (type != null) {
      expr = expr & e.type.equals(type);
    }
    return expr;
  }

  ({DateTime start, DateTime end}) dateRangeForDays(int days) {
    final end = _todayRange().end;
    final start = DateTime(end.year, end.month, end.day - days);
    return (start: start, end: end);
  }

  Stream<List<CareEvent>> watchSoftDeletedLogs(String babyId) {
    // A discarded timer pulled from a partner has no final duration to restore.
    return (select(careEvents)
          ..where(
            (e) => e.babyId.equals(babyId) &
                e.deletedAt.isNotNull() &
                _detail<bool>(e, r'$.nursing.in_progress').isNotValue(true),
          )
          ..orderBy([(e) => OrderingTerm.desc(e.deletedAt)]))
        .watch();
  }

  Future<CareEvent?> getLog(String logId) {
    return (select(careEvents)..where((e) => e.id.equals(logId)))
        .getSingleOrNull();
  }

  Future<CareEvent?> getActiveLog(String logId) {
    return (select(careEvents)
          ..where((e) => e.id.equals(logId) & _isActive(e)))
        .getSingleOrNull();
  }

  Future<void> updateLog({
    required String logId,
    String? type,
    String? detailsJson,
    DateTime? occurredAt,
    String? note,
    String? loggedByUserId,
    String? loggedByDisplayName,
  }) async {
    await (update(careEvents)..where((e) => e.id.equals(logId))).write(
      CareEventsCompanion(
        type: type != null ? Value(type) : const Value.absent(),
        detailsJson:
            detailsJson != null ? Value(detailsJson) : const Value.absent(),
        occurredAt:
            occurredAt != null ? Value(occurredAt) : const Value.absent(),
        note: note != null ? Value(note) : const Value.absent(),
        loggedByUserId: loggedByUserId != null
            ? Value(loggedByUserId)
            : const Value.absent(),
        loggedByDisplayName: loggedByDisplayName != null
            ? Value(loggedByDisplayName)
            : const Value.absent(),
        clientUpdatedAt: Value(DateTime.now()),
        pendingSync: const Value(true),
      ),
    );
  }

  // Keep the row durable and pending, even if the app exits during Undo.
  // Only live syncs need to skip this ID while the decision is outstanding.
  final _awaitingUndo = <String>{};

  Future<List<CareEvent>> pendingUpserts(String babyId) async {
    final pending = await (select(careEvents)
          ..where(
            (e) =>
                e.babyId.equals(babyId) &
                e.pendingSync.equals(true) &
                _isActive(e),
          )
          ..orderBy([(e) => OrderingTerm.asc(e.occurredAt)]))
        .get();
    // Filter the whole batch before the first network request. Undo may
    // finish while other entries in this snapshot are being uploaded.
    return pending.where((e) => !_awaitingUndo.contains(e.id)).toList();
  }

  Future<void> resolveUndo(String logId, Future<bool> decision) async {
    _awaitingUndo.add(logId);
    try {
      if (await decision) await softDeleteLog(logId);
    } finally {
      _awaitingUndo.remove(logId);
    }
  }

  Future<void> softDeleteLog(String logId) async {
    final now = DateTime.now();
    await (update(careEvents)..where((e) => e.id.equals(logId))).write(
      CareEventsCompanion(
        deletedAt: Value(now),
        clientUpdatedAt: Value(now),
        pendingSync: const Value(true),
      ),
    );
  }

  Future<void> restoreLog(String logId) async {
    final now = DateTime.now();
    await (update(careEvents)..where((e) => e.id.equals(logId))).write(
      CareEventsCompanion(
        deletedAt: const Value(null),
        clientUpdatedAt: Value(now),
        pendingSync: const Value(true),
      ),
    );
  }

  Future<bool> hardDeleteLog(String logId) async {
    final removed = await (delete(careEvents)
          ..where((e) => e.id.equals(logId) & e.deletedAt.isNotNull()))
        .go();
    return removed > 0;
  }

  Future<int> purgeExpiredSoftDeletes({
    int retentionDays = LogRetention.recoveryDays,
  }) async {
    final cutoff = DateTime.now().subtract(Duration(days: retentionDays));
    return (delete(careEvents)
          ..where(
            (e) =>
                e.deletedAt.isNotNull() &
                e.deletedAt.isSmallerThanValue(cutoff),
          ))
        .go();
  }

  /// One query for the picker, including paused nursing and overnight sleep.
  Stream<List<CareEvent>> watchRunningTimers() => _runningTimers().watch();

  Future<List<CareEvent>> runningTimers() => _runningTimers().get();

  Selectable<CareEvent> _runningTimers() {
    return (select(careEvents)..where((e) => _isActive(e) & (
      (e.type.equals('sleep') & _detail<bool>(e, r'$.sleep_in_progress').equals(true)) |
      (e.type.equals('feeding') & _detail<bool>(e, r'$.nursing.in_progress').equals(true))
    )));
  }

  Future<Baby?> getBaby(String babyId) {
    return (select(babies)..where((b) => b.id.equals(babyId)))
        .getSingleOrNull();
  }

  Stream<Baby> watchBaby(String babyId) {
    return (select(babies)..where((b) => b.id.equals(babyId))).watchSingle();
  }

  Future<void> updateBabyProfile({
    required String babyId,
    required String name,
    DateTime? birthDate,
    required bool isPreemie,
  }) async {
    if (name.trim().runes.length > 120) throw ArgumentError('Invalid baby name');
    await (update(babies)..where((b) => b.id.equals(babyId))).write(
      BabiesCompanion(
        name: Value(name),
        birthDate: Value(birthDate),
        isPreemie: Value(isPreemie),
        profilePending: const Value(true),
      ),
    );
  }

  Future<void> insertQuickLog({
    required String babyId,
    required String type,
    required DateTime occurredAt,
  }) {
    return insertLog(
      babyId: babyId,
      type: type,
      occurredAt: occurredAt,
    );
  }

  /// Soft-delete local synced rows missing from a partner's server pull.
  Future<int> reconcileRemoteDeletions({
    required String babyId,
    required Set<String> remoteIds,
    DateTime? since,
  }) async {
    final local =
        await (selectOnly(careEvents)
              ..addColumns([careEvents.id])
              ..where(
                careEvents.babyId.equals(babyId) &
                    _isActive(careEvents) &
                    careEvents.pendingSync.equals(false) &
                    (since == null
                        ? const Constant(true)
                        : careEvents.occurredAt.isBiggerOrEqualValue(since)),
              ))
            .map((row) => row.read(careEvents.id)!)
            .get();

    var removed = 0;
    final now = DateTime.now();
    for (final id in local) {
      if (remoteIds.contains(id)) continue;
      removed +=
          await (update(
            careEvents,
          )..where((e) => e.id.equals(id) & e.pendingSync.equals(false))).write(
            CareEventsCompanion(
              deletedAt: Value(now),
              pendingSync: const Value(false),
            ),
          );
    }
    return removed;
  }

  static bool _sameSecond(DateTime a, DateTime b) =>
      a.millisecondsSinceEpoch ~/ 1000 == b.millisecondsSinceEpoch ~/ 1000;

  Future<int> upsertRemoteCareEvents({
    required String babyId,
    required List<RemoteCareEvent> events,
    bool splitLegacyHistory = false,
    DateTime? since,
  }) async {
    // Load matches in batches, including rows that have moved across the
    // window boundary. Keep each IN clause below SQLite's parameter limit.
    final byId = <String, CareEvent>{};
    for (var i = 0; i < events.length; i += 400) {
      final ids = events.skip(i).take(400).map((event) => event.id);
      final rows = await (select(
        careEvents,
      )..where((e) => e.id.isIn(ids))).get();
      for (final row in rows) {
        byId[row.id] = row;
      }
    }

    var merged = 0;
    for (final remote in events) {
      if (since != null && remote.occurredAt.isBefore(since)) continue;
      final existing = byId[remote.id];
      final detailsJson = jsonEncode(remote.details);
      final updatedAt = remote.clientUpdatedAt ?? remote.occurredAt;

      if (existing != null) {
        // An acknowledged deletion can reappear when a partner restores it.
        // A pending local delete still wins until it has reached the server.
        if (existing.babyId != babyId && splitLegacyHistory) {
          // v16 stored several server children under the same local baby.
          // Move by confirmed event ID, retaining any unsent edit or delete.
          await (update(careEvents)..where((e) => e.id.equals(remote.id)))
              .write(CareEventsCompanion(babyId: Value(babyId)));
        } else if (existing.babyId != babyId) {
          continue;
        }
        if (existing.pendingSync) continue;
        // Drift stores these dates as whole Unix seconds. Compare at that
        // precision, but still detect edits within a second (e.g. side changes).
        if (existing.deletedAt == null &&
            existing.type == remote.type &&
            existing.detailsJson == detailsJson &&
            existing.note == remote.note &&
            existing.loggedByUserId == remote.createdByUserId &&
            existing.loggedByDisplayName == remote.createdByDisplayName &&
            _sameSecond(existing.occurredAt, remote.occurredAt) &&
            _sameSecond(existing.clientUpdatedAt, updatedAt)) {
          continue;
        }
        final updated = await (update(careEvents)..where(
              (e) => e.id.equals(remote.id) & e.pendingSync.equals(false),
            ))
            .write(
              CareEventsCompanion(
                deletedAt: const Value(null),
                type: Value(remote.type),
                occurredAt: Value(remote.occurredAt),
                detailsJson: Value(detailsJson),
                note: Value(remote.note),
                loggedByUserId: Value(remote.createdByUserId),
                loggedByDisplayName: Value(remote.createdByDisplayName),
                clientUpdatedAt: Value(updatedAt),
                pendingSync: const Value(false),
              ),
            );
        if (existing.deletedAt != null) merged += updated;
        continue;
      }

      await into(careEvents).insert(
        CareEventsCompanion.insert(
          id: remote.id,
          babyId: babyId,
          type: remote.type,
          occurredAt: remote.occurredAt,
          detailsJson: Value(detailsJson),
          note: Value(remote.note),
          loggedByUserId: Value(remote.createdByUserId),
          loggedByDisplayName: Value(remote.createdByDisplayName),
          clientUpdatedAt: updatedAt,
          pendingSync: const Value(false),
        ),
      );
      merged++;
    }
    return merged;
  }

  Future<String> insertLog({
    required String babyId,
    required String type,
    required DateTime occurredAt,
    String detailsJson = '{}',
    String note = '',
    String? loggedByUserId,
    String? loggedByDisplayName,
  }) async {
    final id = _uuid.v4();
    await into(careEvents).insert(
      CareEventsCompanion.insert(
        id: id,
        babyId: babyId,
        type: type,
        occurredAt: occurredAt,
        detailsJson: Value(detailsJson),
        note: Value(note),
        loggedByUserId: Value(loggedByUserId),
        loggedByDisplayName: Value(loggedByDisplayName),
        clientUpdatedAt: occurredAt,
        pendingSync: const Value(true),
      ),
    );
    return id;
  }

  /// Wipe local care logs and unlink the baby from any server child.
  /// Used when switching accounts and choosing "start fresh".
  Future<void> clearLocalCareData() async {
    await transaction(() async {
      await delete(careEvents).go();
      await update(babies).write(
        const BabiesCompanion(serverChildId: Value(null)),
      );
    });
  }

  /// Drop server child mapping so the next sync re-links under the new account.
  Future<void> unlinkServerChild() async {
    await update(babies).write(
      const BabiesCompanion(serverChildId: Value(null)),
    );
  }

  ({DateTime start, DateTime end}) _todayRange() {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    return (start: start, end: DateTime(start.year, start.month, start.day + 1));
  }
}
