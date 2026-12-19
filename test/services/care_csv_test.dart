import 'dart:convert';
import 'dart:typed_data';

import 'package:enfold/features/solids/solid_meal.dart';
import 'package:enfold/features/today/models/care_log_details.dart';
import 'package:enfold/features/today/models/care_log_entry.dart';
import 'package:enfold/features/today/models/log_type.dart';
import 'package:enfold/features/today/models/nursing_session.dart';
import 'package:enfold/services/api/enfold_api_client.dart';
import 'package:enfold/services/auth/auth_session.dart';
import 'package:enfold/services/export/care_csv.dart';
import 'package:enfold/services/export/csv_store.dart';
import 'package:enfold/services/sync/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../helpers/test_database.dart';

void main() {
  final at = DateTime.utc(2026, 12, 16, 2, 10).toLocal();
  CareLogEntry row(LogType type, CareLogDetails details, {String note = ''}) =>
      CareLogEntry(
        id: 'private-${type.name}',
        type: type,
        loggedAt: at,
        pendingSync: true,
        details: details,
        note: note,
        loggedByUserId: 'private-id',
        loggedByDisplayName: 'private-name',
      );

  final nursing = NursingSession.start(NursingSide.left, at)
      .apply(NursingAction.switchSide, at.add(const Duration(seconds: 57)))
      .apply(NursingAction.finish, at.add(const Duration(seconds: 155)));
  final entries = [
    row(LogType.feed, CareLogDetails.fromNursing(nursing)),
    row(
      LogType.diaper,
      const CareLogDetails(wet: true, dirty: true, stoolConsistency: 'soft'),
      note: 'Bine, "aici"\nși acolo',
    ),
    row(
      LogType.sleep,
      CareLogDetails(
        sleepStart: at.subtract(const Duration(hours: 7)),
        sleepEnd: at,
        durationMinutes: 420,
        sleepInProgress: false,
      ),
    ),
    row(
      LogType.medication,
      const CareLogDetails(
        medicationName: 'Vitamina D',
        medicationCategory: 'vitamin',
        medicationDose: '1 picătură',
      ),
    ),
    row(
      LogType.pumping,
      const CareLogDetails(
        bottleMl: 55,
        breastSide: 'left',
        durationMinutes: 10,
      ),
    ),
    row(
      LogType.solids,
      const CareLogDetails(
        meal: SolidMeal(
          food: '=Clătite, pere',
          allergens: {FoodAllergen.egg, FoodAllergen.milk, FoodAllergen.nuts},
          observation: MealObservation.possibleReaction,
        ),
      ),
      note: 'Observație',
    ),
    row(
      LogType.tummyTime,
      const CareLogDetails(activity: 'tummy_time', durationMinutes: 12),
    ),
  ];

  for (final language in ['en', 'ro']) {
    test(
      '$language keeps all seven log types, multiline text, exact timer times and units',
      () {
        final bytes = CareCsv.encode(entries, language);
        final text = utf8.decode(bytes);
        expect(
          text,
          contains(language == 'en' ? 'Date and time' : 'Data și ora'),
        );
        expect(text, isNot(contains('private-')));
        expect(
          text,
          contains(language == 'en' ? 'At breast' : 'Direct la sân'),
        );
        expect(text, contains(language == 'en' ? 'Left' : 'Stânga'));
        expect(text, contains(language == 'en' ? 'soft' : 'moale'));
        expect(text, contains(language == 'en' ? 'Vitamin,' : 'Vitamină,'));
        expect(
          text,
          contains(
            language == 'en'
                ? 'Milk|Egg|Tree nuts'
                : 'Lapte|Ou|Fructe cu coajă lemnoasă',
          ),
        );
        expect(
          text,
          contains(language == 'en' ? 'Possible reaction' : 'Reacție posibilă'),
        );
        expect(text, contains("'=Clătite"));
        expect(bytes.take(3), [239, 187, 191]);
        final decoded = CareCsv.decode(bytes);
        expect(decoded.map((e) => e.issue), everyElement(isNull));
        expect(
          decoded.map((r) => CareCsv.fingerprint(r.entry!)),
          entries.map(CareCsv.fingerprint),
        );
        expect(decoded.first.entry!.details.nursing!.right.inSeconds, 98);
      },
    );
  }

  test('spreadsheet prefixes are escaped and round-trip safely', () {
    for (final note in [
      '=2+2',
      '+123',
      '-6',
      '@test',
      "'=literal",
      "''text",
      '\ttext',
      '   =1',
      '＝1',
    ]) {
      final data = CareCsv.encode([
        row(
          LogType.medication,
          const CareLogDetails(medicationName: '=1', medicationDose: '+5'),
          note: note,
        ),
      ], 'ro');
      expect(utf8.decode(data), contains("'$note"));
      expect(utf8.decode(data), contains("'=1,'+5"));
      expect(CareCsv.decode(data).single.entry!.note, note);
    }
  });

  test(
    'untrusted files reject bad structure, normalized dates and unknown types',
    () {
      for (final file in [
        'x,y\na,b',
        'type,occurred_at,type\nfeed,2026-02-02 18:25,diaper',
        'type,occurred_at\n"feed,2026-01-01 03:00',
      ]) {
        expect(
          () => CareCsv.decode(utf8.encode(file)),
          throwsA(CsvFailure.format),
        );
      }
      expect(
        () => CareCsv.decode(Uint8List(CareCsv.maxBytes + 1)),
        throwsA(CsvFailure.tooLarge),
      );
      expect(
        () => CareCsv.decode(Uint8List.fromList([0xff])),
        throwsA(CsvFailure.format),
      );
      final data = CareCsv.decode(
        utf8.encode(
          'type;occurred_at;bottle_ml\r\n'
          'feeding;2026-02-30 04:00;55\r\n'
          'sleep;2026-01-01 25:00;\r\n'
          'unknown;2026-01-01 05:00;\r\n'
          'feeding;2026-12-16T04:10:00+02:00;55\r\n'
          'diaper;2026-01-01 04:00;55\r\n'
          'feeding;2026-01-01 04:00;-2\r\n'
          'feeding;2026-01-01 04:00',
        ),
      );
      expect(data.map((e) => e.issue), [
        CsvIssue.date,
        CsvIssue.date,
        CsvIssue.type,
        null,
        CsvIssue.value,
        CsvIssue.value,
        CsvIssue.columns,
      ]);
      expect(data[3].entry!.loggedAt, at);
      expect(data[3].entry!.details.feedMode, 'bottle');
    },
  );

  test(
    'review is read only, filters duplicates and rechecks edits and deleted records',
    () async {
      final db = createTestDatabase();
      addTearDown(db.close);
      final dao = db.careLogDao;
      final id = await dao.ensureDefaultBaby();
      final store = CsvStore(db, (await dao.getBaby(id))!, null, () => null);
      final bytes = CareCsv.encode([...entries, entries.last], 'ro');
      final preview = await store.preview(bytes);
      expect(preview.ready, hasLength(entries.length));
      expect(preview.duplicates.single.issue, CsvIssue.repeated);
      expect(await db.select(db.careEvents).get(), isEmpty);
      // A partner added the same feed while the preview was open.
      await dao.insertLog(
        babyId: id,
        type: 'feeding',
        occurredAt: at,
        detailsJson: entries.first.details.toJsonString(),
      );
      expect(await store.apply(preview), entries.length - 1);
      expect(await store.apply(preview), 0);
      final all = await db.select(db.careEvents).get();
      expect(all, hasLength(entries.length));
      expect(all.every((e) => e.pendingSync), isTrue);
      final snapshot = await store.export('en');
      await dao.softDeleteLog(all.first.id);
      await dao.updateLog(logId: all.last.id, note: 'edited');
      expect((await store.preview(snapshot)).ready, isEmpty);
      expect((await store.preview(bytes)).ready, isEmpty);
      expect(
        CareCsv.decode(await store.export('ro')),
        hasLength(entries.length - 1),
      );
    },
  );

  test('a skipped row is never added after a concurrent edit', () async {
    final db = createTestDatabase();
    addTearDown(db.close);
    final dao = db.careLogDao;
    final id = await dao.ensureDefaultBaby();
    final store = CsvStore(db, (await dao.getBaby(id))!, null, () => null);
    final local = await dao.insertLog(
      babyId: id,
      type: 'diaper',
      occurredAt: at,
    );
    final csv = utf8.encode(
      'type,occurred_at,note\ndiaper,2026-12-16T02:10Z,\ndiaper,2026-12-16T02:10Z,new',
    );
    final preview = await store.preview(csv);
    expect(preview.duplicates, hasLength(1));
    expect(preview.ready, hasLength(1));
    await dao.updateLog(logId: local, note: 'edited');
    expect(await store.apply(preview), 1);
    expect(
      (await db.select(db.careEvents).get()).map((e) => e.note),
      unorderedEquals(['edited', 'new']),
    );
  });

  test('a profile change after review cancels the entire import', () async {
    final db = createTestDatabase();
    addTearDown(db.close);
    final dao = db.careLogDao;
    final id = await dao.ensureDefaultBaby();
    final store = CsvStore(db, (await dao.getBaby(id))!, null, () => null);
    final preview = await store.preview(CareCsv.encode(entries, 'en'));
    await dao.updateBabyProfile(
      babyId: id,
      name: 'Different',
      birthDate: at,
      isPreemie: false,
    );
    await expectLater(store.apply(preview), throwsA(CsvFailure.changed));
    expect(await db.select(db.careEvents).get(), isEmpty);
  });

  test(
    'cancelled or switched accounts cannot apply a previous preview',
    () async {
      final db = createTestDatabase();
      addTearDown(db.close);
      final baby = await db.careLogDao.ensureDefaultBaby();
      String? user;
      final store = CsvStore(
        db,
        (await db.careLogDao.getBaby(baby))!,
        null,
        () => user,
      );
      final preview = await store.preview(CareCsv.encode(entries, 'en'));
      user = 'different';
      await expectLater(store.apply(preview), throwsA(CsvFailure.changed));
      expect(await db.select(db.careEvents).get(), isEmpty);
    },
  );

  test(
    'no active timers, unrelated notes or out-of-period logs in the file',
    () async {
      final db = createTestDatabase();
      addTearDown(db.close);
      final dao = db.careLogDao;
      final baby = await dao.ensureDefaultBaby();
      final store = CsvStore(db, (await dao.getBaby(baby))!, null, () => null);
      await dao.insertLog(babyId: baby, type: 'note', occurredAt: at);
      await dao.insertLog(
        babyId: baby,
        type: 'sleep',
        occurredAt: at,
        detailsJson: const CareLogDetails(sleepInProgress: true).toJsonString(),
      );
      await dao.insertLog(
        babyId: baby,
        type: 'feeding',
        occurredAt: at,
        detailsJson: CareLogDetails.fromNursing(
          NursingSession.start(NursingSide.left, at),
        ).toJsonString(),
      );
      await dao.insertLog(
        babyId: baby,
        type: 'diaper',
        occurredAt: at.subtract(const Duration(seconds: 1)),
      );
      await expectLater(
        store.export('ro', start: at),
        throwsA(CsvFailure.empty),
      );
      await dao.insertLog(babyId: baby, type: 'diaper', occurredAt: at);
      expect(CareCsv.decode(await store.export('ro', start: at)), hasLength(1));
    },
  );

  test(
    'large histories survive background parsing, matching, insertion and export',
    () async {
      final db = createTestDatabase();
      addTearDown(db.close);
      final dao = db.careLogDao;
      final baby = await dao.ensureDefaultBaby();
      final store = CsvStore(db, (await dao.getBaby(baby))!, null, () => null);
      final bytes = CareCsv.encode([
        for (var i = 0; i < 1000; i++)
          CareLogEntry(
            id: 'key-$i',
            type: LogType.diaper,
            loggedAt: at.add(Duration(minutes: i)),
            pendingSync: false,
            note: 'Bună, $i',
          ),
      ], 'en');
      expect(bytes.length, greaterThan(65536));
      final preview = await store.preview(bytes);
      expect(await store.apply(preview), 1000);
      final ro = await store.export('ro');
      final repeat = await store.preview(ro);
      expect(repeat.duplicates, hasLength(1000));
      expect(repeat.ready, isEmpty);
      expect(repeat.rows.last.entry!.note, 'Bună, 999');
      await expectLater(
        store.preview(Uint8List(70000)),
        throwsA(CsvFailure.format),
      );
    },
  );

  test('local sleep start and wake produce completed sleep intervals', () {
    final sleep = CareCsv.decode(
      utf8.encode(
        'Tip;Data și ora;Început somn\nSomn;2026-03-26 14:12;2026-03-26 13:15',
      ),
    ).single.entry!;
    expect(sleep.details.sleepEnd, sleep.loggedAt);
    expect(sleep.details.durationMinutes, 57);
    expect(sleep.details.sleepInProgress, isFalse);
  });

  test(
    'offline history retries in quiet batches while concurrent edits remain pending',
    () async {
      final db = createTestDatabase();
      addTearDown(db.close);
      final dao = db.careLogDao;
      final baby = await dao.ensureDefaultBaby();
      final store = CsvStore(db, (await dao.getBaby(baby))!, null, () => null);
      final csv =
          'type,occurred_at,note\n${List.generate(51, (i) => "diaper,2026-03-01 02:15,change $i").join("\n")}';
      expect(await store.apply(await store.preview(utf8.encode(csv))), 51);
      final batches = <int>[];
      final api = EnfoldApiClient(
        httpClient: MockClient((request) async {
          if (request.method == 'GET') {
            return http.Response('[{"id":"child","name":"Baby"}]', 200);
          }
          expect(request.url.path, '/v1/care-events/import');
          final events = jsonDecode(request.body)['events'] as List;
          expect(request.body, isNot(contains('_csv_pending')));
          batches.add(events.length);
          if (batches.length == 1) return http.Response('{}', 503);
          if (batches.length == 2) {
            await dao.updateLog(logId: events.first['id'], note: 'edited');
          }
          return http.Response(jsonEncode({'accepted': events.length}), 200);
        }),
      );
      final service = SyncService(db: db, api: api);
      const session = AuthSession(
        token: '',
        user: AuthUser(id: 'author', displayName: '', email: ''),
      );
      expect((await service.syncPending(session: session)).ok, isFalse);
      expect(await dao.pendingUpserts(baby), hasLength(51));
      expect((await service.syncPending(session: session)).ok, isTrue);
      expect(batches, [50, 50, 1]);
      final changed = (await dao.pendingUpserts(baby)).single;
      expect(changed.note, 'edited');
      expect(changed.detailsJson, isNot(contains('_csv_pending')));
    },
  );
}
