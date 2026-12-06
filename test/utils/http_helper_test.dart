import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yamata_launcher/utils/http_helper.dart';

void main() {
  final uri = Uri.parse('https://example.com/source.json');
  const idleTimeout = Duration(seconds: 1);

  InactivityHttpClient createClient(MockClient inner) {
    final client = InactivityHttpClient(
      client: inner,
      inactivityTimeout: idleTimeout,
    );
    addTearDown(client.close);
    return client;
  }

  test('keeps downloading beyond the timeout while bytes arrive', () async {
    final body = StreamController<List<int>>();
    final request = http.Request('GET', uri);
    final client = createClient(MockClient.streaming(
      (_, __) async => http.StreamedResponse(
        body.stream,
        200,
        request: request,
        headers: {'content-type': 'application/json', 'content-length': '7'},
        persistentConnection: false,
        reasonPhrase: 'OK',
      ),
    ));

    final download = client.get(uri);
    for (final chunk in ['{', '"', 'a', '"', ':', '1}']) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      body.add(utf8.encode(chunk));
    }
    await body.close();

    final response = await download;
    expect(response.body, '{"a":1}');
    expect(response.statusCode, 200);
    expect(response.headers['content-length'], '7');
    expect(response.headers['content-type'], 'application/json');
    expect(response.request, same(request));
    expect(response.persistentConnection, isFalse);
    expect(response.reasonPhrase, 'OK');
  });

  test('times out while waiting for response headers', () async {
    final headers = Completer<http.StreamedResponse>();
    final client =
        createClient(MockClient.streaming((_, __) => headers.future));

    await expectLater(client.get(uri), throwsA(isA<TimeoutException>()));
    headers.complete(http.StreamedResponse(const Stream.empty(), 200));
  });

  test('times out and cancels when no first body chunk arrives', () async {
    var cancelled = false;
    final body = StreamController<List<int>>(onCancel: () => cancelled = true);
    final client = createClient(MockClient.streaming(
      (_, __) async => http.StreamedResponse(body.stream, 200),
    ));

    await expectLater(client.get(uri), throwsA(isA<TimeoutException>()));
    expect(cancelled, isTrue);
    await body.close();
  });

  test('resets the timeout on progress and cancels a stalled body', () async {
    var cancelled = false;
    final body = StreamController<List<int>>(onCancel: () => cancelled = true);
    final client = createClient(MockClient.streaming(
      (_, __) async => http.StreamedResponse(body.stream, 200),
    ));
    var failed = false;
    final failure = expectLater(
      client.get(uri).whenComplete(() => failed = true),
      throwsA(isA<TimeoutException>()),
    );

    await Future<void>.delayed(const Duration(milliseconds: 600));
    body.add([1]);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(failed, isFalse);
    await failure;
    expect(cancelled, isTrue);
    await body.close();
  });

  test('empty chunks do not keep an inactive download alive', () async {
    final body = StreamController<List<int>>();
    final client = createClient(MockClient.streaming(
      (_, __) async => http.StreamedResponse(body.stream, 200),
    ));
    var finished = false;
    final failure = expectLater(
      client.get(uri).whenComplete(() => finished = true),
      throwsA(isA<TimeoutException>()),
    );
    while (!finished) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      body.add([]);
    }
    await failure;
    await body.close();
  });

  test('preserves HTTP errors so callers can use their fallback', () async {
    final client = createClient(MockClient.streaming(
      (_, __) async => http.StreamedResponse(
        Stream.value(utf8.encode('Not found')),
        404,
      ),
    ));

    final response = await client.get(uri);
    expect(response.statusCode, 404);
    expect(response.body, 'Not found');
  });
}
