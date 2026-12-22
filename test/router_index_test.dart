// The router indexes routes by method and first segment. It must still pick
// exactly the route a plain scan in registration order would.
import 'dart:math';

import 'package:quadrant_server/quadrant_server.dart';
import 'package:quadrant_server/src/routing/router.dart';
import 'package:test/test.dart';

Future<Response> _handler(Request req) async => Response.text('');

void main() {
  test('picks the same route as a linear scan', () {
    final random = Random(7);
    const words = ['a', 'b', 'users', 'me', ':id', ':x', '*'];
    const methods = ['GET', 'POST', 'HEAD'];

    for (var table = 0; table < 300; table++) {
      final routes = <Route>[
        for (var r = 0; r < 1 + random.nextInt(12); r++)
          _route(methods[random.nextInt(methods.length)],
              _randomPattern(random, words)),
      ];
      final router = Router(routes);

      for (var p = 0; p < 40; p++) {
        // Sometimes with a trailing slash, which the exact-path lookup
        // leaves to the segment matcher.
        final path = '/${[
          for (var s = 0; s < random.nextInt(4); s++)
            ['a', 'b', 'users', 'me', '42'][random.nextInt(5)]
        ].join('/')}${random.nextInt(4) == 0 ? '/' : ''}';
        final method = methods[random.nextInt(methods.length)];
        final expected = _linearMatch(routes, method, path);
        final actual = router.match(method, path);
        final reason =
            '$method $path in ${routes.map((r) => '${r.method} ${r.path}')}';
        if (expected == null) {
          expect(actual, isNot(isA<Matched>()), reason: reason);
        } else {
          expect(actual, isA<Matched>(), reason: reason);
          expect(identical((actual as Matched).route, expected), isTrue,
              reason: reason);
        }
      }
    }
  });

  group('exact-path lookup', () {
    Route? matched(Router router, String method, String path) =>
        switch (router.match(method, path)) {
          Matched(:final route) => route,
          _ => null,
        };

    test('an earlier param route still wins over a later fixed one', () {
      final param = _route('GET', '/users/:id');
      final fixed = _route('GET', '/users/me');
      final router = Router([param, fixed]);
      expect(identical(matched(router, 'GET', '/users/me'), param), isTrue);
      final result = router.match('GET', '/users/me') as Matched;
      expect(result.params, {'id': 'me'});
    });

    test('an earlier wildcard route still wins over a later fixed one', () {
      final wildcard = _route('GET', '/files/*');
      final fixed = _route('GET', '/files/readme');
      final router = Router([wildcard, fixed]);
      expect(
          identical(matched(router, 'GET', '/files/readme'), wildcard), isTrue);
    });

    test('a fixed route registered first wins, with no params', () {
      final fixed = _route('GET', '/users/me');
      final param = _route('GET', '/users/:id');
      final router = Router([fixed, param]);
      expect(identical(matched(router, 'GET', '/users/me'), fixed), isTrue);
      expect((router.match('GET', '/users/me') as Matched).params, isEmpty);
    });

    test('of two identical routes the first wins', () {
      final first = _route('GET', '/a');
      final second = _route('GET', '/a');
      final router = Router([first, second]);
      expect(identical(matched(router, 'GET', '/a'), first), isTrue);
    });

    test('other spellings of the path still match', () {
      final fixed = _route('GET', '/users/me/');
      final root = _route('GET', '/');
      final router = Router([fixed, root]);
      for (final path in ['/users/me', '/users/me/', '//users//me']) {
        expect(identical(matched(router, 'GET', path), fixed), isTrue,
            reason: path);
      }
      expect(identical(matched(router, 'GET', '/'), root), isTrue);
    });

    test('method case, HEAD fallback and 405 are unchanged', () {
      final get = _route('GET', '/a');
      final router = Router([get]);
      expect(identical(matched(router, 'get', '/a'), get), isTrue);
      expect(identical(matched(router, 'HEAD', '/a'), get), isTrue);
      expect(router.match('POST', '/a'), isA<MethodNotAllowed>());
      expect(router.match('GET', '/b'), isA<NotFound>());
    });

    test('upgrade requests only match WebSocket routes', () {
      final router = Router([_route('GET', '/ws')]);
      expect(
          router.match('GET', '/ws', isUpgradeRequest: true), isA<NotFound>());
    });
  });
}

Route _route(String method, String path) => switch (method) {
      'GET' => Route.get(path: path, handler: _handler),
      'POST' => Route.post(path: path, handler: _handler),
      _ => Route(method: method, path: path, handler: _handler),
    };

String _randomPattern(Random random, List<String> words) {
  final length = random.nextInt(4);
  final segments = <String>[];
  for (var i = 0; i < length; i++) {
    final word = words[random.nextInt(words.length)];
    segments.add(word);
    if (word == '*') break; // Only last.
  }
  return '/${segments.join('/')}';
}

/// The reference: every route in order, HEAD falling back to GET.
Route? _linearMatch(List<Route> routes, String method, String path) {
  final segments = path.split('/').where((s) => s.isNotEmpty).toList();
  for (final m in method == 'HEAD' ? ['HEAD', 'GET'] : [method]) {
    for (final route in routes) {
      if (route.method != m) continue;
      final pattern = route.path.split('/').where((s) => s.isNotEmpty).toList();
      final wildcard = pattern.isNotEmpty && pattern.last == '*';
      final fixed = wildcard ? pattern.length - 1 : pattern.length;
      if (wildcard ? segments.length < fixed : segments.length != fixed) {
        continue;
      }
      var ok = true;
      for (var i = 0; i < fixed; i++) {
        if (!pattern[i].startsWith(':') && pattern[i] != segments[i]) {
          ok = false;
        }
      }
      if (ok) return route;
    }
  }
  return null;
}
