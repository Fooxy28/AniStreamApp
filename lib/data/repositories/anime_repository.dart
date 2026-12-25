import '../../core/network/animeverse_client.dart';
import '../../core/network/api_exception.dart';
import '../../core/network/memory_ttl_cache.dart';
import '../../core/utils/defensive_json.dart';
import '../models/anime_models.dart';

/// Repository for the AnimeLovers V3 API (`https://api.animeverse.id/api/v1`).
///
/// All calls go through [AnimeVerseClient] which handles the X25519 handshake
/// and AES-256-CBC `Salted__` transport encryption. A 5-minute in-memory TTL
/// cache keeps catalog/detail responses fast and reduces handshake traffic.
class AnimeRepository {
  AnimeRepository({
    required this.client,
    required this.cache,
    this.cacheTtl = defaultTtl,
  });

  /// Default 5-minute TTL for catalog & detail responses.
  static const Duration defaultTtl = Duration(minutes: 5);

  /// AnimeLovers returns 10 items per page for every list endpoint.
  static const int pageSize = 10;

  final AnimeVerseClient client;
  final MemoryTtlCache cache;
  final Duration cacheTtl;

  /// In-memory index of genres observed across series payloads (`genreId` -> display title).
  final Map<String, String> _discoveredGenres = <String, String>{};

  /// Fetches all four Home sections in parallel:
  /// ongoing, trending, movie, and recommendation.
  Future<HomeData> getHome({bool forceRefresh = false}) {
    return cached(
      key: 'av:home',
      forceRefresh: forceRefresh,
      loader: () async {
        final results = await Future.wait(<Future<List<Map<String, dynamic>>>>[
          _fetchList('/api/v1/series/ongoing', query: const {'page': 1}),
          _fetchList('/api/v1/series/trending', query: const {'page': 1}),
          _fetchList('/api/v1/series/movie', query: const {'page': 1}),
          _fetchList('/api/v1/series/recommendation', query: const {'page': 1}),
        ]);

        List<T> mapItems<T>(
          List<Map<String, dynamic>> raw,
          T Function(Map<String, dynamic>) parser,
          String Function(T) idOf,
        ) {
          return raw
              .map(parser)
              .where((item) => idOf(item).isNotEmpty)
              .toList(growable: false);
        }

        return HomeData(
          ongoing: mapItems<OngoingAnimeItem>(
            results[0],
            OngoingAnimeItem.fromJson,
            (item) => item.animeId,
          ),
          trending: mapItems<CompletedAnimeItem>(
            results[1],
            CompletedAnimeItem.fromJson,
            (item) => item.animeId,
          ),
          movies: mapItems<CompletedAnimeItem>(
            results[2],
            CompletedAnimeItem.fromJson,
            (item) => item.animeId,
          ),
          recommendations: mapItems<CompletedAnimeItem>(
            results[3],
            CompletedAnimeItem.fromJson,
            (item) => item.animeId,
          ),
        );
      },
    );
  }

  /// Fetches paginated ongoing anime (`GET /api/v1/series/ongoing?page={page}`).
  Future<PaginatedAnimeResult<OngoingAnimeItem>> getOngoingAnime({
    int page = 1,
    bool forceRefresh = false,
  }) {
    final safePage = page < 1 ? 1 : page;
    return cached(
      key: 'av:ongoing:$safePage',
      forceRefresh: forceRefresh,
      loader: () async {
        final raw = await _fetchList(
          '/api/v1/series/ongoing',
          query: <String, dynamic>{'page': safePage},
        );
        final items = raw
            .map(OngoingAnimeItem.fromJson)
            .where((item) => item.animeId.isNotEmpty)
            .toList(growable: false);
        return PaginatedAnimeResult<OngoingAnimeItem>(
          items: items,
          pagination: PaginationInfo.fromPage(
            safePage,
            items.length,
            pageSize: pageSize,
          ),
        );
      },
    );
  }

  /// Fetches paginated completed anime using `GET /api/v1/series?status=Completed`.
  Future<PaginatedAnimeResult<CompletedAnimeItem>> getCompleteAnime({
    int page = 1,
    bool forceRefresh = false,
  }) {
    final safePage = page < 1 ? 1 : page;
    return cached(
      key: 'av:complete:$safePage',
      forceRefresh: forceRefresh,
      loader: () async {
        final raw = await _fetchList(
          '/api/v1/series',
          query: <String, dynamic>{'status': 'Completed', 'page': safePage},
        );
        final items = raw
            .map(CompletedAnimeItem.fromJson)
            .where((item) => item.animeId.isNotEmpty)
            .toList(growable: false);
        return PaginatedAnimeResult<CompletedAnimeItem>(
          items: items,
          pagination: PaginationInfo.fromPage(
            safePage,
            items.length,
            pageSize: pageSize,
          ),
        );
      },
    );
  }

  /// Fetches one catalog category (`ongoing`, `trending`, `movie`,
  /// `recommendation`) mapped to [SearchAnimeItem]s for grid screens.
  Future<PaginatedAnimeResult<SearchAnimeItem>> getCatalogList(
    String category, {
    int page = 1,
    bool forceRefresh = false,
  }) {
    final safePage = page < 1 ? 1 : page;
    final cleanCategory = category.trim().toLowerCase();
    return cached(
      key: 'av:catalog:$cleanCategory:$safePage',
      forceRefresh: forceRefresh,
      loader: () async {
        final raw = await _fetchList(
          '/api/v1/series/$cleanCategory',
          query: <String, dynamic>{'page': safePage},
        );
        final items = raw
            .map(SearchAnimeItem.fromJson)
            .where((item) => item.animeId.isNotEmpty)
            .toList(growable: false);
        return PaginatedAnimeResult<SearchAnimeItem>(
          items: items,
          pagination: PaginationInfo.fromPage(
            safePage,
            items.length,
            pageSize: pageSize,
          ),
        );
      },
    );
  }

  /// Searches anime via `GET /api/v1/series?search={keyword}&page={page}`.
  Future<PaginatedAnimeResult<SearchAnimeItem>> searchAnime(
    String keyword, {
    int page = 1,
    bool forceRefresh = false,
  }) async {
    final safePage = page < 1 ? 1 : page;
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return PaginatedAnimeResult<SearchAnimeItem>(
        items: const <SearchAnimeItem>[],
        pagination: PaginationInfo.fromPage(safePage, 0, pageSize: pageSize),
      );
    }

    final normalizedKey = trimmed.toLowerCase();
    final cacheKey = 'av:search:$normalizedKey:$safePage';
    return cached(
      key: cacheKey,
      forceRefresh: forceRefresh,
      loader: () async {
        final raw = await _fetchList(
          '/api/v1/series',
          query: <String, dynamic>{'search': trimmed, 'page': safePage},
        );
        final items = raw
            .map(SearchAnimeItem.fromJson)
            .where((item) => item.animeId.isNotEmpty)
            .toList(growable: false);
        return PaginatedAnimeResult<SearchAnimeItem>(
          items: items,
          pagination: PaginationInfo.fromPage(
            safePage,
            items.length,
            pageSize: pageSize,
          ),
        );
      },
    );
  }

  /// Aggregates the genre catalogue from series payloads (the backend exposes
  /// genres inline instead of a dedicated `/genre` endpoint).
  Future<List<GenreItem>> getGenres({bool forceRefresh = false}) {
    return cached(
      key: 'av:genres',
      forceRefresh: forceRefresh,
      loader: () async {
        final batches = await Future.wait(<Future<List<Map<String, dynamic>>>>[
          _fetchList('/api/v1/series/recommendation', query: const {'page': 1}),
          _fetchList('/api/v1/series/trending', query: const {'page': 1}),
          _fetchList('/api/v1/series/ongoing', query: const {'page': 1}),
          _fetchList('/api/v1/series/movie', query: const {'page': 1}),
          _fetchList(
            '/api/v1/series',
            query: const <String, dynamic>{'sort': 'desc', 'page': 1},
          ),
          _fetchList(
            '/api/v1/series',
            query: const <String, dynamic>{'sort': 'desc', 'page': 2},
          ),
        ]);

        final names = <String>{..._discoveredGenres.values};
        for (final batch in batches) {
          for (final item in batch) {
            for (final genre in readStringList(item, 'genre')) {
              names.add(genre);
            }
          }
        }
        final sorted = names.toList()..sort();
        return sorted
            .map(GenreItem.fromName)
            .toList(growable: false);
      },
    );
  }

  /// Fetches paginated anime filtered by genre
  /// (`GET /api/v1/series?genre={name}&page={page}`).
  Future<PaginatedAnimeResult<SearchAnimeItem>> getGenreAnime(
    String genreId, {
    int page = 1,
    bool forceRefresh = false,
  }) async {
    final safePage = page < 1 ? 1 : page;
    final cleanGenre = genreId.trim();
    final cacheKey = 'av:genre:$cleanGenre:$safePage';
    return cached(
      key: cacheKey,
      forceRefresh: forceRefresh,
      loader: () async {
        final resolvedName = await _resolveGenreName(cleanGenre);
        final raw = await _fetchList(
          '/api/v1/series',
          query: <String, dynamic>{'genre': resolvedName, 'page': safePage},
        );
        final items = raw
            .map(SearchAnimeItem.fromJson)
            .where((item) => item.animeId.isNotEmpty)
            .toList(growable: false);
        return PaginatedAnimeResult<SearchAnimeItem>(
          items: items,
          pagination: PaginationInfo.fromPage(
            safePage,
            items.length,
            pageSize: pageSize,
          ),
        );
      },
    );
  }

  Future<String> _resolveGenreName(String genreIdOrName) async {
    if (genreIdOrName.contains(' ')) return genreIdOrName;
    final discovered = _discoveredGenres[genreIdOrName];
    if (discovered != null && discovered.isNotEmpty) return discovered;
    try {
      final genres = await getGenres();
      for (final genre in genres) {
        if (genre.genreId == genreIdOrName) return genre.title;
      }
    } catch (_) {
      // Fall through to using the raw value.
    }
    return genreIdOrName;
  }

  /// Fetches series detail + full episode list (`GET /api/v1/series/{slug}`).
  Future<AnimeDetail> getAnimeDetail(
    String animeId, {
    bool forceRefresh = false,
  }) {
    final cleanId = _normalizeSlug(animeId);
    final cacheKey = 'av:series:$cleanId';
    return cached(
      key: cacheKey,
      forceRefresh: forceRefresh,
      loader: () async {
        final data = await client.getData(
          '/api/v1/series/${Uri.encodeComponent(cleanId)}',
        );
        final detail = AnimeDetail.fromJson(
          asJsonMap(data),
          fallbackAnimeId: cleanId,
        );
        for (final genre in detail.genres) {
          if (genre.genreId.isNotEmpty && genre.title.isNotEmpty) {
            _discoveredGenres[genre.genreId] = genre.title;
          }
        }
        return detail;
      },
    );
  }

  /// Fetches streaming data for an episode (`GET /api/v1/episodes/{id}`) and
  /// combines it with the parent series detail for episode navigation.
  Future<EpisodeDetail> getEpisodeDetail(
    String episodeId, {
    bool forceRefresh = false,
  }) {
    final cleanId = episodeId.trim();
    final cacheKey = 'av:episode:$cleanId';
    return cached(
      key: cacheKey,
      forceRefresh: forceRefresh,
      loader: () async {
        final episodeData = asJsonMap(
          await client.getData(
            '/api/v1/episodes/${Uri.encodeComponent(cleanId)}',
          ),
        );
        final seriesMap = asJsonMap(episodeData['series']);
        final seriesSlug = _normalizeSlug(readString(seriesMap, 'url'));

        final AnimeDetail series;
        if (seriesSlug.isNotEmpty) {
          series = await getAnimeDetail(
            seriesSlug,
            forceRefresh: forceRefresh,
          );
        } else {
          series = AnimeDetail.fromJson(seriesMap);
        }

        var episodeList = series.episodeList;
        final currentIndex = episodeList.indexWhere(
          (item) => item.episodeId == cleanId,
        );
        if (episodeList.isEmpty) {
          final label = readNullableString(episodeData, 'episode') ?? '';
          episodeList = <EpisodeItem>[
            EpisodeItem(
              episodeId: cleanId,
              title: label.isEmpty ? 'Episode' : 'Episode $label',
              episodeUrl: readNullableString(episodeData, 'url'),
            ),
          ];
        }

        return EpisodeDetail.fromAnimeVerse(
          episodeJson: episodeData,
          series: series,
          episodeList: episodeList,
          currentIndex: currentIndex,
        );
      },
    );
  }

  /// AnimeLovers returns direct MP4/download URLs in the episode payload, so
  /// resolving a mirror is a no-op (kept for call-site compatibility).
  Future<String> getServerUrl(String serverId) async {
    final cleanId = serverId.trim();
    if (cleanId.startsWith('http://') || cleanId.startsWith('https://')) {
      return cleanId;
    }
    throw AppApiException.parsing(
      technicalMessage: 'Server mirror is not a direct URL: $cleanId',
    );
  }

  void _recordGenresFromRaw(List<Map<String, dynamic>> raw) {
    for (final item in raw) {
      for (final genre in readStringList(item, 'genre')) {
        final parsed = GenreItem.fromName(genre);
        if (parsed.genreId.isNotEmpty && parsed.title.isNotEmpty) {
          _discoveredGenres[parsed.genreId] = parsed.title;
        }
      }
    }
  }

  Future<List<Map<String, dynamic>>> _fetchList(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    final root = await client.getJson(path, queryParameters: query);
    final data = root['data'];
    List<Map<String, dynamic>> items = const <Map<String, dynamic>>[];
    if (data is List) {
      items = data.map(asJsonMap).toList(growable: false);
    } else if (data is Map) {
      final map = asJsonMap(data);
      for (final key in const <String>['items', 'animeList', 'results']) {
        final nested = map[key];
        if (nested is List) {
          items = nested.map(asJsonMap).toList(growable: false);
          break;
        }
      }
    }
    _recordGenresFromRaw(items);
    return items;
  }

  String _normalizeSlug(String raw) {
    var value = raw.trim();
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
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
}
