import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:enfold/features/solids/solid_meal.dart';
import 'package:enfold/features/today/models/care_log_details.dart';
import 'package:enfold/features/today/models/log_type.dart';
import 'package:enfold/features/today/models/nursing_session.dart';
import 'package:enfold/features/today/providers/today_log_provider.dart';
import 'package:enfold/services/api/enfold_api_client.dart';
import 'package:enfold/services/auth/auth_providers.dart';
import 'package:enfold/services/auth/auth_session.dart';
import 'package:enfold/services/database/database_provider.dart';
import 'package:enfold/services/sync/family_providers.dart';
import 'package:enfold/services/sync/sync_providers.dart';
import 'package:enfold/services/sync/sync_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../helpers/test_database.dart';

class _User extends AuthSessionNotifier {
  _User(this.id);
  final String id;

  @override
  Future<AuthSession?> build() async => AuthSession(
    token: 'test',
    user: AuthUser(id: id, email: '', displayName: id),
  );
}

/// Two independent SQLite stores use the real request encoder, merge and queue.
class _SharedLog {
  final rows = <String, Map<String, dynamic>>{};
  bool offline = false;
  int historyReads = 0;

  Future<ProviderContainer> device(String user) async {
    final db = createTestDatabase();
    final api = EnfoldApiClient(
      httpClient: MockClient((request) async {
        if (offline) throw http.ClientException('offline');
        final path = request.url.path;
        if (path == '/v1/children') {
          return http.Response(
            '[{"id":"child","family_id":"family","name":"Baby"}]',
            200,
          );
        }
        if (path == '/v1/care-events') {
          if (request.method == 'GET') {
            if (request.url.queryParameters['since']?.startsWith('2000-') ==
                true) {
              historyReads++;
            }
            final visible = rows.values.where(
              (row) =>
                  row['type'] != 'solids' ||
                  request.url.queryParameters['include_solids'] == 'true',
            );
            return http.Response.bytes(
              utf8.encode(jsonEncode(visible.toList())),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          final data = jsonDecode(request.body) as Map<String, dynamic>;
          final id = data['id'] as String;
          if (rows.containsKey(id)) return http.Response('{}', 409);
          rows[id] = {
            ...data,
            'created_by_user_id': user,
            'created_by_display_name': user,
          };
          return http.Response('{}', 200);
        }
        if (path.startsWith('/v1/care-events/')) {
          final id = request.url.pathSegments.last;
          if (!rows.containsKey(id)) return http.Response('{}', 404);
          if (request.method == 'DELETE') {
            rows.remove(id);
            return http.Response('', 204);
          }
          rows[id]!.addAll(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response('{}', 200);
        }
        if (path == '/v1/growth-measurements' || path == '/v1/milestones') {
          return http.Response('[]', 200);
        }
        return http.Response('{}', 404);
      }),
    );
    final container = ProviderContainer(
      overrides: [
        authSessionProvider.overrideWith(() => _User(user)),
        databaseProvider.overrideWithValue(db),
        syncServiceProvider.overrideWithValue(SyncService(api: api, db: db)),
        linkedFamilyIdProvider.overrideWithValue('family'),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    await db.careLogDao.ensureDefaultBaby();
    await container.read(authSessionProvider.future);
    return container;
  }
}

void main() {
  setUp(() {
    final previous = driftRuntimeOptions.dontWarnAboutMultipleDatabases;
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    addTearDown(
      () => driftRuntimeOptions.dontWarnAboutMultipleDatabases = previous,
    );
  });

  test(
    'diary retries an interrupted first load and reuses a full snapshot',
    () async {
      final server = _SharedLog();
      final device = await server.device('first');
      final sync = device.read(syncActionsProvider);
      server.offline = true;
      expect((await sync.ensureFullHistory()).ok, isFalse);
      server.offline = false;
      await Future.wait([sync.ensureFullHistory(), sync.ensureFullHistory()]);
      await sync.ensureFullHistory();
      expect(server.historyReads, 1);
      await sync.syncIfSignedIn(fullHistory: true);
      expect(server.historyReads, 2);
    },
  );

  test(
    'a bottle held for Undo stays private even during a simultaneous partner sync',
    () async {
      final server = _SharedLog();
      final a = await server.device('first');
      final b = await server.device('second');
      final actions = a.read(careLogActionsProvider);
      final decision = Completer<bool>();
      final shown = Completer<void>();
      final saving = actions.saveLog(
        type: LogType.feed,
        occurredAt: DateTime.now(),
        details: const CareLogDetails(feedMode: 'formula', bottleMl: 90),
        offerUndo: () {
          shown.complete();
          return decision.future;
        },
      );
      await shown.future;
      await a.read(syncActionsProvider).syncIfSignedIn();
      await b.read(syncActionsProvider).refreshPartnerCare('family');
      expect(server.rows, isEmpty);
      decision.complete(true);
      await saving;
      expect(server.rows, isEmpty);
      expect(await b.read(todayLogProvider.future), isEmpty);
    },
  );

  test(
    'an offline meal syncs once and a partner can add an observation',
    () async {
      final server = _SharedLog();
      final a = await server.device('first');
      final b = await server.device('second');
      final actions = a.read(careLogActionsProvider);
      final sync = a.read(syncActionsProvider);
      const food = 'Clătite cu măr';
      const tags = {FoodAllergen.egg, FoodAllergen.cereals};
      server.offline = true;
      await actions.saveLog(
        type: LogType.solids,
        occurredAt: DateTime.now(),
        details: const CareLogDetails(
          meal: SolidMeal(food: food, allergens: tags),
        ),
      );
      expect(server.rows, isEmpty);
      server.offline = false;
      await sync.refreshPartnerCare('family');
      await sync.syncIfSignedIn();
      expect(server.rows, hasLength(1));
      await b.read(syncActionsProvider).refreshPartnerCare('family');
      final meal = (await b.read(todayLogProvider.future)).single;
      expect(meal.details.meal!.food, food);
      expect(meal.details.meal!.allergens, tags);
      expect(meal.details.meal!.observation, MealObservation.unrecorded);
      await b
          .read(careLogActionsProvider)
          .updateLogEntry(
            logId: meal.id,
            type: LogType.solids,
            occurredAt: meal.loggedAt,
            note: 'Observație',
            details: const CareLogDetails(
              meal: SolidMeal(
                food: food,
                allergens: tags,
                observation: MealObservation.possibleReaction,
              ),
            ),
          );
      await sync.refreshPartnerCare('family');
      final edited = (await a.read(todayLogProvider.future)).single;
      expect(
        edited.details.meal!.observation,
        MealObservation.possibleReaction,
      );
      expect(edited.note, 'Observație');
      expect(server.rows, hasLength(1));
    },
  );

  test(
    'offline bottle retries once, then both caregivers see changes, deletion and restore',
    () async {
      final server = _SharedLog();
      final a = await server.device('first');
      final b = await server.device('second');
      final actions = a.read(careLogActionsProvider);
      final updates = b.read(syncActionsProvider);
      final dao = b.read(databaseProvider).careLogDao;
      const details = CareLogDetails(
        feedMode: 'breast',
        breastDelivery: 'pumped',
        bottleMl: 105,
      );
      server.offline = true;
      await actions.saveLog(
        type: LogType.feed,
        occurredAt: DateTime.now(),
        details: details,
      );
      expect(a.read(lastSyncResultProvider)?.ok, isFalse);
      expect(server.rows, isEmpty);
      server.offline = false;
      await a.read(syncActionsProvider).refreshPartnerCare('family');
      expect(server.rows, hasLength(1));
      expect((await updates.refreshPartnerCare('family')).pulled, 1);
      final entry = (await b.read(todayLogProvider.future)).single;
      expect(entry.details.bottleMl, 105);
      expect(entry.loggedByUserId, 'first');
      await actions.updateLogEntry(
        logId: entry.id,
        type: LogType.feed,
        occurredAt: entry.loggedAt,
        details: details,
        note: 'edited',
      );
      await updates.refreshPartnerCare('family');
      expect((await dao.getActiveLog(entry.id))!.note, 'edited');
      await actions.softDeleteLog(entry.id);
      await updates.refreshPartnerCare('family');
      expect(await dao.getActiveLog(entry.id), isNull);
      await actions.restoreLog(entry.id);
      await updates.refreshPartnerCare('family');
      expect(await dao.getActiveLog(entry.id), isNotNull);
      expect(server.rows, hasLength(1));
    },
  );

  test(
    'the same live nursing entry switches sides and finishes on a partner device',
    () async {
      final server = _SharedLog();
      final a = await server.device('first');
      final b = await server.device('second');
      final actions = a.read(careLogActionsProvider);
      final updates = b.read(syncActionsProvider);
      final dao = b.read(databaseProvider).careLogDao;
      final baby = await dao.ensureDefaultBaby();
      final start = DateTime.now().subtract(const Duration(minutes: 4));
      await actions.startNursing(NursingSide.left, at: start);
      await a.read(syncActionsProvider).syncIfSignedIn();
      await updates.refreshPartnerCare('family');
      final live = (await dao.getOpenNursing(baby))!;
      await actions.changeNursing(
        live.id,
        NursingAction.switchSide,
        at: start.add(const Duration(minutes: 2)),
      );
      await a.read(syncActionsProvider).syncIfSignedIn();
      await updates.refreshPartnerCare('family');
      final switched = (await dao.getOpenNursing(baby))!;
      expect(switched.id, live.id);
      expect(
        CareLogDetails.fromJsonString(switched.detailsJson).nursing!.side,
        NursingSide.right,
      );
      await actions.changeNursing(
        live.id,
        NursingAction.finish,
        at: start.add(const Duration(minutes: 4)),
      );
      await a.read(syncActionsProvider).syncIfSignedIn();
      await updates.refreshPartnerCare('family');
      expect(await dao.getOpenNursing(baby), isNull);
      expect((await dao.getActiveLog(live.id))!.pendingSync, isFalse);
      expect(server.rows, hasLength(1));
    },
  );
}
