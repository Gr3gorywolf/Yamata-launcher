import 'dart:io';
import 'dart:async';
import 'package:http/http.dart' as http;
import 'package:yamata_launcher/utils/http_helper.dart';

class FileDownloadFetch {
  final Uri url;
  final String savePath;
  final void Function(int progress) onProgress;
  final void Function()? onCancelled;
  final Duration inactivityTimeout;

  http.Client? _client;
  StreamSubscription<List<int>>? _subscription;
  IOSink? _sink;
  bool _isCancelled = false;
  Completer<void>? _completion;
  Future<void>? _runningDownload;

  FileDownloadFetch({
    required this.url,
    required this.savePath,
    required this.onProgress,
    this.onCancelled,
    this.inactivityTimeout = InactivityHttpClient.defaultTimeout,
  });

  Future<void> start() => _runningDownload ??= _download();

  Future<void> _download() async {
    if (_isCancelled) return;
    _client = InactivityHttpClient(inactivityTimeout: inactivityTimeout);
    try {
      final response = await _client!.send(http.Request('GET', url));
      if (_isCancelled) return;
      if (response.statusCode != 200) {
        throw Exception('Failed to download file');
      }

      final totalBytes = response.contentLength ?? -1;
      int receivedBytes = 0;
      _sink = File(savePath).openWrite();
      final completion = Completer<void>();
      _completion = completion;
      void fail(Object error, StackTrace stackTrace) {
        if (!completion.isCompleted) {
          completion.completeError(error, stackTrace);
        }
      }

      // Forward disk failures to start(), just like network failures.
      unawaited(_sink!.done.then<void>((_) {}, onError: fail));
      _subscription = response.stream.listen(
        (chunk) {
          if (_isCancelled) return;
          try {
            receivedBytes += chunk.length;
            _sink!.add(chunk);
            final percent = totalBytes > 0
                ? ((receivedBytes / totalBytes) * 100).toInt()
                : 0;
            onProgress(percent);
          } catch (e, st) {
            fail(e, st);
          }
        },
        onDone: () {
          if (!completion.isCompleted) completion.complete();
        },
        onError: fail,
        cancelOnError: true,
      );
      await completion.future;
    } catch (_) {
      if (!_isCancelled) rethrow;
    } finally {
      _client?.close();
      await _subscription?.cancel();
      await _sink?.close();
    }
  }

  Future<void> cancel({bool deletePartialFile = true}) async {
    _isCancelled = true;

    _client?.close();
    await _subscription?.cancel();
    final completion = _completion;
    if (completion != null && !completion.isCompleted) completion.complete();
    // Wait until start() has closed the file before deleting a partial download.
    await _runningDownload;

    if (deletePartialFile) {
      final file = File(savePath);
      if (await file.exists()) {
        await file.delete();
      }
    }

    onCancelled?.call();
  }
}
