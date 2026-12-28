import 'dart:async';
import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:masterskaya/api.dart';
import 'package:masterskaya/demo.dart';

const origin = 'https://shop.example/';
http.Response tokens(String access) => http.Response(
  jsonEncode({'accessToken': access, 'refreshToken': 'refresh-$access'}),
  200,
);
Future<RealApi> login([void Function()? expired]) =>
    RealApi.login(origin, 'test-password', '012345', expired ?? () {});
void scenario(
  String name,
  Future<http.Response> Function(http.Request) handler,
  Future<void> Function() body,
) {
  test(name, () => http.runWithClient(body, () => MockClient(handler)));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  scenario(
    'unsafe origins rejected before credentials leave device',
    (r) async => fail('unexpected request'),
    () async {
      for (final bad in [
        'http://shop.example',
        'https://user@host',
        'https://host/api',
        'https://host?query',
        'https://host#x',
        'https://',
        'https://host:70000',
      ]) {
        await expectLater(
          RealApi.login(bad, 'p', '123456', () {}),
          throwsA(isA<ApiError>()),
        );
      }
    },
  );
  scenario(
    'owner login, demo isolation and logout',
    (r) async {
      expect(r.followRedirects, isFalse);
      if (r.url.path.endsWith('/login')) {
        expect(r.url.toString(), 'https://shop.example/api/v1/auth/login');
        expect(jsonDecode(r.body), {
          'userName': 'owner',
          'password': 'test-password',
          'code': '012345',
        });
        return tokens('first');
      }
      expect(r.url.path, '/api/v1/auth/logout');
      expect(r.headers['Authorization'], 'Bearer first');
      return http.Response('', 204);
    },
    () async {
      final api = await login();
      final before = await const FlutterSecureStorage().readAll();
      expect(
        before.values.single,
        jsonEncode({
          'origin': 'https://shop.example',
          'refreshToken': 'refresh-first',
        }),
      );
      final demo = DemoApi();
      await demo.get('products');
      await demo.logout();
      expect(await const FlutterSecureStorage().readAll(), before);
      await api.logout();
      expect(await RealApi.restore(() {}), isNull);
    },
  );
  var refreshes = 0;
  scenario(
    'parallel 401s share refresh and preserve query',
    (r) async {
      if (r.url.path.endsWith('/login')) return tokens('old');
      if (r.url.path.endsWith('/refresh')) {
        refreshes++;
        expect(jsonDecode(r.body), {'refreshToken': 'refresh-old'});
        return tokens('new');
      }
      if (r.headers['Authorization'] == 'Bearer old')
        return http.Response('', 401);
      expect(r.headers['Authorization'], 'Bearer new');
      expect(r.url.queryParameters['pool'], '1');
      final page = r.url.queryParameters['page'];
      expect(r.url.queryParameters['size'], '100');
      return http.Response('{"items":[{"id":$page}],"total":2}', 200);
    },
    () async {
      final api = await login();
      final lists = await Future.wait([
        api.all('orders?pool=1'),
        api.all('orders?pool=1'),
      ]);
      expect(lists.first.map((e) => e['id']), [1, 2]);
      expect(refreshes, 1);
    },
  );
  scenario(
    'expired restored session cleared once',
    (r) async =>
        r.url.path.endsWith('/login') ? tokens('old') : http.Response('', 401),
    () async {
      await login();
      var expired = 0;
      final restored = (await RealApi.restore(() => expired++))!;
      await expectLater(restored.get('orders'), throwsA(isA<ApiError>()));
      expect(expired, 1);
      expect(await RealApi.restore(() {}), isNull);
    },
  );
  var writes = 0;
  scenario(
    'timeout does not replay approval or clear session',
    (r) async {
      if (r.url.path.endsWith('/login')) return tokens('old');
      writes++;
      throw TimeoutException('hidden');
    },
    () async {
      final api = await login();
      await expectLater(
        api.post('orders/5/approve'),
        throwsA(
          predicate((e) => e is ApiError && e.toString().contains('Обновите')),
        ),
      );
      expect(writes, 1);
      expect(await RealApi.restore(() {}), isNotNull);
    },
  );
  scenario(
    'show server rule detail',
    (r) async => r.url.path.endsWith('/login')
        ? tokens('old')
        : http.Response.bytes(utf8.encode('{"detail":"Нет места"}'), 409),
    () async {
      final api = await login();
      await expectLater(
        api.put('orders/5', {}),
        throwsA(predicate((e) => e.toString() == 'Нет места')),
      );
    },
  );
  scenario(
    'offline logout clears storage and stops future requests',
    (r) async {
      if (r.url.path.endsWith('/login')) return tokens('old');
      if (r.url.path.endsWith('/logout')) throw http.ClientException('offline');
      fail('request after logout');
    },
    () async {
      final api = await login();
      await expectLater(api.logout(), throwsA(isA<ApiError>()));
      expect(await RealApi.restore(() {}), isNull);
      await expectLater(api.get('orders'), throwsA(isA<ApiError>()));
    },
  );

  final retried = Completer<void>();
  final finish = Completer<void>();
  scenario(
    'response to retry arriving after logout is discarded',
    (r) async {
      if (r.url.path.endsWith('/login')) return tokens('old');
      if (r.url.path.endsWith('/refresh')) return tokens('new');
      if (r.url.path.endsWith('/logout')) return http.Response('', 204);
      if (r.headers['Authorization'] == 'Bearer old')
        return http.Response('', 401);
      retried.complete();
      await finish.future;
      return http.Response('{}', 200);
    },
    () async {
      final api = await login();
      final pending = api.get('orders');
      await retried.future;
      await api.logout();
      finish.complete();
      await expectLater(pending, throwsA(isA<ApiError>()));
    },
  );
}
