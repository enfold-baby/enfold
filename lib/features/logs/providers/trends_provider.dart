import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../baby/providers/active_baby_provider.dart';
import '../../../core/datetime/calendar_day.dart';
import '../../../services/database/database_provider.dart';
import '../../today/models/care_log_entry.dart';
import '../models/care_trends.dart';
import 'logs_providers.dart';

final trendsStartProvider = Provider.autoDispose<DateTime>((ref) {
  return CareTrends.startDate(
    ref.watch(currentCalendarDayProvider),
    CareTrends.maxDays,
  );
});

/// Independent of the list's filters, pagination and custom date range.
final trendEntriesProvider = StreamProvider.autoDispose<List<CareLogEntry>>((
  ref,
) {
  final start = ref.watch(trendsStartProvider);
  final dao = ref.watch(databaseProvider).careLogDao;
  return Stream.fromFuture(ref.watch(activeBabyIdProvider.future)).asyncExpand(
    (babyId) => dao.watchTrendLogs(babyId, start).map(mapCareEvents),
  );
});

// Selecting a bar should not repeat interval merging or read the database.
final careTrendsProvider = Provider.autoDispose.family<CareTrends, int>((
  ref,
  count,
) {
  final entries = ref.watch(trendEntriesProvider).valueOrNull ?? const [];
  final now = DateTime.now();
  if (entries.any(
    (row) => row.details.sleepInProgress == true || row.loggedAt.isAfter(now),
  )) {
    final timer = Timer(const Duration(minutes: 1), ref.invalidateSelf);
    ref.onDispose(timer.cancel);
  }
  return CareTrends.calculate(entries, count: count, now: now);
});
