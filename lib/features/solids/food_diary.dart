import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/database/database_provider.dart';
import '../logs/providers/logs_providers.dart';
import '../today/models/care_log_entry.dart';
import 'solid_meal.dart';

final foodDiaryProvider = StreamProvider.autoDispose.family<FoodDiary, String>(
  (ref, babyId) => ref
      .watch(databaseProvider)
      .careLogDao
      .watchSolidMeals(babyId)
      .map((rows) => FoodDiary(mapCareEvents(rows))),
);

/// Rebuild the index from active records so an edit, restore or partner
/// correction also changes the first and last dates. No second source of truth.
class FoodDiary {
  FoodDiary(List<CareLogEntry> entries) {
    for (final entry in entries) {
      final meal = entry.details.meal;
      if (meal == null || entry.deletedAt != null) continue;
      meals.add(entry);
      final key = SolidMeal.foodKey(meal.food);
      (foods[key] ??= MealHistory()).add(entry);
      for (final tag in meal.allergens) {
        (allergens[tag] ??= MealHistory()).add(entry);
      }
    }
  }

  /// The DAO yields newest first, including its tie breaker for same-second meals.
  final meals = <CareLogEntry>[];
  final foods = <String, MealHistory>{};
  final allergens = <FoodAllergen, MealHistory>{};

  // Accept a Romanian search typed without diacritics. Keep original
  // spellings in both the diary and the per-food index.
  static String _searchKey(String value) => value
      .replaceAll(RegExp('[ăâ]'), 'a')
      .replaceAll('î', 'i')
      .replaceAll(RegExp('[șş]'), 's')
      .replaceAll(RegExp('[țţ]'), 't');

  List<CareLogEntry> filter({
    String search = '',
    String? food,
    FoodAllergen? allergen,
    bool reactions = false,
  }) {
    final query = _searchKey(SolidMeal.foodKey(search));
    if (query.isEmpty && food == null && allergen == null && !reactions) {
      return meals;
    }
    return meals.where((entry) {
      final meal = entry.details.meal!;
      if (reactions && meal.observation != MealObservation.possibleReaction) {
        return false;
      }
      if (allergen != null && !meal.allergens.contains(allergen)) return false;
      final key = SolidMeal.foodKey(meal.food);
      return (food == null || key == food) &&
          (query.isEmpty || _searchKey(key).contains(query));
    }).toList();
  }
}

class MealHistory {
  late CareLogEntry first;
  late CareLogEntry last;
  int count = 0;

  void add(CareLogEntry entry) {
    if (count == 0 || entry.loggedAt.isBefore(first.loggedAt)) first = entry;
    if (count == 0 || entry.loggedAt.isAfter(last.loggedAt)) last = entry;
    count++;
  }

  String get food => last.details.meal!.food;
}
