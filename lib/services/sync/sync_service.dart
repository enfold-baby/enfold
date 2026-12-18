import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../api/api_exception.dart';
import '../api/enfold_api_client.dart';
import '../api/family_models.dart';
import '../auth/auth_session.dart';
import '../database/app_database.dart';
import '../database/care_log_dao.dart';
import '../../features/settings/providers/locale_providers.dart';
import '../../l10n/generated/app_localizations.dart';

class SyncResult {
  const SyncResult({
    required this.pushed,
    this.pulled = 0,
    this.deleted = 0,
    this.error,
  });

  final int pushed;
  final int pulled;
  final int deleted;
  final String? error;

  bool get ok => error == null;
}

class SyncService {
  SyncService({
    required EnfoldApiClient api,
    required AppDatabase db,
    AppL10n? l10n,
  }) : _api = api,
       _db = db,
       _l10n = l10n ?? lookupAppL10n(resolvedDeviceLocale());

  final EnfoldApiClient _api;
  final AppDatabase _db;

  /// Sync errors surface in the UI ("Sync failed: ..."), so they follow the
  /// app language. The provider passes the same locale the UI shows.
  final AppL10n _l10n;

  static const pullLookbackDays = 2;
  static final _fullHistorySince = DateTime.utc(2000);

  Future<SyncResult> syncAll({
    required AuthSession session,
    bool fullHistory = false,
    DateTime? historyStart,
  }) async {
    final pushResult = await syncPending(session: session);
    if (!pushResult.ok) return pushResult;

    final pullResult = await pullRemote(
      session: session,
      fullHistory: fullHistory,
      historyStart: historyStart,
    );

    // Growth runs on its own so a failure there never holds back care logs.
    final growthResult = await syncGrowth(
      session: session,
      discoverProfiles: false,
    );

    return SyncResult(
      pushed: pushResult.pushed + growthResult.pushed,
      pulled: pullResult.pulled + growthResult.pulled,
      deleted: pushResult.deleted + pullResult.deleted + growthResult.deleted,
      error: pullResult.error ?? growthResult.error,
    );
  }

  /// Keep measurement IDs and milestone keys scoped to their server child.
  Future<SyncResult> syncGrowth({
    required AuthSession session,
    bool discoverProfiles = true,
  }) async {
    try {
      final profiles = await _db.careLogDao.profiles();
      if (profiles.isEmpty) return const SyncResult(pushed: 0);
      final children = [...await _api.listChildren(session.token)];
      var pushed = 0, deleted = 0;
      for (final baby in profiles) {
        final pendingMeasurements = await _db.growthDao.pendingMeasurements(
          baby.id,
        );
        final pendingMilestones = await _db.growthDao.pendingMilestones(
          baby.id,
        );
        if (pendingMeasurements.isEmpty && pendingMilestones.isEmpty) continue;
        final childId = await _uploadProfile(session, baby, children);
        for (final row in pendingMeasurements) {
          if (row.deletedAt != null) {
            try {
              await _api.deleteGrowthMeasurement(
                token: session.token,
                id: row.id,
              );
            } on ApiException catch (e) {
              if (e.statusCode != 404) rethrow;
            }
            deleted++;
          } else {
            await _api.putGrowthMeasurement(
              token: session.token,
              id: row.id,
              childId: childId,
              measuredAt: row.measuredAt,
              weightKg: row.weightKg,
              lengthCm: row.lengthCm,
              headCm: row.headCm,
              note: row.note,
            );
            pushed++;
          }
          await _db.growthDao.markMeasurementPushed(row);
        }
        for (final row in pendingMilestones) {
          if (row.deletedAt != null) {
            try {
              await _api.deleteMilestone(
                token: session.token,
                childId: childId,
                milestoneKey: row.milestoneKey,
              );
            } on ApiException catch (e) {
              if (e.statusCode != 404) rethrow;
            }
            deleted++;
          } else {
            await _api.putMilestone(
              token: session.token,
              childId: childId,
              milestoneKey: row.milestoneKey,
              achievedAt: row.achievedAt,
              note: row.note,
            );
            pushed++;
          }
          await _db.growthDao.markMilestonePushed(row);
        }
      }

      // A failed care pull (or a sibling added between the two requests)
      // must still trigger the first full care download on the next pass.
      if (!discoverProfiles) {
        final known = (await _db.careLogDao.profiles())
            .map((baby) => baby.serverChildId)
            .toSet();
        children.removeWhere((child) => !known.contains(child.id));
      }

      final measurements = <String, List<RemoteGrowthMeasurement>>{};
      final milestones = <String, List<RemoteMilestone>>{};
      for (final child in children) {
        final id = child.id;
        measurements[id] = await _api.listGrowthMeasurements(
          token: session.token,
          childId: id,
        );
        milestones[id] = await _api.listMilestones(
          token: session.token,
          childId: id,
        );
        if (measurements[id]!.any((m) => m.childId != id) ||
            milestones[id]!.any((m) => m.childId != id)) {
          throw ApiException(_l10n.syncFailedSafe);
        }
      }
      return await _db.transaction(() async {
        final links = await _mapChildren(children);
        var pulled = 0;
        // Move legacy rows before deletion reconciliation on either sibling.
        if (links.length > 1) {
          for (final entry in links.entries) {
            for (final item in measurements[entry.key]!) {
              await (_db.update(_db.growthMeasurements)..where(
                    (r) =>
                        r.id.equals(item.id) &
                        r.babyId.equals(entry.value.id).not(),
                  ))
                  .write(
                    GrowthMeasurementsCompanion(babyId: Value(entry.value.id)),
                  );
            }
          }
        }
        for (final entry in links.entries) {
          pulled += await _db.growthDao.mergeRemoteMeasurements(
            babyId: entry.value.id,
            remote: measurements[entry.key]!,
          );
          pulled += await _db.growthDao.mergeRemoteMilestones(
            babyId: entry.value.id,
            remote: milestones[entry.key]!,
          );
        }
        return SyncResult(pushed: pushed, pulled: pulled, deleted: deleted);
      });
    } on ApiException catch (e) {
      return SyncResult(pushed: 0, error: e.message);
    } catch (_) {
      return SyncResult(pushed: 0, error: _l10n.syncFailedSafe);
    }
  }

  Future<SyncResult> syncPending({required AuthSession session}) async {
    try {
      var pushed = 0, deleted = 0;
      List<ChildProfile>? children;
      for (final baby in await _db.careLogDao.profiles()) {
        final pendingDeletes =
            await (_db.select(_db.careEvents)
                  ..where(
                    (e) =>
                        e.babyId.equals(baby.id) &
                        e.pendingSync.equals(true) &
                        e.deletedAt.isNotNull(),
                  )
                  ..orderBy([(e) => OrderingTerm.asc(e.occurredAt)]))
                .get();

        final pendingUpserts = await _db.careLogDao.pendingUpserts(baby.id);
        if (pendingDeletes.isEmpty &&
            pendingUpserts.isEmpty &&
            baby.serverChildId != null &&
            !baby.profilePending) {
          continue;
        }
        children ??= [...await _api.listChildren(session.token)];
        final serverChildId = await _uploadProfile(session, baby, children);

        for (final event in pendingDeletes) {
          try {
            await _api.deleteCareEvent(token: session.token, eventId: event.id);
          } on ApiException catch (e) {
            if (e.statusCode != 404) rethrow;
          }
          // A restore during the request is a new pending upload.
          await (_db.update(_db.careEvents)..where(
                (e) =>
                    e.id.equals(event.id) &
                    e.deletedAt.equals(event.deletedAt!),
              ))
              .write(const CareEventsCompanion(pendingSync: Value(false)));
          deleted++;
        }

        final imports = <CareEvent>[];
        for (final event in pendingUpserts) {
          final details = _decodeDetails(event.detailsJson);
          if (details['_csv_pending'] == true) {
            imports.add(event);
            continue;
          }
          final payload = (
            type: event.type,
            occurredAt: event.occurredAt,
            details: details,
            note: event.note,
            clientUpdatedAt: event.clientUpdatedAt,
          );

          var synced = false;
          try {
            await _api.updateCareEvent(
              token: session.token,
              eventId: event.id,
              type: payload.type,
              occurredAt: payload.occurredAt,
              details: payload.details,
              note: payload.note,
              clientUpdatedAt: payload.clientUpdatedAt,
            );
            synced = true;
          } on ApiException catch (e) {
            if (e.statusCode != 404) rethrow;
          }

          if (!synced) {
            await _api.createCareEvent(
              token: session.token,
              id: event.id,
              childId: serverChildId,
              type: payload.type,
              occurredAt: payload.occurredAt,
              details: payload.details,
              note: payload.note,
              clientUpdatedAt: payload.clientUpdatedAt,
            );
          }
          await _acknowledge(event);
          pushed++;
        }

        // Regular writes go first. Never fall back to individual creates,
        // which notify partners and would flood them during a history import.
        for (var i = 0; i < imports.length; i += 50) {
          final batch = imports.skip(i).take(50).toList();
          if ((await _db.careLogDao.getBaby(baby.id))?.serverChildId !=
              serverChildId) {
            return SyncResult(
              pushed: pushed,
              deleted: deleted,
              error: _l10n.syncLinkBabyFailed,
            );
          }
          await _api.importCareEvents(
            token: session.token,
            events: [
              for (final e in batch)
                {
                  'id': e.id,
                  'child_id': serverChildId,
                  'type': e.type,
                  'occurred_at': e.occurredAt.toUtc().toIso8601String(),
                  'details': _decodeDetails(e.detailsJson)
                    ..remove('_csv_pending'),
                  'note': e.note,
                  'client_updated_at': e.clientUpdatedAt
                      .toUtc()
                      .toIso8601String(),
                },
            ],
          );
          await _db.transaction(() async {
            for (final event in batch) {
              await _acknowledge(event, imported: true);
            }
          });
          pushed += batch.length;
        }
      }
      return SyncResult(pushed: pushed, deleted: deleted);
    } on ApiException catch (e) {
      return SyncResult(pushed: 0, error: e.message);
    } catch (e) {
      return SyncResult(pushed: 0, error: e.toString());
    }
  }

  Future<SyncResult> pullRemote({
    required AuthSession session,
    bool fullHistory = false,
    DateTime? historyStart,
    String? expectedFamily,
    bool Function()? canApply,
  }) async {
    try {
      final profiles = await _db.careLogDao.profiles();
      if (profiles.isEmpty) return const SyncResult(pushed: 0);
      final children = await _api.listChildren(session.token);
      if (children.isEmpty) return const SyncResult(pushed: 0);

      if (expectedFamily != null &&
          children.any((child) => child.familyId != expectedFamily)) {
        return SyncResult(pushed: 0, error: _l10n.syncFailedSafe);
      }

      DateTime? since;
      final newSibling =
          children.length > 1 &&
          children.any(
            (child) => !profiles.any((baby) => baby.serverChildId == child.id),
          );
      if (!fullHistory && !newSibling) {
        final now = DateTime.now();
        since = DateTime(now.year, now.month, now.day - pullLookbackDays);
        // Only a history view needs older edits and deletions. Keep ordinary
        // foreground sync on its short interval.
        if (historyStart != null && historyStart.isBefore(since)) {
          since = historyStart;
        }
        // A partner may reopen the app days after seeing a live feed.
        // Include that row so a later finish or discard clears the timer.
        for (final baby in profiles) {
          final open = await _db.careLogDao.getOpenNursing(baby.id);
          if (open != null && open.occurredAt.isBefore(since!)) {
            since = open.occurredAt;
          }
        }
      }

      final history = <String, List<RemoteCareEvent>>{};
      for (final child in children) {
        if (canApply?.call() == false) return const SyncResult(pushed: 0);
        final events = await _api.listCareEvents(
          token: session.token,
          childId: child.id,
          since: since ?? _fullHistorySince,
        );
        if (events.any((e) => e.childId != child.id)) {
          throw ApiException(_l10n.syncFailedSafe);
        }
        history[child.id] = events;
      }
      return await _db.transaction(() async {
        if (canApply?.call() == false) return const SyncResult(pushed: 0);
        final links = await _mapChildren(children);
        var pulled = 0, removed = 0;
        for (final entry in links.entries) {
          pulled += await _db.careLogDao.upsertRemoteCareEvents(
            babyId: entry.value.id,
            events: history[entry.key]!,
            since: since,
            splitLegacyHistory: links.length > 1,
          );
        }
        for (final entry in links.entries) {
          removed += await _db.careLogDao.reconcileRemoteDeletions(
            babyId: entry.value.id,
            remoteIds: history[entry.key]!.map((e) => e.id).toSet(),
            since: since,
          );
        }
        if (canApply?.call() == false) throw const _DiscardPull();
        return SyncResult(pushed: 0, pulled: pulled, deleted: removed);
      });
    } on _DiscardPull {
      return const SyncResult(pushed: 0);
    } on ApiException catch (e) {
      return SyncResult(pushed: 0, error: e.message);
    } catch (e) {
      return SyncResult(pushed: 0, error: e.toString());
    }
  }

  // Only an unbound primary can adopt the family's first child. A second
  // child always has a distinct identity, even with an identical birth date.
  String _siblingId(Baby baby, ChildProfile primary) => const Uuid().v5(
    Namespace.url.value,
    'enfold:sibling:${primary.familyId ?? primary.id}:${baby.id}',
  );

  Future<String> _uploadProfile(
    AuthSession session,
    Baby baby,
    List<ChildProfile> children,
  ) async {
    var child = children.where((c) => c.id == baby.serverChildId).firstOrNull;
    final wasLinked = child != null;
    if (child == null && !baby.isAdditional) {
      if (children.isEmpty) {
        child = await _api.createChild(
          token: session.token,
          name: baby.name,
          birthDate: baby.birthDate,
        );
        children.add(child);
      } else {
        child = children.first;
      }
    } else if (child == null) {
      if (children.isEmpty || baby.serverChildId != null) {
        throw ApiException(_l10n.syncLinkBabyFailed);
      }
      final id = _siblingId(baby, children.first);
      child = children.where((c) => c.id == id).firstOrNull;
      if (child == null) {
        child = await _api.saveChildProfile(
          token: session.token,
          id: id,
          name: baby.name,
          birthDate: baby.birthDate,
          isPreemie: baby.isPreemie,
          create: true,
        );
        if (child.id != id) throw ApiException(_l10n.syncLinkBabyFailed);
        children.add(child);
      }
    }
    final id = child.id;
    final differs =
        child.name != baby.name ||
        child.birthDate != baby.birthDate ||
        child.isPreemie != baby.isPreemie;
    if (baby.profilePending &&
        differs &&
        (wasLinked ||
            baby.isAdditional ||
            (child.name == baby.name && child.birthDate == baby.birthDate))) {
      child = await _api.saveChildProfile(
        token: session.token,
        id: id,
        name: baby.name,
        birthDate: baby.birthDate,
        isPreemie: baby.isPreemie,
        create: false,
      );
      children[children.indexWhere((c) => c.id == id)] = child;
    }

    // Do not acknowledge profile changes made while the request was in flight.
    await _db.transaction(() async {
      final current = await _db.careLogDao.getBaby(baby.id);
      if (current == null || current.serverChildId != baby.serverChildId) {
        throw ApiException(_l10n.syncLinkBabyFailed);
      }
      await (_db.update(_db.babies)..where((b) => b.id.equals(baby.id))).write(
        BabiesCompanion(
          serverChildId: Value(id),
          profilePending: current == baby
              ? const Value(false)
              : const Value.absent(),
        ),
      );
    });
    return id;
  }

  /// Materialise every server child independently, in the same transaction
  /// as its snapshot. Never match twins by display name or date of birth.
  Future<Map<String, Baby>> _mapChildren(List<ChildProfile> children) async {
    final local = await _db.careLogDao.profiles();
    final result = <String, Baby>{};
    final mapped = {
      for (final b in local)
        if (b.serverChildId != null) b.serverChildId!: b,
    };
    final primary = local.where((b) => !b.isAdditional).firstOrNull;
    for (final child in children) {
      var baby = mapped[child.id];
      if (baby == null &&
          child == children.first &&
          primary != null &&
          !children.any((c) => c.id == primary.serverChildId)) {
        baby = primary;
      }
      baby ??= local
          .where(
            (b) =>
                b.isAdditional &&
                b.serverChildId == null &&
                _siblingId(b, children.first) == child.id,
          )
          .firstOrNull;
      if (baby == null) {
        final id = const Uuid().v4();
        await _db
            .into(_db.babies)
            .insert(
              BabiesCompanion.insert(
                id: id,
                name: child.name,
                createdAt: DateTime.now(),
                serverChildId: Value(child.id),
                birthDate: Value(child.birthDate),
                isPreemie: Value(child.isPreemie),
                isAdditional: Value(primary != null || child != children.first),
              ),
            );
        baby = (await _db.careLogDao.getBaby(id))!;
      } else {
        final bound = baby.serverChildId == child.id;
        final accept =
            !baby.profilePending &&
            (bound || baby.name == CareLogDao.defaultBabyName);
        final id = baby.id;
        final next = baby.copyWith(
          serverChildId: Value(child.id),
          name: accept ? child.name : baby.name,
          birthDate: accept ? Value(child.birthDate) : Value(baby.birthDate),
          isPreemie: accept ? child.isPreemie : baby.isPreemie,
        );
        if (next != baby) {
          await (_db.update(
            _db.babies,
          )..where((b) => b.id.equals(id))).write(next);
        }
        baby = next;
      }
      result[child.id] = baby;
    }
    return result;
  }

  Future<String?> rebindToFamilyPrimaryChild({
    required AuthSession session,
  }) async {
    final children = await _api.listChildren(session.token);
    final primary = (await _db.careLogDao.profiles())
        .where((b) => !b.isAdditional)
        .firstOrNull;
    if (primary == null) return null;
    final child = children.firstOrNull;
    await _db.transaction(() async {
      await (_db.update(
        _db.babies,
      )..where((b) => b.id.equals(primary.id))).write(
        BabiesCompanion(
          serverChildId: Value(child?.id),
          name: child == null ? const Value.absent() : Value(child.name),
          birthDate: child == null
              ? const Value.absent()
              : Value(child.birthDate),
          isPreemie: child == null
              ? const Value.absent()
              : Value(child.isPreemie),
          profilePending: const Value(false),
        ),
      );
      await _db.careLogDao.selectBaby(primary.id);
    });
    return child?.name;
  }

  // Edits, deletions and live timer changes during a request stay pending.
  Future<void> _acknowledge(CareEvent event, {bool imported = false}) async {
    final cleanDetails = imported
        ? Value(
            jsonEncode(
              _decodeDetails(event.detailsJson)..remove('_csv_pending'),
            ),
          )
        : const Value<String>.absent();
    final count =
        await (_db.update(_db.careEvents)..where(
              (e) =>
                  e.id.equals(event.id) &
                  e.deletedAt.isNull() &
                  e.type.equals(event.type) &
                  e.note.equals(event.note) &
                  e.occurredAt.equals(event.occurredAt) &
                  e.detailsJson.equals(event.detailsJson) &
                  e.clientUpdatedAt.equals(event.clientUpdatedAt),
            ))
            .write(
              CareEventsCompanion(
                pendingSync: const Value(false),
                detailsJson: cleanDetails,
              ),
            );
    // A note-only edit may keep the original details while an insert is in
    // flight. The next sync must PATCH it, since batch retries never overwrite.
    if (imported && count == 0) {
      await (_db.update(_db.careEvents)..where(
            (e) =>
                e.id.equals(event.id) &
                e.pendingSync.equals(true) &
                e.detailsJson.equals(event.detailsJson),
          ))
          .write(CareEventsCompanion(detailsJson: cleanDetails));
    }
  }

  Map<String, dynamic> _decodeDetails(String json) {
    if (json.isEmpty || json == '{}') return {};
    final decoded = jsonDecode(json);
    return decoded is Map<String, dynamic> ? decoded : {};
  }
}

class _DiscardPull implements Exception {
  const _DiscardPull();
}
