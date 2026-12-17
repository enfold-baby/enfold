import 'dart:convert';

import 'package:enfold/services/api/enfold_api_client.dart';
import 'package:enfold/services/auth/auth_repository.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const key = 'enfold_access_token';
  const profileKey = 'enfold_session_profile';
  const storage = FlutterSecureStorage();
  const user = {'id': 'user-1', 'email': 'parent@example.com'};
  const token = 'session_example';
  final sessionBody = jsonEncode({'access_token': token, 'user': user});

  AuthRepository repository(MockClientHandler handler) => AuthRepository(
    api: EnfoldApiClient(
      httpClient: MockClient(handler),
      baseUrl: 'https://example.com',
    ),
    storage: storage,
  );

  test('upgrades the token saved by an older app', () async {
    FlutterSecureStorage.setMockInitialValues({key: 'legacy-token'});
    final repo = repository((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/v1/auth/session');
      expect(request.headers['Authorization'], 'Bearer legacy-token');
      return http.Response(sessionBody, 200);
    });

    final session = await repo.loadSession();
    expect(session?.token, token);
    expect(session?.user.email, user['email']);
    expect(await storage.read(key: key), token);
  });

  test(
    'keeps the cached session through a network failure and a server outage',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final login = repository(
        (request) async => http.Response(sessionBody, 200),
      );
      await login.verifyMagicCode(email: 'parent@example.com', code: '123456');
      final saved = await storage.read(key: profileKey);

      final offline = repository(
        (_) async => throw http.ClientException('Offline'),
      );
      expect((await offline.loadSession())?.token, token);
      final unavailable = repository(
        (_) async => http.Response('Unavailable', 503),
      );
      expect((await unavailable.loadSession())?.user.id, user['id']);
      expect(await storage.read(key: key), token);
      expect(await storage.read(key: profileKey), saved);

      final expired = repository((_) async => http.Response('Expired', 401));
      expect(await expired.loadSession(), isNull);
      expect(await storage.read(key: key), isNull);
      expect(await storage.read(key: profileKey), isNull);
    },
  );

  test(
    'removes the local session and revokes it on the server at sign-out',
    () async {
      FlutterSecureStorage.setMockInitialValues({key: token});
      final repo = repository((request) async {
        expect(request.method, 'DELETE');
        expect(request.url.path, '/v1/auth/session');
        expect(request.headers['Authorization'], 'Bearer $token');
        return http.Response('', 204);
      });

      await repo.signOut(token);
      expect(await storage.read(key: key), isNull);
    },
  );
}
