import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../services/database/database_provider.dart';

/// Reconnect every child-scoped history when switching babies. A profile
/// edit alone should never restart a timer or reload the history.
final activeBabyIdProvider = StreamProvider<String>((ref) {
  return ref.watch(databaseProvider).careLogDao.watchSelectedBaby()
      .map((baby) => baby.id).distinct();
});
