import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../services/database/app_database.dart';
import '../../../services/database/database_provider.dart';
import '../../../services/sync/sync_providers.dart';

final activeBabyProvider = StreamProvider<Baby>(
  (ref) => ref.watch(databaseProvider).careLogDao.watchSelectedBaby(),
);

final babiesProvider = StreamProvider<List<Baby>>(
  (ref) => ref.watch(databaseProvider).careLogDao.watchProfiles(),
);

final babyProfileActionsProvider = Provider<BabyProfileActions>((ref) {
  return BabyProfileActions(ref);
});

class BabyProfileActions {
  BabyProfileActions(this._ref);

  final Ref _ref;

  Future<void> select(String id) =>
      _ref.read(databaseProvider).careLogDao.selectBaby(id);

  Future<String> add({
    required String name,
    DateTime? birthDate,
    required bool isPreemie,
  }) async {
    final id = await _ref
        .read(databaseProvider)
        .careLogDao
        .addBaby(name: name, birthDate: birthDate, isPreemie: isPreemie);
    unawaited(_ref.read(syncActionsProvider).syncIfSignedIn());
    return id;
  }

  Future<void> updateProfile({
    String? profileId,
    required String name,
    DateTime? birthDate,
    required bool isPreemie,
  }) async {
    final db = _ref.read(databaseProvider);
    final babyId = profileId ?? await db.careLogDao.ensureDefaultBaby();
    await db.careLogDao.updateBabyProfile(
      babyId: babyId,
      name: name.trim().isEmpty ? 'Baby' : name.trim(),
      birthDate: birthDate,
      isPreemie: isPreemie,
    );
    if (profileId != null) {
      unawaited(_ref.read(syncActionsProvider).syncIfSignedIn());
    }
  }
}
