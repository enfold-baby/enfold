import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:enfold/features/baby/providers/baby_profile_providers.dart';
import 'package:enfold/features/logs/providers/logs_providers.dart';
import 'package:enfold/features/medication/providers/medication_routine_providers.dart';
import 'package:enfold/features/today/models/nursing_session.dart';
import 'package:enfold/features/today/providers/today_log_provider.dart';
import 'package:enfold/services/api/enfold_api_client.dart';
import 'package:enfold/services/auth/account_switch_service.dart';
import 'package:enfold/services/auth/auth_session.dart';
import 'package:enfold/services/database/app_database.dart';
import 'package:enfold/services/database/database_provider.dart';
import 'package:enfold/services/export/care_csv.dart';
import 'package:enfold/services/export/csv_store.dart';
import 'package:enfold/services/sync/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../helpers/test_database.dart';

void main() {
  test(
    'v16 upgrade preserves the original baby, selected id and care history',
    () async {
      final db = AppDatabase.forTesting(
        NativeDatabase.memory(
          setup: (sql) {
            sql.execute('''
        CREATE TABLE babies (id TEXT PRIMARY KEY, name TEXT, birth_date INTEGER,
          is_preemie INTEGER, created_at INTEGER, server_child_id TEXT);
        INSERT INTO babies VALUES ('original', 'Mia', 1234, 1, 5678, 'host');
        CREATE TABLE app_settings (id INTEGER PRIMARY KEY);
        INSERT INTO app_settings VALUES (1);
        CREATE TABLE care_events (id TEXT PRIMARY KEY, baby_id TEXT);
        INSERT INTO care_events VALUES ('log', 'original');
        PRAGMA user_version=16;
      ''');
          },
        ),
      );
      addTearDown(db.close);
      expect(await db.careLogDao.ensureDefaultBaby(), 'original');
      final original = (await db.careLogDao.profiles()).single;
      expect(original.name, 'Mia');
      expect(original.isPreemie, isTrue);
      expect(original.isAdditional, isFalse);
      expect(original.serverChildId, 'host');
      expect(
        (await db
                .customSelect('SELECT active_baby_id FROM app_settings')
                .getSingle())
            .read<String>('active_baby_id'),
        'original',
      );
      expect(
        (await db.customSelect('SELECT baby_id FROM care_events').getSingle())
            .read<String>('baby_id'),
        'original',
      );
    },
  );

  test(
    'a relaunch preserves the selected twin even with identical names and birthdays',
    () async {
      final dir = await Directory.systemTemp.createTemp('profile-test-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/test.sqlite');
      final db = AppDatabase.forTesting(NativeDatabase(file));
      final a = await db.careLogDao.ensureDefaultBaby();
      final date = DateTime(2026, 2, 1);
      await db.careLogDao.updateBabyProfile(
        babyId: a,
        name: 'Alex',
        birthDate: date,
        isPreemie: false,
      );
      final b = await db.careLogDao.addBaby(
        name: 'Alex',
        birthDate: date,
        isPreemie: true,
      );
      await db.close();
      final reopened = AppDatabase.forTesting(NativeDatabase(file));
      addTearDown(reopened.close);
      expect(await reopened.careLogDao.ensureDefaultBaby(), b);
      expect((await reopened.careLogDao.profiles()).map((b) => b.id), [a, b]);
      expect(
        (await reopened.careLogDao.watchSelectedBaby().first).isPreemie,
        isTrue,
      );
      await reopened.careLogDao.selectBaby(a);
      expect(
        (await reopened.careLogDao.watchSelectedBaby().first).isPreemie,
        isFalse,
      );
    },
  );

  test(
    'live sleep and nursing survive switching, stale controls cannot affect a sibling',
    () async {
      final c = createTestContainer();
      addTearDown(c.dispose);
      final db = c.read(databaseProvider);
      final dao = db.careLogDao;
      final a = await dao.ensureDefaultBaby();
      final actions = c.read(careLogActionsProvider);
      final sleep = await actions.startSleepNow();
      await actions.startNursing(NursingSide.left);
      final nursing = (await dao.getOpenNursing(a))!.id;
      expect((await c.read(openSleepProvider.future))!.id, sleep);
      expect((await c.read(openNursingProvider.future))!.id, nursing);
      final b = await dao.addBaby(name: 'Eva', isPreemie: true);
      expect((await c.read(activeBabyProvider.future)).id, b);
      expect(await dao.ensureDefaultBaby(), b);
      final second = await actions.startSleepNow();
      await actions.startNursing(NursingSide.right);
      expect(await actions.wakeFromSleep(sleep), isFalse);
      expect(
        await actions.changeNursing(nursing, NursingAction.finish),
        isFalse,
      );
      expect((await dao.getOpenNursing(b))!.id, isNot(nursing));
      expect(await actions.wakeFromSleep(second), isTrue);
      await dao.selectBaby(a);
      expect(await actions.wakeFromSleep(sleep), isTrue);
      expect(
        await actions.changeNursing(nursing, NursingAction.finish),
        isTrue,
      );
      expect(await dao.getOpenNursing(b), isNotNull);
    },
  );

  test(
    'a reminder logs for its owner, exports and account cleanup respect identity',
    () async {
      final c = createTestContainer();
      addTearDown(c.dispose);
      final db = c.read(databaseProvider);
      final dao = db.careLogDao;
      final a = await dao.ensureDefaultBaby();
      final r = await db.medicationRoutineDao.upsertDaily(
        babyId: a,
        name: 'D',
        hour: 9,
        minute: 0,
      );
      final store = CsvStore(db, (await dao.getBaby(a))!, null, () => null);
      final import = await store.preview(
        utf8.encode('type,occurred_at\ndiaper,2026-03-26 14:30'),
      );
      final b = await dao.addBaby(name: 'Ana', isPreemie: false);
      await expectLater(store.apply(import), throwsA(CsvFailure.changed));
      await expectLater(store.export('en'), throwsA(CsvFailure.changed));
      final routine = (await db.medicationRoutineDao.getById(r))!;
      await c.read(medicationRoutineActionsProvider).giveNow(routine);
      expect((await dao.getTodayLogs(a)).single.type, 'medication');
      expect(await dao.getTodayLogs(b), isEmpty);
      await AccountSwitchService(db).clearLocalCareData();
      expect((await dao.profiles()).single.name, 'Baby');
      expect(await dao.ensureDefaultBaby(), a);
      expect(await dao.getTodayLogs(a), isEmpty);
    },
  );

  test(
    'same birthday, offline retry, partner discovery and independent edits',
    () async {
      final children = <Map<String, dynamic>>[
        {
          'id': 'one',
          'family_id': 'family',
          'name': 'Mia',
          'birth_date': '2026-05-04',
        },
      ];
      final care = <Map<String, dynamic>>[];
      var interrupt = true;
      var interruptPull = false;
      String? lastSince;
      final api = EnfoldApiClient(
        httpClient: MockClient((request) async {
          final path = request.url.path;
          dynamic data;
          if (request.body.isNotEmpty) {
            data = jsonDecode(utf8.decode(request.bodyBytes));
          }
          http.Response ok(Object o) => http.Response.bytes(
            utf8.encode(jsonEncode(o)),
            200,
            headers: {'content-type': 'application/json'},
          );
          if (path == '/v1/children') {
            expect(request.url.queryParameters['include_siblings'], 'true');
            return ok(children);
          }
          if (path == '/v1/children/additional') {
            children.add({
              ...data as Map<String, dynamic>,
              'family_id': 'family',
            });
            if (interrupt) {
              interrupt = false;
              return http.Response('{}', 503);
            }
            return ok(children.last);
          }
          if (path.startsWith('/v1/children/') && request.method == 'PATCH') {
            final child = children.singleWhere(
              (c) => c['id'] == path.split('/').last,
            );
            child.addAll(data);
            return ok(child);
          }
          if (path == '/v1/care-events' && request.method == 'POST') {
            care.add(data);
            return ok(data);
          }
          if (path == '/v1/care-events' && request.method == 'GET') {
            if (interruptPull) return http.Response('{}', 403);
            lastSince = request.url.queryParameters['since'];
            return ok(
              care
                  .where(
                    (e) =>
                        e['child_id'] ==
                        request.url.queryParameters['child_id'],
                  )
                  .toList(),
            );
          }
          if (path.startsWith('/v1/care-events/')) {
            return http.Response('{}', 404);
          }
          if (path == '/v1/milestones' || path == '/v1/growth-measurements') {
            return ok([]);
          }
          fail('Unexpected request: $path');
        }),
      );
      const session = AuthSession(
        token: '',
        user: AuthUser(id: 'u', email: '', displayName: ''),
      );
      final db = createTestDatabase(), partner = createTestDatabase();
      addTearDown(db.close);
      addTearDown(partner.close);
      final sync = SyncService(db: db, api: api);
      final other = SyncService(db: partner, api: api);
      final first = await db.careLogDao.ensureDefaultBaby();
      final original = await partner.careLogDao.ensureDefaultBaby();
      final second = await db.careLogDao.addBaby(
        name: 'Eva',
        birthDate: DateTime(2026, 5, 4),
        isPreemie: true,
      );
      await db.careLogDao.insertLog(
        babyId: first,
        type: 'diaper',
        occurredAt: DateTime.now(),
        note: 'a',
      );
      await db.careLogDao.insertLog(
        babyId: second,
        type: 'diaper',
        occurredAt: DateTime.now(),
        note: 'b',
      );
      expect((await sync.syncPending(session: session)).ok, isFalse);
      final retry = await sync.syncAll(session: session);
      expect(retry.ok, isTrue, reason: retry.error);
      expect(children, hasLength(2));
      expect(care.map((e) => e['child_id']), ['one', children.last['id']]);
      await other.rebindToFamilyPrimaryChild(session: session);
      interruptPull = true;
      expect((await other.syncAll(session: session)).ok, isFalse);
      expect(await partner.careLogDao.profiles(), hasLength(1));
      interruptPull = false;
      final result = await other.syncAll(session: session);
      expect(lastSince, startsWith('2000-'));
      expect(result.ok, isTrue, reason: result.error);
      final profiles = await partner.careLogDao.profiles();
      expect(profiles.map((b) => b.name), ['Mia', 'Eva']);
      expect(profiles.last.isPreemie, isTrue);
      expect(profiles.first.birthDate, profiles.last.birthDate);
      expect(await partner.careLogDao.ensureDefaultBaby(), original);
      expect(
        (await partner.careLogDao.getTodayLogs(original)).single.note,
        'a',
      );
      expect(
        (await partner.careLogDao.getTodayLogs(profiles.last.id)).single.note,
        'b',
      );
      await partner.careLogDao.updateBabyProfile(
        babyId: profiles.last.id,
        name: 'Evi',
        isPreemie: false,
      );
      expect((await other.syncPending(session: session)).ok, isTrue);
      await sync.pullRemote(session: session);
      expect((await db.careLogDao.getBaby(second))!.name, 'Evi');
      expect((await db.careLogDao.getBaby(first))!.name, 'Mia');
      expect(await db.careLogDao.ensureDefaultBaby(), second);
    },
  );
}
