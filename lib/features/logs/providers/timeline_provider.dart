import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../baby/providers/active_baby_provider.dart';
import '../../../core/datetime/calendar_day.dart';
import '../../../services/database/database_provider.dart';
import '../../today/models/care_log_entry.dart';
import 'logs_providers.dart';

final timelineEntriesProvider = StreamProvider.autoDispose
    .family<List<CareLogEntry>, DateTime>((ref, day) {
      final dao = ref.watch(databaseProvider).careLogDao;
      return Stream.fromFuture(ref.watch(activeBabyIdProvider.future)).asyncExpand(
        (baby) => dao
            .watchTimelineLogs(baby, day, calendarDayEnd(day))
            .map(mapCareEvents),
      );
    });
