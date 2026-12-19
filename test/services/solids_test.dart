import 'dart:convert';

import 'package:enfold/features/logs/models/care_trends.dart';
import 'package:enfold/features/logs/models/daily_timeline.dart';
import 'package:enfold/features/logs/providers/logs_providers.dart';
import 'package:enfold/features/partner/models/partner_handover.dart';
import 'package:enfold/features/solids/food_diary.dart';
import 'package:enfold/features/solids/solid_meal.dart';
import 'package:enfold/features/today/models/care_log_details.dart';
import 'package:enfold/features/today/models/care_log_entry.dart';
import 'package:enfold/features/today/models/log_type.dart';
import 'package:enfold/features/today/models/today_summary.dart';
import 'package:enfold/services/export/care_csv.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

void main() {
  final now = DateTime(2026, 12, 19, 13);
  const tags = {FoodAllergen.egg, FoodAllergen.milk};
  CareLogEntry meal(
    String name,
    int days, {
    Set<FoodAllergen> allergens = const {},
    MealObservation observation = MealObservation.unrecorded,
  }) => CareLogEntry(
    id: 'm$days',
    type: LogType.solids,
    loggedAt: now.subtract(Duration(days: days)),
    pendingSync: false,
    details: CareLogDetails(
      meal: SolidMeal(
        food: name,
        allergens: allergens,
        observation: observation,
      ),
    ),
  );

  test(
    'tags and observations round trip in both languages and keep a stable order',
    () {
      for (final o in MealObservation.values) {
        final original = meal(
          'Ou, pâine',
          0,
          allergens: FoodAllergen.values.reversed.toSet(),
          observation: o,
        );
        final raw = original.details.toJsonString();
        final restored = CareLogDetails.fromJsonString(raw);
        expect(restored.meal!.observation, o);
        expect(restored.meal!.allergens, FoodAllergen.values.toSet());
        expect(restored.toJsonString(), raw);
        for (final locale in ['en', 'ro']) {
          final imported = CareCsv.decode(
            CareCsv.encode([original], locale),
          ).single;
          expect(imported.issue, isNull);
          expect(imported.entry!.details.toJsonString(), raw);
        }
      }
    },
  );

  test(
    'nut groups remain distinct and a reaction filters the meal as a whole',
    () {
      final recent = meal('Rice cake', 1, allergens: {FoodAllergen.peanut});
      final first = meal(
        '  RICE   cake ',
        8,
        allergens: {FoodAllergen.peanut, FoodAllergen.nuts},
        observation: MealObservation.possibleReaction,
      );
      final diary = FoodDiary([recent, meal('Pară', 3), first]);
      expect(diary.foods, hasLength(2));
      expect(diary.foods['rice cake']!.first, first);
      expect(diary.foods['rice cake']!.last, recent);
      expect(diary.allergens[FoodAllergen.nuts]!.count, 1);
      expect(diary.allergens[FoodAllergen.peanut]!.count, 2);
      expect(diary.filter(search: ' PARĂ '), hasLength(1));
      expect(diary.filter(search: 'para'), hasLength(1));
      expect(diary.filter(food: 'rice cake', reactions: true), [first]);
      expect(diary.filter(search: 'cake', allergen: FoodAllergen.nuts), [
        first,
      ]);
      expect(diary.filter(search: 'Pară', reactions: true), isEmpty);
    },
  );

  test(
    'CSV rejects missing dishes, unknown or duplicate allergens and invalid observations',
    () {
      final rows = CareCsv.decode(
        utf8.encode(
          'type,occurred_at,food,allergens,observation\n'
          'solids,2026-03-26 14:30,  ,milk,\n'
          'solids,2026-03-26 14:30,Cake,egg|unknown,\n'
          'solids,2026-03-26 14:30,Cake,ou|egg,\n'
          'solids,2026-03-26 14:30,Cake,egg,safe\n'
          'Alimente,2026-03-26 14:30,Clătite,Ou|Lapte,\n',
        ),
      );
      expect(rows.take(4).map((r) => r.issue), everyElement(CsvIssue.value));
      final imported = rows.last.entry!.details.meal!;
      expect(imported.allergens, tags);
      expect(imported.observation, MealObservation.unrecorded);
    },
  );

  test(
    'one solid meal counts once in Trends, Timeline and handover and never as milk',
    () {
      final meals = [meal('Pancakes', 0, allergens: tags)];
      final trends = CareTrends.calculate(meals, now: now, count: 7);
      expect(trends.totals[TrendMetric.solidMeals], 1);
      expect(trends.totals[TrendMetric.feeds], isNull);
      expect(trends.totals[TrendMetric.bottle], isNull);
      expect(DailyTimeline.forDay(now, meals, now: now).items, hasLength(1));
      expect(HandoverSummary(meals, now).solids, 1);
      expect(HandoverSummary(meals, now).feeds, 0);
      expect(TodaySummary.fromEntries(meals, now: now).feedCount, 0);
    },
  );

  test(
    'history, last logged food, deletion and restore are scoped to one baby',
    () async {
      final db = createTestDatabase();
      addTearDown(db.close);
      final dao = db.careLogDao;
      final a = await dao.ensureDefaultBaby();
      final b = await dao.addBaby(name: 'Sam', isPreemie: false);
      final past = DateTime.now().subtract(const Duration(hours: 1));
      Future<String> save(String id, int days) => dao.insertLog(
        babyId: id,
        type: 'solids',
        occurredAt: past.subtract(Duration(days: days)),
        detailsJson: meal(
          'Bread',
          days,
          allergens: tags,
        ).details.toJsonString(),
      );
      final older = await save(a, 9);
      final latest = await save(a, 0);
      Future<FoodDiary> diary(String id) async =>
          FoodDiary(mapCareEvents(await dao.watchSolidMeals(id).first));
      expect((await diary(b)).meals, isEmpty);
      expect((await diary(a)).foods['bread']!.first.id, older);
      expect(
        (await dao.watchLastCompletedLog(a, 'solids').first).single.id,
        latest,
      );
      expect(
        await dao
            .watchTrendLogs(a, past.subtract(const Duration(days: 1)))
            .first,
        hasLength(1),
      );
      await dao.softDeleteLog(older);
      expect((await diary(a)).allergens[FoodAllergen.egg]!.first.id, latest);
      await dao.restoreLog(older);
      expect((await diary(a)).foods['bread']!.count, 2);
      await dao.updateLog(
        logId: older,
        detailsJson: meal('Banana', 9).details.toJsonString(),
      );
      expect((await diary(a)).foods, hasLength(2));
      expect((await diary(a)).allergens[FoodAllergen.egg]!.count, 1);
      expect((await diary(b)).foods, isEmpty);
    },
  );
}
