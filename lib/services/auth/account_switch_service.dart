import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';
import '../database/database_provider.dart';

/// How to treat on-device data when signing into a different account.
enum AccountSwitchChoice {
  /// Keep local logs and upload them under the new account.
  uploadLocal,

  /// Wipe local care data and pull this account's history from the server.
  startFresh,
}

/// Local data isolation helpers for multi-account use on one install.
class AccountSwitchService {
  AccountSwitchService(this._db);

  final AppDatabase _db;

  Future<String?> lastSignedInUserId() {
    return _db.settingsDao.lastSignedInUserId();
  }

  Future<void> setLastSignedInUserId(String? userId) {
    return _db.settingsDao.setLastSignedInUserId(userId);
  }

  /// True when [incomingUserId] differs from the last account on this device.
  Future<bool> isAccountSwitch(String incomingUserId) async {
    final last = await lastSignedInUserId();
    return last != null && last != incomingUserId;
  }

  /// Clear care logs, routines, growth, milestones, pregnancy; unlink server child.
  Future<void> clearLocalCareData({bool clearPregnancy = true}) async {
    await _db.transaction(() async {
      await _db.delete(_db.careEvents).go();
      await _db.delete(_db.medicationRoutines).go();
      await _db.delete(_db.growthMeasurements).go();
      await _db.delete(_db.milestoneAchievements).go();
      if (clearPregnancy) {
        await _db.delete(_db.pregnancyAppointments).go();
        await _db.delete(_db.pregnancyProfiles).go();
      }
      final profiles = await _db.careLogDao.profiles();
      if (profiles.isNotEmpty) {
        final id = profiles.first.id;
        await (_db.delete(_db.babies)..where((b) => b.id.equals(id).not())).go();
        await _db.update(_db.babies).write(
          const BabiesCompanion(
            name: Value('Baby'), birthDate: Value(null), isPreemie: Value(false),
            isAdditional: Value(false), profilePending: Value(false), serverChildId: Value(null),
          ),
        );
        await _db.careLogDao.selectBaby(id);
      }
    });
  }

  /// Keep local rows but drop server child mapping for re-link under new account.
  Future<void> unlinkServerChild() {
    return _db.careLogDao.unlinkServerChild();
  }

  /// Apply the user's choice after signing into a different account.
  Future<void> applySwitchChoice(AccountSwitchChoice choice) async {
    switch (choice) {
      case AccountSwitchChoice.uploadLocal:
        await unlinkServerChild();
      case AccountSwitchChoice.startFresh:
        await clearLocalCareData();
    }
  }
}

final accountSwitchServiceProvider = Provider<AccountSwitchService>((ref) {
  return AccountSwitchService(ref.watch(databaseProvider));
});
