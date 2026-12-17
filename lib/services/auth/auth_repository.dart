import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../api/api_exception.dart';
import '../api/enfold_api_client.dart';
import 'auth_session.dart';

const _tokenKey = 'enfold_access_token';
const _profileKey = 'enfold_session_profile';
const _sessionTimeout = Duration(seconds: 8);

class AuthRepository {
  AuthRepository({required EnfoldApiClient api, FlutterSecureStorage? storage})
    : _api = api,
      _storage = storage ?? const FlutterSecureStorage();

  final EnfoldApiClient _api;
  final FlutterSecureStorage _storage;

  Future<AuthSession?> loadSession() async {
    final token = await _storage.read(key: _tokenKey);
    if (token == null || token.isEmpty) return null;
    final saved = await _storage.read(key: _profileKey);
    AuthSession? cached;
    if (saved != null) {
      final data = jsonDecode(saved) as Map<String, dynamic>;
      if (data['token'] == token) {
        cached = AuthSession(
          token: token,
          user: AuthUser.fromJson(data['user'] as Map<String, dynamic>),
        );
      }
    }
    try {
      final restored = await _api
          .restoreSession(token)
          .timeout(_sessionTimeout);
      final session = AuthSession(token: restored.token, user: restored.user);
      if (session.token != token) {
        await _storage.write(key: _tokenKey, value: session.token);
      }
      final updated = _encodeSession(session);
      if (updated != saved) {
        await _storage.write(key: _profileKey, value: updated);
      }
      return session;
    } on ApiException catch (error) {
      if (error.statusCode == 401) {
        await _clearSession();
        return null;
      }
      if (cached != null) return cached;
      rethrow;
    } on http.ClientException {
      if (cached != null) return cached;
      rethrow;
    } on TimeoutException {
      if (cached != null) return cached;
      rethrow;
    }
  }

  Future<String?> requestMagicCode(String email) async {
    final response = await _api.requestMagicCode(email.trim());
    return response['dev_code'] as String?;
  }

  Future<AuthSession> verifyMagicCode({
    required String email,
    required String code,
  }) async {
    final result = await _api.signInWithMagicCode(
      email: email.trim(),
      code: code.trim(),
    );
    final token = result.token;
    await _storage.write(key: _tokenKey, value: token);
    final session = AuthSession(
      token: token,
      user: result.user ?? await _api.getMe(token),
    );
    await _storage.write(key: _profileKey, value: _encodeSession(session));
    return session;
  }

  Future<void> signOut(String? token) async {
    await _clearSession();
    if (token == null) return;
    try {
      await _api.revokeSession(token).timeout(_sessionTimeout);
    } on ApiException {
      // Sign out on this phone even if the server is unavailable.
    } on http.ClientException {
      // The server will expire an unreachable session after inactivity.
    } on TimeoutException {
      // The request may still complete after the local sign-out.
    }
  }

  Future<void> deleteAccount(String token) async {
    await _api.deleteAccount(token: token);
    await _clearSession();
  }

  Future<AuthSession> updateDisplayName({
    required String token,
    required String displayName,
  }) async {
    final user = await _api.updateMe(token: token, displayName: displayName);
    final session = AuthSession(token: token, user: user);
    await _storage.write(key: _profileKey, value: _encodeSession(session));
    return session;
  }

  String _encodeSession(AuthSession session) =>
      jsonEncode({'token': session.token, 'user': session.user.toJson()});

  Future<void> _clearSession() async {
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _profileKey);
  }
}
