import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yamata_launcher/utils/file_download_fetch.dart';

void main() {
  late Directory temp;
  late HttpServer server;
  late String savePath;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('neon-download-test-');
    savePath = '${temp.path}/download.bin';
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  });

  tearDown(() async {
    await server.close(force: true);
    await temp.delete(recursive: true);
  });

  Uri getUrl() => Uri.parse('http://127.0.0.1:${server.port}/download');

  void respond(Future<void> Function(HttpResponse) handler) {
    server.listen((request) async {
      try {
        request.response.bufferOutput = false;
        await handler(request.response);
      } on SocketException {
        // The downloader intentionally closes stalled or cancelled requests.
      } on HttpException {
        // The downloader intentionally closes stalled or cancelled requests.
      }
    });
  }

  test('streams to disk beyond the timeout and closes the completed file',
      () async {
    respond((response) async {
      response.contentLength = 6;
      for (var i = 0; i < 6; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        response.add([i]);
        await response.flush();
      }
      await response.close();
    });
    final progress = <int>[];
    final download = FileDownloadFetch(
      url: getUrl(),
      savePath: savePath,
      onProgress: progress.add,
      inactivityTimeout: const Duration(seconds: 1),
    );

    await download.start();

    expect(await File(savePath).readAsBytes(), [0, 1, 2, 3, 4, 5]);
    expect(progress.last, 100);
    await File(savePath).delete();
  });

  test('propagates a stalled transfer timeout and closes the partial file',
      () async {
    respond((response) async {
      response.add([1, 2, 3]);
      await response.flush();
      await response.done;
    });
    final download = FileDownloadFetch(
      url: getUrl(),
      savePath: savePath,
      onProgress: (_) {},
      inactivityTimeout: const Duration(seconds: 1),
    );

    await expectLater(download.start(), throwsA(isA<TimeoutException>()));

    expect(await File(savePath).readAsBytes(), [1, 2, 3]);
    await File(savePath).delete();
  });

  test('times out before headers without opening the destination', () async {
    respond((response) => response.done);
    final download = FileDownloadFetch(
      url: getUrl(),
      savePath: savePath,
      onProgress: (_) {},
      inactivityTimeout: const Duration(seconds: 1),
    );

    await expectLater(download.start(), throwsA(isA<TimeoutException>()));
    expect(await File(savePath).exists(), isFalse);
  });

  test('cancellation finishes start and deletes the partial file', () async {
    respond((response) async {
      response.add([1]);
      await response.flush();
      await response.done;
    });
    final firstChunk = Completer<void>();
    var cancellations = 0;
    final download = FileDownloadFetch(
      url: getUrl(),
      savePath: savePath,
      onProgress: (_) {
        if (!firstChunk.isCompleted) firstChunk.complete();
      },
      onCancelled: () => cancellations++,
    );
    final running = download.start();
    await firstChunk.future;

    await download.cancel();
    await running;

    expect(cancellations, 1);
    expect(await File(savePath).exists(), isFalse);
  });
}
