import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_exception.dart';
import '../api/family_models.dart';
import '../auth/auth_providers.dart';

final familyInfoProvider = FutureProvider<FamilyInfo?>((ref) async {
  final session = ref.watch(authSessionProvider).valueOrNull;
  if (session == null) return null;

  try {
    return await ref.read(apiClientProvider).getFamily(session.token);
  } on ApiException catch (e) {
    if (e.statusCode == 404) return null;
    rethrow;
  }
});

/// Only a verified, current pairing enables the faster foreground checks.
/// A cached offline handover is still useful for display.
final linkedFamilyIdProvider = Provider<String?>((ref) {
  final userId = ref.watch(authSessionProvider).valueOrNull?.user.id;
  if (userId == null) return null;
  final family = ref.watch(familyInfoProvider);
  if (family.hasError || family.isLoading) return null;
  final value = family.valueOrNull;
  if (value == null ||
      !value.members.any((m) => m.id == userId) ||
      !value.members.any((m) => m.id != userId)) {
    return null;
  }
  return value.id;
});
