import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'package:http/http.dart';
import 'package:yamata_launcher/models/contracts/json_serializable.dart';
import 'package:yamata_launcher/services/cache_service.dart';
import 'package:yamata_launcher/utils/http_helper.dart';

typedef FromJson<T> = T Function(Map<String, dynamic> json);
typedef FromRawJson<T> = T Function(dynamic json);

class CachedFetch {
  static _getFullkey(String key) {
    return "fetch-cache/" + key;
  }

  static Future<R?> _runInIsolate<R>(FutureOr<R?> Function() fn) {
    return Isolate.run(fn);
  }

  static Future<T?> withContentLengthSignature<T>({
    required String key,
    required String url,
    required FromRawJson<T> parser,
    Duration? ttl,
    Client? client,
    // Maximum wait without receiving data, rather than a total download limit.
    Duration? timeout,
    bool forceCache = false,
  }) async {
    final ownsClient = client == null;
    final fetchClient = InactivityHttpClient(
      client: client,
      inactivityTimeout: timeout ?? InactivityHttpClient.defaultTimeout,
    );

    final fullKey = _getFullkey(key);

    try {
      final signature = await CacheService.getCacheSignature(fullKey);

      if (forceCache && signature != null) {
        final cached = await CacheService.retrieveCacheFile(fullKey);
        if (cached != null) {
          return _runInIsolate(() {
            return parser(jsonDecode(cached));
          });
        }
      }

      if (signature != null) {
        final head = await fetchClient.head(Uri.parse(url));

        final remoteSignature =
            head.headers['etag'] ?? head.headers['content-length'];

        if (remoteSignature != null && remoteSignature == signature) {
          final cached = await CacheService.retrieveCacheFile(fullKey);
          if (cached != null) {
            return _runInIsolate(() {
              return parser(jsonDecode(cached));
            });
          }
        }
      }

      final res = await fetchClient.get(Uri.parse(url));

      if (res.statusCode != 200) return null;
      final decoded = utf8.decode(res.bodyBytes);
      await CacheService.writeCacheFile(fullKey, decoded, ttl: ttl);

      final newSignature = res.headers['etag'] ?? res.headers['content-length'];

      if (newSignature != null) {
        await CacheService.setCacheSignature(fullKey, newSignature);
      }

      return _runInIsolate(() {
        return parser(jsonDecode(decoded));
      });
    } catch (e, st) {
      print('CachedFetch<json> [$key]: $e');
      print(st);

      final cached = await CacheService.retrieveCacheFile(fullKey);
      if (cached != null) {
        try {
          return _runInIsolate(() {
            return parser(jsonDecode(cached));
          });
        } catch (_) {}
      }

      return null;
    } finally {
      if (ownsClient) fetchClient.close();
    }
  }

  // Object fetcher
  static Future<T?> object<T extends JsonSerializable>({
    required String key,
    required Future<T?> Function() fetcher,
    required FromJson<T> fromJson,
    Duration? ttl,
  }) async {
    try {
      final cached = await CacheService.retrieveCacheFile(_getFullkey(key));

      if (cached != null) {
        return _runInIsolate(() {
          return fromJson(json.decode(cached));
        });
      }

      final result = await fetcher();
      if (result == null) return null;

      await CacheService.writeCacheFile(
        _getFullkey(key),
        json.encode(result.toJson()),
        ttl: ttl,
      );

      return result;
    } catch (e, st) {
      print('CachedFetch<object> [$key]: $e');
      print(st);
      return null;
    }
  }

  // List fetcher
  static Future<List<T>> list<T extends JsonSerializable>({
    required String key,
    required Future<List<T>> Function() fetcher,
    required FromJson<T> fromJson,
    Duration? ttl,
  }) async {
    try {
      final cached = await CacheService.retrieveCacheFile(_getFullkey(key));

      if (cached != null) {
        return (await _runInIsolate(() {
              final decoded = json.decode(cached) as List;
              return decoded
                  .map((e) => fromJson(e as Map<String, dynamic>))
                  .toList();
            })) ??
            [];
      }

      final result = await fetcher();

      await CacheService.writeCacheFile(
        _getFullkey(key),
        json.encode(result.map((e) => e.toJson()).toList()),
        ttl: ttl,
      );

      return result;
    } catch (e, st) {
      print('CachedFetch<list> [$key]: $e');
      print(st);
      return [];
    }
  }
}
