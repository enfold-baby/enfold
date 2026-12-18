import 'package:enfold/features/today/models/bottle.dart';
import 'package:enfold/features/today/models/care_log_details.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_database.dart';

void main() {
  const formula = BottleMilk.formula;
  const expressed = BottleMilk.expressed;

  test('first bottle uses familiar amounts in the selected units', () {
    const history = BottleHistory([]);
    expect(history.initialMilk, formula);
    expect(history.suggestions(formula, imperial: false), [60, 90, 120, 150]);
    expect(history.suggestions(expressed, imperial: true), [59, 89, 118, 148]);
  });

  test(
    'repeat the last bottle, then rank by frequency and recency per milk',
    () {
      final history = BottleHistory([
        expressed.details(100),
        for (final ml in [85, 140, 110, 150, 110, 140, 150, 150])
          formula.details(ml),
      ]);
      expect(history.initialMilk, expressed);
      expect(history.suggestions(expressed, imperial: false), [
        100,
        60,
        90,
        120,
      ]);
      expect(history.suggestions(formula, imperial: false), [
        85,
        150,
        140,
        110,
      ]);
    },
  );

  test('a rounded shortcut keeps its original ml and appears only once', () {
    final history = BottleHistory([formula.details(60), formula.details(59)]);
    expect(history.suggestions(formula, imperial: true), [60, 89, 118, 148]);
    expect(bottleAmountLabel(104, imperial: true, locale: 'ro'), '3,5 fl oz');
    expect(bottleAmountLabel(104, imperial: true, locale: 'en'), '3.5 fl oz');
  });

  test('custom bottles accept positive whole ml and decimal ounces', () {
    expect(parseBottleAmount(' 87 ', imperial: false), 87);
    expect(parseBottleAmount('3,5', imperial: true), 104);
    expect(parseBottleAmount('3.5', imperial: true), 104);
    for (final invalid in [
      '',
      '0',
      '-1',
      '+2',
      'NaN',
      'Infinity',
      '1e3',
      '0.01',
      '1,2.3',
      '9' * 50,
    ]) {
      expect(
        parseBottleAmount(invalid, imperial: false),
        isNull,
        reason: invalid,
      );
      expect(
        parseBottleAmount(invalid, imperial: true),
        isNull,
        reason: invalid,
      );
    }
    expect(parseBottleAmount('1.5', imperial: false), isNull);
  });

  test(
    'history reads completed bottles for this baby, including older formats',
    () async {
      final db = createTestDatabase();
      addTearDown(db.close);
      final dao = db.careLogDao;
      final id = await dao.ensureDefaultBaby();
      final now = DateTime.now();
      Future<String> add(
        CareLogDetails details, {
        String? babyId,
        String type = 'feeding',
        int ago = 1,
      }) => dao.insertLog(
        babyId: babyId ?? id,
        type: type,
        occurredAt: now.subtract(Duration(minutes: ago)),
        detailsJson: details.toJsonString(),
      );

      final legacy = await add(
        const CareLogDetails(feedMode: 'bottle', bottleMl: 120),
        ago: 3,
      );
      final pumped = await add(expressed.details(95), ago: 2);
      await add(formula.details(90), babyId: 'other');
      await add(formula.details(90), type: 'pumping');
      await add(formula.details(0));
      await add(formula.details(null));
      await add(formula.details(90), ago: -60);
      await add(
        const CareLogDetails(
          feedMode: 'breast',
          breastDelivery: 'direct',
          bottleMl: 90,
        ),
      );
      await dao.softDeleteLog(await add(formula.details(80)));
      await dao.insertLog(
        babyId: id,
        type: 'feeding',
        occurredAt: now,
        detailsJson:
            '{"feed_mode":"formula","bottle_ml":90,"nursing":{"in_progress":true}}',
      );
      expect((await dao.recentBottles(id)).map((row) => row.id), [
        pumped,
        legacy,
      ]);
      await dao.updateLog(
        logId: pumped,
        detailsJson: expressed.details(105).toJsonString(),
      );
      final edited = (await dao.recentBottles(id)).first;
      expect(CareLogDetails.fromJsonString(edited.detailsJson).bottleMl, 105);
      for (var i = 0; i < 30; i++) {
        await add(formula.details(110));
      }
      final recent = await dao.recentBottles(id);
      expect(recent, hasLength(30));
      expect(recent.map((r) => r.id), isNot(contains(legacy)));
    },
  );
}
