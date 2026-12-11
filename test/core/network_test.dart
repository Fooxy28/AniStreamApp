import 'dart:io';

import 'package:anistream_app/core/network/api_exception.dart';
import 'package:anistream_app/core/network/memory_ttl_cache.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MemoryTtlCache', () {
    test('returns cached values before expiration and evicts after TTL', () {
      var now = DateTime(2026, 12, 11, 10, 0, 0);
      final cache = MemoryTtlCache(clock: () => now);

      cache.set<String>('home', 'payload', const Duration(minutes: 5));
      expect(cache.get<String>('home'), 'payload');

      now = now.add(const Duration(minutes: 4, seconds: 59));
      expect(cache.get<String>('home'), 'payload');

      now = now.add(const Duration(seconds: 1));
      expect(cache.get<String>('home'), isNull);
      expect(cache.length, 0);
    });

    test('invalidate, invalidatePrefix, and clear remove entries properly', () {
      final cache = MemoryTtlCache();
      cache.set<int>('a:1', 1, const Duration(minutes: 5));
      cache.set<int>('a:2', 2, const Duration(minutes: 5));
      cache.set<int>('b:1', 3, const Duration(minutes: 5));

      cache.invalidate('a:1');
      expect(cache.get<int>('a:1'), isNull);
      expect(cache.get<int>('a:2'), 2);

      cache.invalidatePrefix('a:');
      expect(cache.get<int>('a:2'), isNull);
      expect(cache.get<int>('b:1'), 3);

      cache.clear();
      expect(cache.get<int>('b:1'), isNull);
      expect(cache.length, 0);
    });
  });

  group('AppApiException', () {
    final requestOptions = RequestOptions(path: '/home');

    test('maps HTTP 429 to rate-limited exception with Indonesian message', () {
      final dioError = DioException(
        requestOptions: requestOptions,
        type: DioExceptionType.badResponse,
        response: Response<dynamic>(
          requestOptions: requestOptions,
          statusCode: 429,
        ),
      );

      final mapped = AppApiException.fromDioException(dioError);
      expect(mapped.isRateLimited, isTrue);
      expect(mapped.isOffline, isFalse);
      expect(mapped.statusCode, 429);
      expect(mapped.userMessage.toLowerCase(), contains('terlalu cepat'));
    });

    test('maps connection errors, timeouts, and SocketException to offline', () {
      final offlineErrors = <DioException>[
        DioException(
          requestOptions: requestOptions,
          type: DioExceptionType.connectionError,
        ),
        DioException(
          requestOptions: requestOptions,
          type: DioExceptionType.connectionTimeout,
        ),
        DioException(
          requestOptions: requestOptions,
          type: DioExceptionType.receiveTimeout,
        ),
        DioException(
          requestOptions: requestOptions,
          type: DioExceptionType.unknown,
          error: const SocketException('Failed host lookup'),
        ),
      ];

      for (final err in offlineErrors) {
        final mapped = AppApiException.fromDioException(err);
        expect(mapped.isOffline, isTrue);
        expect(mapped.isRateLimited, isFalse);
        expect(mapped.userMessage.toLowerCase(), contains('koneksi internet'));
      }
    });
  });
}
