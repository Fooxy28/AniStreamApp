import 'dart:io';

import 'package:dio/dio.dart';

/// Typed API exception with user-friendly Indonesian messages and classification
/// flags for rate-limiting (`429`) and offline/timeout conditions.
class AppApiException implements Exception {
  const AppApiException({
    required this.userMessage,
    this.technicalMessage,
    this.statusCode,
    this.isRateLimited = false,
    this.isOffline = false,
  });

  /// Friendly Indonesian message safe to display directly in UI widgets.
  final String userMessage;

  /// Optional technical details for debugging/logging.
  final String? technicalMessage;

  /// HTTP status code when available.
  final int? statusCode;

  /// `true` when the server responded with HTTP `429 Too Many Requests`.
  final bool isRateLimited;

  /// `true` when the failure was caused by missing connectivity or timeouts.
  final bool isOffline;

  /// Creates an exception representing HTTP 429 rate-limit exhaustion.
  factory AppApiException.rateLimited({String? technicalMessage}) {
    return AppApiException(
      userMessage: 'Permintaan terlalu cepat, tunggu sebentar lalu coba lagi.',
      technicalMessage: technicalMessage ?? 'HTTP 429 Too Many Requests',
      statusCode: 429,
      isRateLimited: true,
    );
  }

  /// Creates an exception representing offline or network timeout errors.
  factory AppApiException.offline({String? technicalMessage}) {
    return AppApiException(
      userMessage:
          'Tidak ada koneksi internet. Periksa jaringanmu lalu coba lagi.',
      technicalMessage: technicalMessage ?? 'Network offline or timed out',
      isOffline: true,
    );
  }

  /// Creates an exception representing malformed/unexpected response payloads.
  factory AppApiException.parsing({String? technicalMessage}) {
    return AppApiException(
      userMessage: 'Gagal memproses data dari server. Silakan coba lagi.',
      technicalMessage: technicalMessage,
    );
  }

  /// Creates an exception from an HTTP status code and an API error payload.
  factory AppApiException.api({
    required int? statusCode,
    String? code,
    String? message,
  }) {
    final technical = <String>[
      if (statusCode != null) 'HTTP $statusCode',
      if (code != null && code.isNotEmpty) code,
      if (message != null && message.isNotEmpty) message,
    ].join(': ');

    if (statusCode == 429) {
      return AppApiException.rateLimited(technicalMessage: technical);
    }

    if (statusCode == 404) {
      return AppApiException(
        userMessage: 'Data yang diminta tidak ditemukan.',
        technicalMessage: technical,
        statusCode: statusCode,
      );
    }

    if (statusCode != null && statusCode >= 500) {
      return AppApiException(
        userMessage: 'Server sedang mengalami gangguan. Coba lagi beberapa saat.',
        technicalMessage: technical,
        statusCode: statusCode,
      );
    }

    return AppApiException(
      userMessage: 'Terjadi kesalahan saat memuat data. Silakan coba lagi.',
      technicalMessage: technical,
      statusCode: statusCode,
    );
  }

  /// Maps a [DioException] to a typed [AppApiException].
  factory AppApiException.fromDioException(DioException error) {
    final statusCode = error.response?.statusCode;

    if (statusCode == 429) {
      return AppApiException.rateLimited(
        technicalMessage: error.message ?? 'HTTP 429',
      );
    }

    if (_isOfflineOrTimeout(error)) {
      return AppApiException.offline(
        technicalMessage: error.message ?? error.error?.toString(),
      );
    }

    if (statusCode == 404) {
      return AppApiException(
        userMessage: 'Data yang diminta tidak ditemukan.',
        technicalMessage: error.message ?? 'HTTP 404 Not Found',
        statusCode: 404,
      );
    }

    if (statusCode != null && statusCode >= 500) {
      return AppApiException(
        userMessage: 'Server sedang mengalami gangguan. Coba lagi beberapa saat.',
        technicalMessage: error.message ?? 'HTTP $statusCode',
        statusCode: statusCode,
      );
    }

    if (error.type == DioExceptionType.cancel) {
      return AppApiException(
        userMessage: 'Permintaan dibatalkan.',
        technicalMessage: error.message ?? 'Request cancelled',
        statusCode: statusCode,
      );
    }

    return AppApiException(
      userMessage: 'Terjadi kesalahan saat memuat data. Silakan coba lagi.',
      technicalMessage: error.message ?? error.error?.toString(),
      statusCode: statusCode,
    );
  }

  static bool _isOfflineOrTimeout(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.connectionError:
        return true;
      case DioExceptionType.unknown:
        return error.error is SocketException;
      case DioExceptionType.badCertificate:
      case DioExceptionType.badResponse:
      case DioExceptionType.cancel:
      case DioExceptionType.transformTimeout:
        return false;
    }
  }

  @override
  String toString() =>
      'AppApiException(statusCode: $statusCode, isRateLimited: $isRateLimited, '
      'isOffline: $isOffline, userMessage: $userMessage)';
}
