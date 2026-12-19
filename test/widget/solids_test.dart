import 'package:enfold/app.dart';
import 'package:enfold/core/router/app_router.dart';
import 'package:enfold/features/solids/meal_choice.dart';
import 'package:enfold/features/solids/solid_meal.dart';
import 'package:enfold/features/today/models/care_log_details.dart';
import 'package:enfold/l10n/generated/app_localizations.dart';
import 'package:enfold/services/database/database_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

void main() {
  Finder key(String value) => find.byKey(Key(value));

  Future<ProviderContainer> mount(WidgetTester tester, String locale) async {
    final container = createTestContainer();
    addTearDown(container.dispose);
    final db = container.read(databaseProvider);
    tester.view.physicalSize = const Size(320, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await db.settingsDao.setLanguageTag(locale);
    await db.careLogDao.ensureDefaultBaby();
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const EnfoldApp()),
    );
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> tap(WidgetTester tester, String id) async {
    await tester.pumpAndSettle();
    final target = key(id);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 3));
  }

  for (final tag in ['en', 'ro']) {
    testWidgets(
      '$tag meal from quick add, possible reaction, tags, edit and recent food',
      (tester) async {
        final container = await mount(tester, tag);
        final l = lookupAppL10n(Locale(tag));
        final dao = container.read(databaseProvider).careLogDao;
        final baby = await dao.ensureDefaultBaby();
        final name = tag == 'ro' ? 'Clătite cu măr' : 'Apple pancakes';
        await tap(tester, 'quick_add_fab');
        await tap(tester, 'quick_add_solids');
        expect(find.text(l.solidsNew), findsOneWidget);
        await tap(tester, 'save_solids_log');
        expect(find.text(l.solidsRequired), findsOneWidget);
        expect(await dao.getTodayLogs(baby), isEmpty);
        await tester.enterText(key('solids_food'), name);
        await tap(tester, 'allergen_egg');
        await tap(tester, 'allergen_milk');
        await tap(tester, 'observation_possibleReaction');
        await tester.enterText(key('solids_note'), '15 min');
        await tap(tester, 'save_solids_log');
        final first = (await dao.getTodayLogs(baby)).single;
        final meal = CareLogDetails.fromJsonString(first.detailsJson).meal!;
        expect(meal.allergens, {FoodAllergen.milk, FoodAllergen.egg});
        expect(meal.observation, MealObservation.possibleReaction);
        expect(first.note, '15 min');
        expect(first.type, 'solids');
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tester.tap(find.text(l.navLogs));
        await tester.pumpAndSettle();
        await tap(tester, 'logs_hub_solids');
        expect(find.text(l.solidsTitle), findsOneWidget);
        await tap(tester, 'solids_allergens');
        expect(find.text(l.solidsGroupHint), findsOneWidget);
        await tap(tester, 'solids_index_egg');
        expect(key('solids_tag_filter'), findsOneWidget);
        await tap(tester, 'solids_reactions');
        expect(key('log_entry_${first.id}'), findsOneWidget);
        await tap(tester, 'log_entry_${first.id}');
        await tap(tester, 'edit_log_${first.id}');
        expect(find.text(l.solidsEdit), findsOneWidget);
        expect(find.text(name), findsOneWidget);
        expect(
          tester
              .widget<MealChoice>(key('observation_possibleReaction'))
              .selected,
          isTrue,
        );
        await tap(tester, 'allergen_egg');
        await tap(tester, 'observation_noneNoticed');
        await tap(tester, 'save_solids_log');
        final edited = (await dao.getTodayLogs(baby)).single;
        expect(edited.id, first.id);
        final updated = CareLogDetails.fromJsonString(edited.detailsJson).meal!;
        expect(updated.allergens, {FoodAllergen.milk});
        expect(updated.observation, MealObservation.noneNoticed);
        expect(find.text(l.solidsNoMatch), findsOneWidget);
        await tap(tester, 'solids_clear');
        expect(key('log_entry_${first.id}'), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tap(tester, 'add_solids_log');
        await tap(tester, 'recent_${first.id}');
        expect(find.text(name), findsNWidgets(2));
        expect(
          tester.widget<MealChoice>(key('allergen_milk')).selected,
          isFalse,
        );
        expect(
          tester.widget<MealChoice>(key('observation_unrecorded')).selected,
          isTrue,
        );
        expect(find.text('15 min'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a switch clears filters, private names and recent suggestions', (
    tester,
  ) async {
    final container = await mount(tester, 'en');
    final dao = container.read(databaseProvider).careLogDao;
    final first = await dao.ensureDefaultBaby();
    final twin = await dao.addBaby(name: 'Sam', isPreemie: false);
    await dao.insertLog(
      babyId: twin,
      type: 'solids',
      occurredAt: DateTime.now(),
      detailsJson: const CareLogDetails(
        meal: SolidMeal(food: 'Yogurt'),
      ).toJsonString(),
    );
    container.read(appRouterProvider).go(AppRoutes.logSolids);
    await tester.pumpAndSettle();
    await tap(tester, 'solids_foods');
    await tap(tester, 'solids_index_yogurt');
    expect(key('solids_food_filter'), findsOneWidget);
    await tap(tester, 'baby_switch');
    await tap(tester, 'baby_pick_$first');
    expect(find.textContaining('Yogurt'), findsNothing);
    expect(key('solids_food_filter'), findsNothing);
    await tap(tester, 'add_solids_log');
    expect(find.textContaining('Yogurt'), findsNothing);
    await tester.enterText(key('solids_food'), 'Pear');
    await tap(tester, 'save_solids_log');
    expect(
      (await dao.getTodayLogs(first)).single.detailsJson,
      contains('Pear'),
    );
    expect(
      (await dao.getTodayLogs(twin)).single.detailsJson,
      contains('Yogurt'),
    );
  });

  testWidgets('Today opens Romanian solids with large text on a narrow phone', (
    tester,
  ) async {
    final container = await mount(tester, 'ro');
    final dao = container.read(databaseProvider).careLogDao;
    final id = await dao.ensureDefaultBaby();
    await tester.scrollUntilVisible(
      key('today_add_solids'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tap(tester, 'today_add_solids');
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    await tester.enterText(key('solids_food'), 'Măr');
    await tap(tester, 'solids_more');
    await tap(tester, 'allergen_sulphites');
    await tap(tester, 'observation_noneNoticed');
    await tap(tester, 'save_solids_log');
    final meal = (await dao.getTodayLogs(id)).single;
    expect(CareLogDetails.fromJsonString(meal.detailsJson).meal!.allergens, {
      FoodAllergen.sulphites,
    });
    expect(tester.takeException(), isNull);
  });
}
