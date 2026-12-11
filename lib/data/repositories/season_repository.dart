import '../../core/network/api_exception.dart';
import '../../core/network/dio_client.dart';
import '../../core/network/memory_ttl_cache.dart';
import '../../core/utils/defensive_json.dart';
import '../models/anime_models.dart';

/// Repository for seasonal anime catalog queries using AniList GraphQL API.
///
/// Applies a 10-minute in-memory TTL cache per `(season, year, page, sort)`.
class SeasonRepository {
  SeasonRepository({
    required this.dioClient,
    required this.cache,
    this.cacheTtl = defaultTtl,
  });

  /// Default 10-minute TTL for AniList seasonal queries.
  static const Duration defaultTtl = Duration(minutes: 10);

  static const String _seasonQuery = r'''
query ($season: MediaSeason, $year: Int, $page: Int, $sort: [MediaSort]) {
  Page(page: $page, perPage: 20) {
    pageInfo {
      currentPage
      lastPage
      hasNextPage
    }
    media(type: ANIME, season: $season, seasonYear: $year, sort: $sort, isAdult: false) {
      id
      title {
        romaji
        english
      }
      coverImage {
        large
      }
      averageScore
      episodes
      format
    }
  }
}
''';

  final DioClient dioClient;
  final MemoryTtlCache cache;
  final Duration cacheTtl;

  /// Fetches seasonal anime from AniList GraphQL API.
  ///
  /// - [season]: `"WINTER"`, `"SPRING"`, `"SUMMER"`, or `"FALL"`.
  /// - [year]: Release year (e.g. `2026`).
  /// - [page]: 1-based page index.
  /// - [sort]: `"POPULARITY_DESC"` or `"SCORE_DESC"`.
  Future<SeasonPageResult> getSeasonAnime({
    required String season,
    required int year,
    int page = 1,
    String sort = 'POPULARITY_DESC',
    bool forceRefresh = false,
  }) async {
    final normalizedSeason = season.trim().toUpperCase();
    final safePage = page < 1 ? 1 : page;
    final normalizedSort = sort.trim().toUpperCase();
    final cacheKey =
        'anilist:season:$normalizedSeason:$year:$safePage:$normalizedSort';

    if (!forceRefresh) {
      final hit = cache.get<SeasonPageResult>(cacheKey);
      if (hit != null) {
        return hit;
      }
    }

    final raw = await dioClient.postAnilist(<String, dynamic>{
      'query': _seasonQuery,
      'variables': <String, dynamic>{
        'season': normalizedSeason,
        'year': year,
        'page': safePage,
        'sort': <String>[normalizedSort],
      },
    });

    if (raw is! Map) {
      throw AppApiException.parsing(
        technicalMessage:
            'Expected AniList JSON object response, got ${raw.runtimeType}',
      );
    }

    final root = asJsonMap(raw);
    final data = readMap(root, 'data');
    final pageMap = readMap(data, 'Page');
    final result = SeasonPageResult.fromJson(pageMap, fallbackPage: safePage);

    cache.set<SeasonPageResult>(cacheKey, result, cacheTtl);
    return result;
  }
}
