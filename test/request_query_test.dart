// Request.query is built by splitQuery, which must give exactly what
// Uri.splitQueryString gives, with malformed UTF-8 allowed.
import 'dart:convert';
import 'dart:math';

import 'package:quadrant_server/src/core/request.dart';
import 'package:test/test.dart';

const _lenient = Utf8Codec(allowMalformed: true);

/// The map, or the type of what was thrown.
Object _outcome(Map<String, String> Function() split) {
  try {
    return split();
  } catch (error) {
    return error.runtimeType;
  }
}

void _expectSame(String query) {
  expect(
    _outcome(() => splitQuery(query)),
    _outcome(() => Uri.splitQueryString(query, encoding: _lenient)),
    reason: 'query: "$query"',
  );
}

void main() {
  test('matches Uri.splitQueryString on hand-picked queries', () {
    for (final query in [
      '',
      'a',
      'a=',
      '=a',
      '=',
      '&',
      '&&a=1&&',
      'a=1&b=2',
      'a=1&a=2',
      'a==b',
      'a=b=c',
      'q=benchmark&page=3&limit=25',
      'x=a+b',
      'x%20y=1',
      'x=%41%42',
      'x=%zz',
      'x=%',
      'x=%4',
      'x=%C3%A9',
      'x=%FF',
      'x=é',
      'é=1',
      '+=+',
      'a&b&c',
    ]) {
      _expectSame(query);
    }
  });

  test('matches Uri.splitQueryString on random queries', () {
    final random = Random(11);
    const pieces = [
      'a',
      'b',
      'key',
      '1',
      '=',
      '=',
      '&',
      '&',
      '+',
      '%',
      '%2',
      '%20',
      '%41',
      '%C3%A9',
      '%FF',
      '%zz',
      'é',
      '😀',
      '-',
      '.',
      '~',
      '*'
    ];
    for (var i = 0; i < 5000; i++) {
      final query = [
        for (var j = 0; j < random.nextInt(12); j++)
          pieces[random.nextInt(pieces.length)]
      ].join();
      _expectSame(query);
    }
  });

  test('plain keys and values come back unchanged', () {
    expect(splitQuery('q=benchmark&page=3&limit=25'),
        {'q': 'benchmark', 'page': '3', 'limit': '25'});
  });
}
