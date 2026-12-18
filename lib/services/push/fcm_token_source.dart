/// Abstraction over FCM token retrieval.
abstract class FcmTokenSource {
  const FcmTokenSource();

  Future<String?> getToken();

  /// A hint to re-read the authenticated family log, never a source of care data.
  Stream<void> partnerActivity() => const Stream.empty();
}

/// Used in tests, and as a fallback if Firebase native config is missing.
class NoOpFcmTokenSource extends FcmTokenSource {
  const NoOpFcmTokenSource();

  @override
  Future<String?> getToken() async => null;
}