import 'dart:async';
import 'dart:convert';

import 'package:enfold/l10n/generated/app_localizations.dart';
import 'package:enfold/services/api/api_exception.dart';
import 'package:enfold/services/api/enfold_api_client.dart';
import 'package:enfold/services/auth/auth_session.dart';
import 'package:enfold/services/database/app_database.dart';
import 'package:enfold/services/sync/sync_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../helpers/test_database.dart';

const _session = AuthSession(
  token: 'test',
  user: AuthUser(id: 'me', email: '', displayName: ''),
);

void main() {
  late AppDatabase db;
  late SyncService sync;
  late String baby;
  late List<String> requests;
  late List<Map<String, Object>> events;
  late List<String> children;
  late String family;
  late Future<void> Function(http.Request request)? duringRequest;

  setUp(() async {
    db = createTestDatabase();
    baby = await db.careLogDao.ensureDefaultBaby();
    children = ['child'];
    family = 'family';
    requests = [];
    duringRequest = null;
    final now = DateTime.now().toUtc().toIso8601String();
    events = [
      {
        'id': 'partner-event',
        'child_id': 'child',
        'type': 'feeding',
        'details': {'feed_mode': 'formula', 'bottle_ml': 120},
        'note': 'first',
        'occurred_at': now,
        'client_updated_at': now,
        'created_by_user_id': 'partner',
        'created_by_display_name': 'Partner',
      },
    ];
    final api = EnfoldApiClient(
      httpClient: MockClient((request) async {
        final path = request.url.path;
        requests.add('${request.method} $path');
        await duringRequest?.call(request);
        if (path == '/v1/children') {
          return http.Response(
            jsonEncode([
              for (final child in children)
                {'id': child, 'name': 'Baby', 'family_id': family},
            ]),
            200,
          );
        }
        if (path == '/v1/care-events') {
          final query = request.url.queryParameters;
          if (query['child_id'] == 'missing') {
            return http.Response('{"detail":"Child not found"}', 404);
          }
          if (query['include_live_nursing'] == 'true' &&
              query.containsKey('since')) {
            return http.Response(jsonEncode(events), 200);
          }
        }
        if (request.method == 'PATCH') return http.Response('{}', 200);
        if (request.method == 'DELETE') return http.Response('', 204);
        return http.Response('{}', 400);
      }),
    );
    sync = SyncService(api: api, db: db);
  });
  tearDown(() => db.close());

  Future<SyncResult> refresh({bool Function()? canApply}) => sync.pullRemote(
    session: _session,
    expectedFamily: 'family',
    canApply: canApply,
  );

  test(
    'a partner check reads only care and an unchanged response leaves Drift untouched',
    () async {
      expect((await refresh()).pulled, 1);
      expect(requests, ['GET /v1/children', 'GET /v1/care-events']);
      Future<int> changes() async =>
          (await db.customSelect('SELECT total_changes() AS n').getSingle())
              .read<int>('n');
      final before = await changes();
      expect((await refresh()).ok, isTrue);
      expect(await changes(), before);
      events.single['note'] = 'same-second edit';
      await refresh();
      expect(
        (await db.careLogDao.getActiveLog('partner-event'))!.note,
        'same-second edit',
      );
      events.clear();
      expect((await refresh()).deleted, 1);
      expect(await db.careLogDao.getActiveLog('partner-event'), isNull);
    },
  );

  test(
    'an incomplete child list never removes or replaces previously shared care',
    () async {
      await refresh();
      events.clear();
      children.add('missing');
      expect((await refresh()).ok, isFalse);
      expect(await db.careLogDao.getActiveLog('partner-event'), isNotNull);
    },
  );

  test(
    'leaving a family during the request discards the response and child link',
    () async {
      var linked = true;
      duringRequest = (request) async {
        if (request.url.path == '/v1/care-events') linked = false;
      };
      expect((await refresh(canApply: () => linked)).pulled, 0);
      expect(await db.careLogDao.getActiveLog('partner-event'), isNull);
      expect((await db.careLogDao.getBaby(baby))!.serverChildId, isNull);
      family = 'another-family';
      expect((await refresh()).ok, isFalse);
      expect(await db.careLogDao.getActiveLog('partner-event'), isNull);
    },
  );

  test(
    'a pending local edit survives a partner check and a slow upload response',
    () async {
      await refresh();
      final dao = db.careLogDao;
      const id = 'partner-event';
      await dao.updateLog(logId: id, note: 'local');
      await refresh();
      expect((await dao.getActiveLog(id))!.note, 'local');
      duringRequest = (request) async {
        if (request.method == 'PATCH') {
          await dao.updateLog(logId: id, note: 'newer edit');
        }
      };
      expect((await sync.syncPending(session: _session)).ok, isTrue);
      expect((await dao.pendingUpserts(baby)).single.note, 'newer edit');
    },
  );

  test('a partner check cannot resurrect a pending offline deletion', () async {
    await refresh();
    final dao = db.careLogDao;
    const id = 'partner-event';
    await dao.softDeleteLog(id);
    await refresh();
    final deleted = await dao.getLog(id);
    expect(deleted!.deletedAt, isNotNull);
    expect(deleted.pendingSync, isTrue);
  });

  test(
    'restoring while delete is in flight keeps the restore pending',
    () async {
      await refresh();
      final dao = db.careLogDao;
      await dao.softDeleteLog('partner-event');
      duringRequest = (request) async {
        if (request.method == 'DELETE') await dao.restoreLog('partner-event');
      };
      expect((await sync.syncPending(session: _session)).ok, isTrue);
      expect((await dao.pendingUpserts(baby)).single.id, 'partner-event');
    },
  );

  test(
    'a large history spans multiple lookup batches without duplicating entries',
    () async {
      final original = events.single;
      events = [
        for (var i = 0; i < 1001; i++) {...original, 'id': 'event-$i'},
      ];
      expect((await refresh()).pulled, 1001);
      expect((await refresh()).pulled, 0);
      expect((await db.select(db.careEvents).get()).length, 1001);
    },
  );

  for (final language in ['en', 'ro']) {
    testWidgets(
      'a stalled care download times out in $language without exposing transport errors',
      (tester) async {
        final stalled = Completer<http.Response>();
        final client = EnfoldApiClient(
          httpClient: MockClient((_) => stalled.future),
          l10n: lookupAppL10n(Locale(language)),
        );
        final request = client.listCareEvents(token: 'test', childId: 'child');
        final check = expectLater(
          request,
          throwsA(
            isA<ApiException>().having(
              (e) => e.message,
              'localized message',
              contains(
                language == 'en' ? 'retry automatically' : 'reîncerca automat',
              ),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 13));
        await check;
        stalled.complete(http.Response('[]', 200));
      },
    );
  }
}
