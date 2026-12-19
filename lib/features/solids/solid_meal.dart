import '../../l10n/generated/app_localizations.dart';

/// Stable codes travel between devices. The UI and CSV labels follow the locale.
/// Groups follow the 14 EU food allergen categories (see feature/features/SOLIDS.md).
enum FoodAllergen {
  milk,
  egg,
  peanut,
  nuts,
  cereals,
  soy,
  fish,
  sesame,
  crustaceans,
  molluscs,
  celery,
  mustard,
  lupin,
  sulphites;

  String label(AppL10n l) => switch (this) {
    milk => l.allergenMilk,
    egg => l.allergenEgg,
    peanut => l.allergenPeanut,
    nuts => l.allergenNuts,
    cereals => l.allergenCereals,
    soy => l.allergenSoy,
    fish => l.allergenFish,
    sesame => l.allergenSesame,
    crustaceans => l.allergenCrustaceans,
    molluscs => l.allergenMolluscs,
    celery => l.allergenCelery,
    mustard => l.allergenMustard,
    lupin => l.allergenLupin,
    sulphites => l.allergenSulphites,
  };
}

enum MealObservation {
  unrecorded,
  noneNoticed,
  possibleReaction;

  String label(AppL10n l) => switch (this) {
    unrecorded => l.solidsNone,
    noneNoticed => l.solidsNothing,
    possibleReaction => l.solidsPossible,
  };
}

/// An observation belongs to a meal, never to a particular ingredient.
class SolidMeal {
  const SolidMeal({
    required this.food,
    this.allergens = const {},
    this.observation = MealObservation.unrecorded,
  });

  static const maxFoodLength = 120;
  final String food;
  final Set<FoodAllergen> allergens;
  final MealObservation observation;

  static String foodKey(String food) =>
      food.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

  static SolidMeal? fromJson(Object? value) {
    if (value is! Map || value['food'] is! String) return null;
    final food = (value['food'] as String).trim();
    if (food.isEmpty) return null;
    final tags = value['allergens'];
    return SolidMeal(
      food: food,
      allergens: {
        if (tags is List)
          for (final tag in FoodAllergen.values)
            if (tags.contains(tag.name)) tag,
      },
      observation:
          MealObservation.values
              .where((o) => o.name == value['observation'])
              .firstOrNull ??
          MealObservation.unrecorded,
    );
  }

  /// Canonical order keeps CSV duplicate detection independent of tap order.
  Iterable<FoodAllergen> get orderedTags =>
      FoodAllergen.values.where(allergens.contains);

  Map<String, dynamic> toJson() => {
    'food': food,
    'allergens': orderedTags.map((tag) => tag.name).toList(),
    'observation': observation.name,
  };

  String summary(AppL10n l, {bool includeFood = true}) => [
    if (includeFood) food,
    if (observation != MealObservation.unrecorded) observation.label(l),
    if (allergens.isNotEmpty) orderedTags.map((tag) => tag.label(l)).join(', '),
  ].join(' · ');
}
