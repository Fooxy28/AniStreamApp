import 'package:dio/dio.dart';

import 'api_exception.dart';

/// Base URL for Otakudesu REST API (`API_DOCS.md`).
const String kOtakudesuBaseUrl = 'https://www.sankavollerei.web.id/anime';

/// Base URL for AniList GraphQL API (`API_DOCS.md`).
const String kAnilistBaseUrl = 'https://graphql.anilist.co';

/// Standard Android mobile User-Agent sent on API requests.
const String kMobileUserAgent =
    'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36';

/// Configured HTTP client wrapper providing separate [Dio] instances for
/// Otakudesu REST endpoints and AniList GraphQL queries.
class DioClient {
  DioClient({
    Dio? otakudesuDio,
    Dio? anilistDio,
  })  : otakudesuDio = otakudesuDio ?? _createOtakudesuDio(),
        anilistDio = anilistDio ?? _createAnilistDio();

  /// [Dio] instance configured for `https://www.sankavollerei.web.id/anime`.
  final Dio otakudesuDio;

  /// [Dio] instance configured for `https://graphql.anilist.co`.
  final Dio anilistDio;

  static Dio _createOtakudesuDio() {
    return Dio(
      BaseOptions(
        baseUrl: kOtakudesuBaseUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 20),
        sendTimeout: const Duration(seconds: 15),
        responseType: ResponseType.json,
        headers: const <String, dynamic>{
          'Accept': 'application/json',
          'User-Agent': kMobileUserAgent,
        },
      ),
    );
  }

  static Dio _createAnilistDio() {
    return Dio(
      BaseOptions(
        baseUrl: kAnilistBaseUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 20),
        sendTimeout: const Duration(seconds: 15),
        responseType: ResponseType.json,
        headers: const <String, dynamic>{
          'Content-Type': 'application/json',
          'Accept': 'application/json',
          'User-Agent': kMobileUserAgent,
        },
      ),
    );
  }

  /// Performs a `GET` request against the Otakudesu API and maps any
  /// [DioException] into an [AppApiException].
  Future<dynamic> getOtakudesu(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    try {
      final response = await otakudesuDio.get<dynamic>(
        path,
        queryParameters: queryParameters,
      );
      return response.data;
    } on DioException catch (error) {
      throw AppApiException.fromDioException(error);
    }
  }

  /// Performs a `POST` request against the AniList GraphQL API and maps any
  /// [DioException] into an [AppApiException].
  Future<dynamic> postAnilist(Map<String, dynamic> body) async {
    try {
      final response = await anilistDio.post<dynamic>(
        '',
        data: body,
      );
      return response.data;
    } on DioException catch (error) {
      throw AppApiException.fromDioException(error);
    }
  }
}
