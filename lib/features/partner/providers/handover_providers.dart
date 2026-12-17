import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/datetime/calendar_day.dart';
import '../../../services/api/api_exception.dart';
import '../../../services/api/family_models.dart';
import '../../../services/auth/auth_providers.dart';
import '../../../services/database/database_provider.dart';
import '../../../services/sync/sync_providers.dart';
import '../../baby/providers/baby_profile_providers.dart';
import '../../logs/providers/logs_providers.dart';
import '../../settings/widgets/partner_section.dart';
import '../../today/models/care_log_entry.dart';
import '../../today/providers/today_log_provider.dart';
import '../models/partner_handover.dart';

class HandoverAccess {
  const HandoverAccess(this.key, this.partners, {this.cached = false});

  final String key;
  final Set<String> partners;
  final bool cached;
}

/// Cache only membership IDs for this account and baby. A confirmed solo
/// family or access denial supersedes a previously cached pairing.
final _accessProvider = FutureProvider.autoDispose
    .family<HandoverAccess?, ({String user, String baby})>((
      ref,
      account,
    ) async {
      final (:user, :baby) = account;
      final storage = ref.watch(secureStorageProvider);
      final scope = 'handover.$user.$baby';
      final linkKey = '$scope.link';
      var disposed = false;
      ref.onDispose(() => disposed = true);
      FamilyInfo? family;
      try {
        family = await ref.watch(familyInfoProvider.future);
      } catch (error) {
        final denied =
            error is ApiException && [401, 403, 404].contains(error.statusCode);
        if (!denied && !disposed) {
          return _cachedAccess(storage, scope, user);
        }
      }
      if (disposed) return null;
      final members = family?.members.map((m) => m.id).toSet() ?? <String>{};
      final linked = members.remove(user) && members.isNotEmpty;
      try {
        if (linked) {
          await storage.write(
            key: linkKey,
            value: jsonEncode([family!.id, ...members]),
          );
        } else {
          await storage.delete(key: linkKey);
        }
      } catch (_) {
        // A verified online family can still review its logs without a cache.
      }
      return linked ? HandoverAccess('$scope.${family!.id}', members) : null;
    });

Future<HandoverAccess?> _cachedAccess(
  FlutterSecureStorage storage,
  String scope,
  String user,
) async {
  try {
    final raw = await storage.read(key: '$scope.link');
    if (raw == null) return null;
    if (jsonDecode(raw) case [String familyId, ...final ids]) {
      final partners = ids.whereType<String>().toSet()..remove(user);
      if (partners.isNotEmpty) {
        return HandoverAccess('$scope.$familyId', partners, cached: true);
      }
    }
  } catch (_) {
    // No usable offline pairing.
  }
  return null;
}

final _readStateProvider = FutureProvider.autoDispose
    .family<HandoverReadState, String>((ref, key) async {
      try {
        final raw = await ref.watch(secureStorageProvider).read(key: key);
        return HandoverReadState.decode(raw);
      } catch (_) {
        // If a read fails, show the updates again rather than hiding them.
        return const HandoverReadState();
      }
    });

final _recentCareProvider = StreamProvider.autoDispose
    .family<List<CareLogEntry>, String>((ref, babyId) {
      final db = ref.watch(databaseProvider);
      final day = ref.watch(currentCalendarDayProvider);
      // A wider SQL range lets the rolling 24-hour window move across a DST
      // change and keeps future-dated logs hidden until the clock reaches them.
      return db.careLogDao
          .watchLogsInRange(
            babyId: babyId,
            start: day.subtract(PartnerHandover.window),
            end: DateTime(day.year, day.month, day.day + 1),
          )
          .map(mapCareEvents);
    });

class HandoverData {
  const HandoverData(this.access, this.entries, this.previous);

  final HandoverAccess access;
  final List<CareLogEntry> entries;
  final HandoverReadState previous;

  PartnerHandover at(DateTime now) => PartnerHandover.build(
    entries: entries,
    partnerIds: access.partners,
    previous: previous,
    now: now,
  );
}

final handoverProvider = Provider.autoDispose<HandoverData?>((ref) {
  final user = ref.watch(
    authSessionProvider.select((s) => s.valueOrNull?.user.id),
  );
  if (user == null) return null;
  final baby = ref.watch(activeBabyProvider.select((s) => s.valueOrNull?.id));
  if (baby == null) return null;
  ref.listen(lastSyncResultProvider, (_, result) {
    if (result == null || !result.ok) return;
    final family = ref.read(familyInfoProvider);
    if (!family.isLoading &&
        (family.hasError ||
            (result.pulled > 0 &&
                (family.valueOrNull?.members.length ?? 0) < 2))) {
      ref.invalidate(familyInfoProvider);
    }
  });
  // Keep the summary visible during a refresh only for the same account
  // and baby. A change of identity starts without a previous value.
  final access = ref
      .watch(_accessProvider((user: user, baby: baby)))
      .valueOrNull;
  if (access == null) return null;
  final read = ref.watch(_readStateProvider(access.key)).valueOrNull;
  final recent = ref.watch(_recentCareProvider(baby)).valueOrNull;
  if (read == null || recent == null) return null;

  // Active nursing is deliberately excluded from the history query. A long
  // sleep may predate the range. Merge both by ID in PartnerHandover.build.
  return HandoverData(access, [
    ...recent,
    ?ref.watch(openSleepProvider).valueOrNull,
    ?ref.watch(openNursingProvider).valueOrNull,
  ], read);
});

Future<void> markHandoverRead(
  WidgetRef ref,
  HandoverAccess access,
  HandoverReadState reviewed,
) async {
  final storage = ref.read(secureStorageProvider);
  await storage.write(key: access.key, value: reviewed.encode());
  if (ref.context.mounted) ref.invalidate(_readStateProvider(access.key));
}
