import '../../core/network/api_exception.dart';
import '../../core/network/dio_client.dart';
import '../../core/network/memory_ttl_cache.dart';
import '../../core/utils/anime_text_utils.dart';
import '../../core/utils/defensive_json.dart';
import '../models/anime_models.dart';

/// Repository for all Otakudesu REST API endpoints (`API_DOCS.md`).
///
/// Applies a 5-minute in-memory TTL cache to catalog/detail/episode endpoints
/// to stay safely under the ~30 req/min rate limit. Server mirror resolution
/// ([getServerUrl]) is **never cached** so embed tokens remain fresh.
class AnimeRepository {
  AnimeRepository({
    required this.dioClient,
    required this.cache,
    this.cacheTtl = defaultTtl,
  });

  /// Default 5-minute TTL for Otakudesu catalog & detail responses.
  static const Duration defaultTtl = Duration(minutes: 5);

  final DioClient dioClient;
  final MemoryTtlCache cache;
  final Duration cacheTtl;

  /// Fetches Home data (`GET /home`) containing ongoing and completed lists.
  Future<HomeData> getHome({bool forceRefresh = false}) async {
    const cacheKey = 'otakudesu:home';
    return cached(
      key: cacheKey,
      forceRefresh: forceRefresh,
      loader: () async {
        final raw = await dioClient.getOtakudesu('/home');
        final envelope = _requireEnvelope(raw);
        final data = readMap(envelope, 'data');
        return HomeData.fromJson(data);
      },
    );
  }

  /// Fetches paginated ongoing anime (`GET /ongoing-anime?page={page}`).
  Future<PaginatedAnimeResult<OngoingAnimeItem>> getOngoingAnime({
    int page = 1,
    bool forceRefresh = false,
  }) async {
    final safePage = page < 1 ? 1 : page;
    final cacheKey = 'otakudesu:ongoing:$safePage';
    return cached(
      key: cacheKey,
      forceRefresh: forceRefresh,
      loader: () async {
        final raw = await dioClient.getOtakudesu(
          '/ongoing-anime',
          queryParameters: <String, dynamic>{'page': safePage},
        );
        final envelope = _requireEnvelope(raw);
        final data = readMap(envelope, 'data');
        final items = readList(data, 'animeList')
            .map((item) => OngoingAnimeItem.fromJson(asJsonMap(item)))
            .where((item) => item.animeId.isNotEmpty)
            .toList(growable: false);
        final pagination = PaginationInfo.fromJson(
          readNullableMap(envelope, 'pagination'),
          fallbackPage: safePage,
        );
        return PaginatedAnimeResult<OngoingAnimeItem>(
          items: items,
          pagination: pagination,
        );
      },
    );
  }

  /// Fetches paginated completed anime (`GET /complete-anime?page={page}`).
  Future<PaginatedAnimeResult<CompletedAnimeItem>> getCompleteAnime({
    int page = 1,
    bool forceRefresh = false,
  }) async {
    final safePage = page < 1 ? 1 : page;
    final cacheKey = 'otakudesu:complete:$safePage';
    return cached(
      key: cacheKey,
      forceRefresh: forceRefresh,
      loader: () async {
        final raw = await dioClient.getOtakudesu(
          '/complete-anime',
          queryParameters: <String, dynamic>{'page': safePage},
        );
        final envelope = _requireEnvelope(raw);
        final data = readMap(envelope, 'data');
        final items = readList(data, 'animeList')
            .map((item) => CompletedAnimeItem.fromJson(asJsonMap(item)))
            .where((item) => item.animeId.isNotEmpty)
            .toList(growable: false);
        final pagination = PaginationInfo.fromJson(
          readNullableMap(envelope, 'pagination'),
          fallbackPage: safePage,
        );
        return PaginatedAnimeResult<CompletedAnimeItem>(
          items: items,
          pagination: pagination,
        );
      },
    );
  }

  /// Searches anime by [keyword] (`GET /search/{keyword}`), filtering out
  /// `[batch]` and `-batch` entries.
  Future<List<SearchAnimeItem>> searchAnime(
    String keyword, {
    bool forceRefresh = false,
  }) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return const <SearchAnimeItem>[];
    }

    final normalizedKey = trimmed.toLowerCase();
    final cacheKey = 'otakudesu:search:$normalizedKey';
    return cached(
      key: cacheKey,
      forceRefresh: forceRefresh,
      loader: () async {
        final encoded = Uri.encodeComponent(trimmed);
        final raw = await dioClient.getOtakudesu('/search/$encoded');
        final envelope = _requireEnvelope(raw);
        final data = readMap(envelope, 'data');
        return readList(data, 'animeList')
            .map((item) => SearchAnimeItem.fromJson(asJsonMap(item)))
            .where(
              (item) =>
                  item.animeId.isNotEmpty &&
                  !isBatchAnime(item.title, item.animeId),
            )
            .toList(growable: false);
      },
    );
  }

  /// Fetches weekly release schedule (`GET /schedule`).
  Future<List<ScheduleDay>> getSchedule({bool forceRefresh = false}) async {
    const cacheKey = 'otakudesu:schedule';
    return cached(
      key: cacheKey,
      forceRefresh: forceRefresh,
      loader: () async {
        final raw = await dioClient.getOtakudesu('/schedule');
        final envelope = _requireEnvelope(raw);
        final rawData = envelope['data'];
        final dayList = asJsonList(rawData);
        return dayList
            .map((entry) => ScheduleDay.fromJson(asJsonMap(entry)))
            .where((day) => day.day.isNotEmpty)
            .toList(growable: false);
      },
    );
  }

  /// Fetches all available genres (`GET /genre`).
  Future<List<GenreItem>> getGenres({bool forceRefresh = false}) async {
    const cacheKey = 'otakudesu:genres';
    return cached(
      key: cacheKey,
      forceRefresh: forceRefresh,
      loader: () async {
        final raw = await dioClient.getOtakudesu('/genre');
        final envelope = _requireEnvelope(raw);
        final data = readMap(envelope, 'data');
        return readList(data, 'genreList')
            .map((entry) => GenreItem.fromJson(asJsonMap(entry)))
            .where((genre) => genre.genreId.isNotEmpty && genre.title.isNotEmpty)
            .toList(growable: false);
      },
    );
  }

  /// Fetches paginated anime for [genreId] (`GET /genre/{genreId}?page={page}`).
  Future<PaginatedAnimeResult<SearchAnimeItem>> getGenreAnime(
    String genreId, {
    int page = 1,
    bool forceRefresh = false,
  }) async {
    final safePage = page < 1 ? 1 : page;
    final cleanGenre = genreId.trim();
    final cacheKey = 'otakudesu:genre:$cleanGenre:$safePage';
    return cached(
      key: cacheKey,
      forceRefresh: forceRefresh,
      loader: () async {
        final encoded = Uri.encodeComponent(cleanGenre);
        final raw = await dioClient.getOtakudesu(
          '/genre/$encoded',
          queryParameters: <String, dynamic>{'page': safePage},
        );
        final envelope = _requireEnvelope(raw);
        final data = readMap(envelope, 'data');
        final items = readList(data, 'animeList')
            .map((item) => SearchAnimeItem.fromJson(asJsonMap(item)))
            .where(
              (item) =>
                  item.animeId.isNotEmpty &&
                  !isBatchAnime(item.title, item.animeId),
            )
            .toList(growable: false);
        final pagination = PaginationInfo.fromJson(
          readNullableMap(envelope, 'pagination'),
          fallbackPage: safePage,
        );
        return PaginatedAnimeResult<SearchAnimeItem>(
          items: items,
          pagination: pagination,
        );
      },
    );
  }

  /// Fetches anime detail and episode list (`GET /anime/{animeId}`).
  Future<AnimeDetail> getAnimeDetail(
    String animeId, {
    bool forceRefresh = false,
  }) async {
    final cleanId = animeId.trim();
    final cacheKey = 'otakudesu:anime:$cleanId';
    return cached(
      key: cacheKey,
      forceRefresh: forceRefresh,
      loader: () async {
        final encoded = Uri.encodeComponent(cleanId);
        final raw = await dioClient.getOtakudesu('/anime/$encoded');
        final envelope = _requireEnvelope(raw);
        final data = readMap(envelope, 'data');
        return AnimeDetail.fromJson(data, fallbackAnimeId: cleanId);
      },
    );
  }

  /// Fetches episode streaming details (`GET /episode/{episodeId}`).
  Future<EpisodeDetail> getEpisodeDetail(
    String episodeId, {
    bool forceRefresh = false,
  }) async {
    final cleanId = episodeId.trim();
    final cacheKey = 'otakudesu:episode:$cleanId';
    return cached(
      key: cacheKey,
      forceRefresh: forceRefresh,
      loader: () async {
        final encoded = Uri.encodeComponent(cleanId);
        final raw = await dioClient.getOtakudesu('/episode/$encoded');
        final envelope = _requireEnvelope(raw);
        final data = readMap(envelope, 'data');
        return EpisodeDetail.fromJson(data, fallbackEpisodeId: cleanId);
      },
    );
  }

  /// Resolves a streaming mirror server URL (`GET /server/{serverId}`).
  ///
  /// **NEVER cached** because embed mirror tokens can expire quickly.
  Future<String> getServerUrl(String serverId) async {
    final cleanId = serverId.trim();
    final encoded = Uri.encodeComponent(cleanId);
    final raw = await dioClient.getOtakudesu('/server/$encoded');
    final envelope = _requireEnvelope(raw);
    final data = readMap(envelope, 'data');
    final url = extractNestedUrl(data);
    if (url == null || url.isEmpty) {
      throw AppApiException.parsing(
        technicalMessage: 'Empty server URL for serverId=$cleanId',
      );
    }
    return url;
  }

  Future<T> cached<T>({
    required String key,
    required bool forceRefresh,
    required Future<T> Function() loader,
  }) async {
    if (!forceRefresh) {
      final hit = cache.get<T>(key);
      if (hit != null) {
        return hit;
      }
    }

    final result = await loader();
    cache.set<T>(key, result, cacheTtl);
    return result;
  }

  Map<String, dynamic> _requireEnvelope(dynamic raw) {
    if (raw is! Map) {
      throw AppApiException.parsing(
        technicalMessage: 'Expected JSON object envelope, got ${raw.runtimeType}',
      );
    }
    final map = asJsonMap(raw);
    final statusCode = readNullableInt(map, 'statusCode');
    if (statusCode == 429) {
      throw AppApiException.rateLimited(
        technicalMessage: readNullableString(map, 'message'),
      );
    }
    return map;
  }
}
