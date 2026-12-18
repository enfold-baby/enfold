import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/auth/display_name.dart';
import '../../features/logs/providers/logs_providers.dart';
import '../../features/today/models/care_log_entry.dart';
import '../../features/today/models/log_type.dart';
import '../api/enfold_api_client.dart';
import '../database/app_database.dart';
import 'care_csv.dart';

class CsvPreview {
  CsvPreview(this.rows);
  final List<CsvRow> rows;
  late final ready = rows.where((r) => r.issue == null).toList();
  late final duplicates = rows
      .where(
        (r) => r.issue == CsvIssue.duplicate || r.issue == CsvIssue.repeated,
      )
      .toList();
  late final invalid = rows.where((r) => r.entry == null).toList();
}

/// A review belongs to one local profile and one account, even if a file
/// picker was still open when the account changed.
class CsvStore {
  CsvStore(this._db, this._baby, this._user, this._currentUserId);
  final AppDatabase _db;
  final Baby _baby;
  final AuthUser? _user;
  final String? Function() _currentUserId;
  String get babyName => _baby.name;

  Future<void> checkProfile() async {
    final current = await _db.careLogDao.getBaby(_baby.id);
    if (_user?.id != _currentUserId() ||
        current == null ||
        _baby.serverChildId != current.serverChildId ||
        current.name != _baby.name ||
        current.birthDate != _baby.birthDate) {
      throw CsvFailure.changed;
    }
  }

  Future<List<CareLogEntry>> _history({
    DateTime? start,
    DateTime? end,
    bool export = false,
  }) async {
    final query = _db.select(_db.careEvents)
      ..where((e) => e.babyId.equals(_baby.id));
    if (start != null) {
      query.where((e) => e.occurredAt.isBiggerOrEqualValue(start));
    }
    if (end != null) query.where((e) => e.occurredAt.isSmallerThanValue(end));
    if (export) query.where((e) => e.deletedAt.isNull());
    query.orderBy([
      (e) => OrderingTerm.asc(e.occurredAt),
      (e) => OrderingTerm.asc(e.id),
    ]);
    final entries = mapCareEvents(await query.get());
    return entries
        .where(
          (e) =>
              (e.type != LogType.tummyTime ||
                  e.details.activity == 'tummy_time') &&
              (!export ||
                  (e.details.sleepInProgress != true &&
                      e.details.nursing?.inProgress != true)),
        )
        .toList();
  }

  Future<Uint8List> export(
    String language, {
    DateTime? start,
    DateTime? end,
  }) async {
    await checkProfile();
    final entries = await _history(start: start, end: end, export: true);
    if (entries.isEmpty) throw CsvFailure.empty;
    final bytes = await compute(_encode, (entries, language));
    await checkProfile();
    return bytes;
  }

  static Uint8List _encode((List<CareLogEntry>, String) input) =>
      CareCsv.encode(input.$1, input.$2);

  Future<CsvPreview> preview(Uint8List bytes) async {
    final rows = await compute(CareCsv.decode, bytes);
    await checkProfile();
    final match = _Matches(_baby.id, await _history());
    return CsvPreview(rows.map(match.check).toList());
  }

  /// Only re-evaluate rows explicitly shown as new. A deletion or partner edit
  /// during review must never promote a skipped row into an unreviewed insert.
  Future<int> apply(CsvPreview preview) => _db.transaction(() async {
    await checkProfile();
    final match = _Matches(_baby.id, await _history());
    final inserts = <CareEventsCompanion>[];
    final now = DateTime.now();
    for (final row in preview.ready) {
      if (match.check(row).issue != null) continue;
      final e = row.entry!;
      final details =
          jsonDecode(e.details.toJsonString()) as Map<String, dynamic>;
      details['_csv_pending'] = true;
      inserts.add(
        CareEventsCompanion.insert(
          id: e.id.isEmpty ? const Uuid().v4() : match.localId(e.id),
          babyId: _baby.id,
          type: e.type.apiType,
          occurredAt: e.loggedAt,
          detailsJson: Value(jsonEncode(details)),
          note: Value(e.note),
          clientUpdatedAt: now,
          loggedByUserId: Value(_user?.id),
          loggedByDisplayName: Value(
            _user == null ? null : authorLabelForUser(_user),
          ),
        ),
      );
    }
    await _db.batch((batch) => batch.insertAll(_db.careEvents, inserts));
    await checkProfile();
    return inserts.length;
  });
}

class _Matches {
  _Matches(this.baby, List<CareLogEntry> history) {
    for (final e in history) {
      ids.add(e.id);
      keys.add(CareCsv.keyFor(e.id));
      content.add(CareCsv.fingerprint(e));
    }
  }

  final String baby;
  final ids = <String>{}, keys = <String>{}, content = <String>{};
  final seenKeys = <String>{}, seenContent = <String>{};

  String localId(String key) =>
      const Uuid().v5(Namespace.url.value, 'enfold:import:$baby:$key');

  CsvRow check(CsvRow row) {
    final e = row.entry;
    if (e == null) return row;
    final fingerprint = CareCsv.fingerprint(e);
    if (content.contains(fingerprint) ||
        (e.id.isNotEmpty &&
            (keys.contains(e.id) || ids.contains(localId(e.id))))) {
      return row.skipped(CsvIssue.duplicate);
    }
    if ((e.id.isNotEmpty && !seenKeys.add(e.id)) ||
        !seenContent.add(fingerprint)) {
      return row.skipped(CsvIssue.repeated);
    }
    return row;
  }
}
