// A request target that is not a valid URI used to throw before the request
// reached any handler: the client waited for a response that never came, and
// the request stayed counted as in flight.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:quadrant_server/quadrant_server.dart';
import 'package:test/test.dart';

/// Sends [target] on a raw connection and returns the status line.
Future<String> _statusLine(int port, String target) async {
  final socket = await Socket.connect('127.0.0.1', port);
  final received = StringBuffer();
  final closed = Completer<void>();
  socket.listen(
    (data) => received.write(latin1.decode(data)),
    onDone: closed.complete,
    onError: (Object _) {
      if (!closed.isCompleted) closed.complete();
    },
  );
  socket.add(latin1.encode('GET $target HTTP/1.1\r\nhost: x\r\n'
      'connection: close\r\n\r\n'));
  await closed.future.timeout(const Duration(seconds: 5));
  socket.destroy();
  return received.toString().split('\r\n').first;
}

void main() {
  test(
      'a target that is not a valid URI gets 400, and the server still '
      'closes cleanly', () async {
    final app = QuadrantServer(
      engine: ServerEngine.quadrant,
      routes: [
        Route.get(path: '/q', handler: (req) async => Response.text('ok')),
      ],
    );
    final server = await app.listen(port: 0, address: '127.0.0.1');
    var closed = false;
    addTearDown(() async {
      if (!closed) await app.close(force: true);
    });

    expect(await _statusLine(server.port, '//['), contains(' 400 '));
    // Still serving.
    expect(await _statusLine(server.port, '/q'), contains(' 200 '));

    // A request left counted as in flight would hold this up.
    await app.close().timeout(const Duration(seconds: 5));
    closed = true;
  });
}
