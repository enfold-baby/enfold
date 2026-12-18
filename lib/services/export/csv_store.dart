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
  String? get userId => _user?.id;

  Future<void> checkProfile() async {
    final current = await _db.careLogDao.getBaby(_baby.id);
    if (await _db.careLogDao.selectedBabyId() != _baby.id ||
        _user?.id != _currentUserId() ||
        current == null ||
        _baby.serverChildId != current.serverChildId ||
        current.name != _baby.name ||
        current.birthDate != _baby.birthDate) {
      throw CsvFailure.changed;
    }
  }

  Future<List<CareEvent>> _history({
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
    return query.get();
  }

  static List<CareLogEntry> _entries(
    List<CareEvent> events, {
    bool export = false,
  }) {
    return mapCareEvents(events)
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
    final events = await _history(start: start, end: end, export: true);
    final input = (events, language);
    final bytes = events.length < 100
        ? _encode(input)
        : await compute(_encode, input);
    await checkProfile();
    return bytes;
  }

  static Uint8List _encode((List<CareEvent>, String) input) {
    final entries = _entries(input.$1, export: true);
    if (entries.isEmpty) throw CsvFailure.empty;
    return CareCsv.encode(entries, input.$2);
  }

  // Parsing, decoding details and indexing a long history can take many
  // frames. Only send immutable data to workers, never a database connection.
  static List<CsvRow> _check(
    ({String baby, List<CareEvent> events, List<CsvRow> rows}) input,
  ) {
    final match = _Matches(input.baby, _entries(input.events));
    return input.rows.map(match.check).toList();
  }

  Future<List<CsvRow>> _checked(List<CsvRow> rows) async {
    final input = (baby: _baby.id, events: await _history(), rows: rows);
    return input.events.length + rows.length < 100
        ? _check(input)
        : compute(_check, input);
  }

  Future<CsvPreview> preview(Uint8List bytes) async {
    final rows = bytes.length < 65536
        ? CareCsv.decode(bytes)
        : await compute(CareCsv.decode, bytes);
    await checkProfile();
    final preview = CsvPreview(await _checked(rows));
    await checkProfile();
    return preview;
  }

  /// Only re-evaluate rows explicitly shown as new. A deletion or partner edit
  /// during review must never promote a skipped row into an unreviewed insert.
  Future<int> apply(CsvPreview preview) => _db.transaction(() async {
    await checkProfile();
    final checked = await _checked(preview.ready);
    final input = (baby: _baby.id, user: _user, rows: checked);
    final inserts = checked.length < 100
        ? _prepare(input)
        : await compute(_prepare, input);
    await _db.batch((batch) => batch.insertAll(_db.careEvents, inserts));
    await checkProfile();
    return inserts.length;
  });

  static List<CareEventsCompanion> _prepare(
    ({String baby, AuthUser? user, List<CsvRow> rows}) input,
  ) {
    final inserts = <CareEventsCompanion>[];
    final now = DateTime.now();
    final author = input.user == null ? null : authorLabelForUser(input.user!);
    for (final row in input.rows) {
      if (row.issue != null) continue;
      final e = row.entry!;
      final details =
          jsonDecode(e.details.toJsonString()) as Map<String, dynamic>;
      details['_csv_pending'] = true;
      inserts.add(
        CareEventsCompanion.insert(
          id: e.id.isEmpty
              ? const Uuid().v4()
              : _Matches.localId(input.baby, e.id),
          babyId: input.baby,
          type: e.type.apiType,
          occurredAt: e.loggedAt,
          detailsJson: Value(jsonEncode(details)),
          note: Value(e.note),
          clientUpdatedAt: now,
          loggedByUserId: Value(input.user?.id),
          loggedByDisplayName: Value(author),
        ),
      );
    }
    return inserts;
  }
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

  static String localId(String baby, String key) =>
      const Uuid().v5(Namespace.url.value, 'enfold:import:$baby:$key');

  CsvRow check(CsvRow row) {
    final e = row.entry;
    if (e == null) return row;
    final fingerprint = CareCsv.fingerprint(e);
    if (content.contains(fingerprint) ||
        (e.id.isNotEmpty &&
            (keys.contains(e.id) || ids.contains(localId(baby, e.id))))) {
      return row.skipped(CsvIssue.duplicate);
    }
    if ((e.id.isNotEmpty && !seenKeys.add(e.id)) ||
        !seenContent.add(fingerprint)) {
      return row.skipped(CsvIssue.repeated);
    }
    return row;
  }
}
