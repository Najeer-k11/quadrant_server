// ServerEngine.quadrant caches encoded response header lines. These check
// that what is sent is always what the response set, whatever was cached.
import 'dart:io';

import 'package:quadrant_server/quadrant_server.dart';
import 'package:test/test.dart';

void main() {
  late HttpClient client;
  late int port;
  var counter = 0;

  setUp(() async {
    counter = 0;
    final app = QuadrantServer(
      engine: ServerEngine.quadrant,
      routes: [
        Route.get(
          path: '/counter',
          handler: (req) async => Response(
              statusCode: 200, headers: {'x-n': '${counter++}'}, body: 'ok'),
        ),
        Route.get(
          path: '/pick/:v',
          handler: (req) async => Response(
              statusCode: 200,
              headers: {'x-pick': 'value-${req.params['v']}'},
              body: 'ok'),
        ),
        Route.get(
          path: '/upper',
          handler: (req) async => Response(
              statusCode: 200, headers: {'X-Case': 'upper'}, body: 'ok'),
        ),
        Route.get(
          path: '/lower',
          handler: (req) async => Response(
              statusCode: 200, headers: {'x-case': 'lower'}, body: 'ok'),
        ),
        Route.get(
          path: '/plain',
          handler: (req) async => Response.text('plain'),
        ),
        Route.get(
          path: '/bad',
          handler: (req) async => Response(
              statusCode: 200,
              headers: {'x-pick': 'value-1\r\nx-injected: yes'},
              body: 'ok'),
        ),
      ],
    );
    final server = await app.listen(port: 0, address: '127.0.0.1');
    port = server.port;
    client = HttpClient();
    addTearDown(() async {
      client.close(force: true);
      await app.close(force: true);
    });
  });

  Future<HttpClientResponse> get(String path) async {
    final request = await client.get('127.0.0.1', port, path);
    final response = await request.close();
    await response.drain<void>();
    return response;
  }

  test('a value that changes on every request is always sent as set', () async {
    for (var i = 0; i < 40; i++) {
      final response = await get('/counter');
      expect(response.headers.value('x-n'), '$i');
    }
  });

  test('values alternating between a few are each sent as set', () async {
    for (var i = 0; i < 30; i++) {
      final v = i % 3;
      final response = await get('/pick/$v');
      expect(response.headers.value('x-pick'), 'value-$v');
    }
  });

  test('more distinct values than are cached are still sent as set', () async {
    for (var round = 0; round < 2; round++) {
      for (var v = 0; v < 20; v++) {
        final response = await get('/pick/$v');
        expect(response.headers.value('x-pick'), 'value-$v');
      }
    }
  });

  test('a name in any case is sent once, in lower case, with its own value',
      () async {
    for (var i = 0; i < 5; i++) {
      final upper = await get('/upper');
      expect(upper.headers['x-case'], ['upper']);
      final lower = await get('/lower');
      expect(lower.headers['x-case'], ['lower']);
    }
  });

  test('a cached header does not appear on a response that did not set it',
      () async {
    for (var i = 0; i < 5; i++) {
      await get('/pick/1');
    }
    final response = await get('/plain');
    expect(response.headers.value('x-pick'), isNull);
  });

  test('an invalid value is refused even after a valid one was cached',
      () async {
    for (var i = 0; i < 3; i++) {
      final ok = await get('/pick/1');
      expect(ok.headers.value('x-pick'), 'value-1');
    }
    final response = await get('/bad');
    expect(response.statusCode, 500);
    expect(response.headers.value('x-injected'), isNull);
    expect(response.headers.value('x-pick'), isNull);
  });
}
