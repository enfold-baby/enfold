import 'package:intl/intl.dart';

import '../../../core/units/volume_units.dart';
import 'care_log_details.dart';

enum BottleMilk {
  formula,
  expressed;

  CareLogDetails details(int? ml) => CareLogDetails(
    feedMode: this == formula ? 'formula' : 'breast',
    breastDelivery: this == expressed ? 'pumped' : null,
    bottleMl: ml,
  );

  static BottleMilk fromBottle(CareLogDetails details) =>
      details.feedMode == 'breast' ? expressed : formula;
}

/// History is newest first, scoped to this baby. Deriving shortcuts from the
/// actual records keeps them in step with Undo, edits and partner sync.
class BottleHistory {
  const BottleHistory(this.recent);

  final List<CareLogDetails> recent;

  BottleMilk get initialMilk =>
      recent.isEmpty ? BottleMilk.formula : BottleMilk.fromBottle(recent.first);

  /// Keep exact stored ml when repeating a rounded fl oz label. Show the
  /// last amount first, then frequent amounts, breaking ties by recency.
  List<int> suggestions(BottleMilk milk, {required bool imperial}) {
    final counts = <int, int>{};
    for (final entry in recent) {
      final ml = entry.bottleMl;
      if (BottleMilk.fromBottle(entry) == milk && ml != null && ml > 0) {
        counts[ml] = (counts[ml] ?? 0) + 1;
      }
    }
    final amounts = counts.keys.toList();
    final rank = amounts.asMap().map((i, ml) => MapEntry(ml, i));
    amounts.sort((a, b) {
      final frequency = counts[b]!.compareTo(counts[a]!);
      return frequency != 0 ? frequency : rank[a]!.compareTo(rank[b]!);
    });
    final options = [
      if (counts.isNotEmpty) counts.keys.first,
      ...amounts,
      if (imperial)
        for (final oz in [2, 3, 4, 5]) VolumeUnits.mlFromFlOz(oz)
      else ...[60, 90, 120, 150],
    ];
    final labels = <String>{};
    return options
        .where(
          (ml) =>
              labels.add(VolumeUnits.formatBottleMl(ml, useImperial: imperial)),
        )
        .take(4)
        .toList();
  }
}

String bottleAmountLabel(
  int ml, {
  required bool imperial,
  required String locale,
}) {
  if (!imperial) return '$ml ml';
  final value = VolumeUnits.flOzFromMl(ml);
  return '${NumberFormat(value < 0.1 ? '0.##' : '0.#', locale).format(value)} fl oz';
}

/// Whole ml or decimal US fluid ounces. Reject signs, exponent notation
/// and values that would round to zero in the stored unit.
int? parseBottleAmount(String input, {required bool imperial}) {
  final text = input.trim();
  if (!imperial) {
    if (!RegExp(r'^\d+$').hasMatch(text)) return null;
    final value = int.tryParse(text);
    return value != null && value > 0 ? value : null;
  }
  if (!RegExp(r'^(?:\d+|\d*[.,]\d+)$').hasMatch(text)) return null;
  final oz = double.tryParse(text.replaceAll(',', '.'));
  if (oz == null || oz * VolumeUnits.mlPerFlOz >= 0x7fffffffffffffff) {
    return null;
  }
  final ml = VolumeUnits.mlFromFlOz(oz);
  return ml > 0 ? ml : null;
}
