import '../../core/network/animeverse_client.dart';
import '../../core/network/api_exception.dart';
import '../../core/network/memory_ttl_cache.dart';
import '../../core/utils/anime_text_utils.dart';
import '../../core/utils/defensive_json.dart';
import '../models/anime_models.dart';

/// Repository for the AnimeLovers V3 API (`https://api.animeverse.id/api/v1`).
///
/// All calls go through [AnimeVerseClient] which handles the X25519 handshake
/// and AES-256-CBC `Salted__` transport encryption. A 5-minute in-memory TTL
/// cache plus in-flight request deduplication keeps catalog/detail responses
/// fast and lightweight.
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

  /// In-flight request deduplication keyed by cache key.
  final Map<String, Future<dynamic>> _inFlight = <String, Future<dynamic>>{};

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

  /// Fetches ongoing anime released within the last 7 days using
  /// `/api/v1/series?status=Ongoing&sort=desc` (which includes exact `updated`
  /// Unix timestamps for reliable day-by-day grouping).
  Future<List<OngoingAnimeItem>> getOngoingLastWeek({
    bool forceRefresh = false,
    DateTime? now,
  }) {
    return cached(
      key: 'av:ongoing_week',
      forceRefresh: forceRefresh,
      loader: () async {
        final refNow = now ?? DateTime.now();
        final todayStart = DateTime(refNow.year, refNow.month, refNow.day);
        final cutoff = todayStart.subtract(const Duration(days: 6));
        final collected = <OngoingAnimeItem>[];
        final seenIds = <String>{};

        for (var page = 1; page <= 12; page++) {
          final raw = await _fetchList(
            '/api/v1/series',
            query: <String, dynamic>{
              'status': 'Ongoing',
              'sort': 'desc',
              'page': page,
            },
          );
          if (raw.isEmpty) break;

          var sawOlderThanCutoff = false;
          for (final entry in raw) {
            final item = OngoingAnimeItem.fromJson(entry);
            if (item.animeId.isEmpty || !seenIds.add(item.animeId)) continue;
            final updatedAt = item.updatedAt;
            if (updatedAt != null) {
              final day = DateTime(
                updatedAt.year,
                updatedAt.month,
                updatedAt.day,
              );
              if (day.isBefore(cutoff)) {
                sawOlderThanCutoff = true;
                continue;
              }
            }
            collected.add(item);
          }

          if (sawOlderThanCutoff || raw.length < pageSize) break;
        }

        // If the backend has no ongoing releases in the last 7 calendar days,
        // still return page 1 items so the user never sees a blank page.
        if (collected.isEmpty) {
          final fallback = await _fetchList(
            '/api/v1/series',
            query: const <String, dynamic>{
              'status': 'Ongoing',
              'sort': 'desc',
              'page': 1,
            },
          );
          return fallback
              .map(OngoingAnimeItem.fromJson)
              .where((item) => item.animeId.isNotEmpty)
              .toList(growable: false);
        }

        collected.sort((a, b) {
          final da = a.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          final db = b.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
          return db.compareTo(da);
        });
        return List<OngoingAnimeItem>.unmodifiable(collected);
      },
    );
  }

  /// Fetches Top 30 trending anime. Since the backend caps `/series/trending`
  /// at 20 items per call, supplements deduplicated high-rated/recent entries
  /// from `/series/recommendation` and `/series?sort=desc`.
  Future<List<SearchAnimeItem>> getTrendingTop30({
    bool forceRefresh = false,
  }) {
    return cached(
      key: 'av:trending:top30',
      forceRefresh: forceRefresh,
      loader: () async {
        final seen = <String>{};
        final items = <SearchAnimeItem>[];

        void addAll(List<Map<String, dynamic>> raw) {
          for (final entry in raw) {
            if (items.length >= 30) return;
            final item = SearchAnimeItem.fromJson(entry);
            if (item.animeId.isNotEmpty && seen.add(item.animeId)) {
              items.add(item);
            }
          }
        }

        final primary = await _fetchList(
          '/api/v1/series/trending',
          query: const <String, dynamic>{'page': 1},
        );
        addAll(primary);

        if (items.length < 30) {
          final page2 = await _fetchList(
            '/api/v1/series/trending',
            query: const <String, dynamic>{'page': 2},
          );
          addAll(page2);
        }

        if (items.length < 30) {
          final extras = await Future.wait(<Future<List<Map<String, dynamic>>>>[
            _fetchList(
              '/api/v1/series/recommendation',
              query: const <String, dynamic>{'page': 1},
            ),
            _fetchList(
              '/api/v1/series',
              query: const <String, dynamic>{'sort': 'desc', 'page': 1},
            ),
          ]);
          for (final batch in extras) {
            addAll(batch);
          }
        }

        return List<SearchAnimeItem>.unmodifiable(items);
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

  /// Fetches paginated movies from `/api/v1/series?type=Movie` (rich metadata:
  /// score, release date, genres) with client-side filter/sort support.
  Future<PaginatedAnimeResult<SearchAnimeItem>> getMovies({
    String? genre,
    int? year,
    String sort = 'newest',
    int page = 1,
    bool forceRefresh = false,
  }) {
    return browseAnime(
      genres: (genre != null && genre.trim().isNotEmpty)
          ? <String>[genre.trim()]
          : const <String>[],
      format: 'Movie',
      year: year,
      sort: sort,
      page: page,
      forceRefresh: forceRefresh,
    );
  }

  /// Flexible browse/filter query for Explore & Movie screens.
  ///
  /// Supported [sort] values:
  /// `latest_episode`, `popular`, `rating`, `az`, `za`, `newest`, `oldest`.
  Future<PaginatedAnimeResult<SearchAnimeItem>> browseAnime({
    List<String> genres = const <String>[],
    String? status,
    String? format,
    String? contentType, // 'anime' | 'donghua' | null
    int? year,
    String? season,
    String sort = 'latest_episode',
    int page = 1,
    bool forceRefresh = false,
  }) {
    final safePage = page < 1 ? 1 : page;
    final cleanGenres = genres
        .map((g) => g.trim())
        .where((g) => g.isNotEmpty)
        .toList()
      ..sort();
    final cacheKey = 'av:browse:${cleanGenres.join(",")}|$status|$format|'
        '$contentType|$year|$season|$sort|$safePage';

    return cached(
      key: cacheKey,
      forceRefresh: forceRefresh,
      loader: () async {
        final useTrending = sort == 'popular' &&
            cleanGenres.isEmpty &&
            status == null &&
            format == null &&
            contentType == null &&
            year == null &&
            season == null;

        if (useTrending) {
          if (safePage > 1) {
            return PaginatedAnimeResult<SearchAnimeItem>(
              items: const <SearchAnimeItem>[],
              pagination: PaginationInfo.fromPage(safePage, 0, pageSize: pageSize),
            );
          }
          final top = await getTrendingTop30(forceRefresh: forceRefresh);
          return PaginatedAnimeResult<SearchAnimeItem>(
            items: top,
            pagination: PaginationInfo(
              currentPage: 1,
              hasPrevPage: false,
              hasNextPage: false,
            ),
          );
        }

        final query = <String, dynamic>{'page': safePage};
        if (cleanGenres.isNotEmpty) {
          query['genre'] = await _resolveGenreName(cleanGenres.first);
        }
        if (status != null && status.isNotEmpty) {
          query['status'] = status;
        }
        if (contentType == 'donghua') {
          query['type'] = 'Donghua';
        } else if (format != null && format.isNotEmpty) {
          query['type'] = format;
        }
        query['sort'] = sort == 'oldest' ? 'asc' : 'desc';

        final raw = await _fetchList('/api/v1/series', query: query);
        var items = raw
            .map(SearchAnimeItem.fromJson)
            .where((item) => item.animeId.isNotEmpty)
            .toList();

        // Client-side refinements for multi-genre, format+donghua, year, season.
        items = _applyBrowseFilters(
          items,
          genres: cleanGenres,
          format: format,
          contentType: contentType,
          year: year,
          season: season,
        );

        _sortBrowseItems(items, sort);

        return PaginatedAnimeResult<SearchAnimeItem>(
          items: List<SearchAnimeItem>.unmodifiable(items),
          pagination: PaginationInfo.fromPage(
            safePage,
            raw.length,
            pageSize: pageSize,
          ),
        );
      },
    );
  }

  List<SearchAnimeItem> _applyBrowseFilters(
    List<SearchAnimeItem> source, {
    required List<String> genres,
    String? format,
    String? contentType,
    int? year,
    String? season,
  }) {
    final lowerGenres = genres.map((g) => g.toLowerCase()).toList();
    final lowerFormat = format?.trim().toLowerCase();
    final lowerSeason = season?.trim().toLowerCase();

    return source.where((item) {
      if (contentType == 'anime' && item.contentType != AnimeContentType.anime) {
        return false;
      }
      if (contentType == 'donghua' &&
          item.contentType != AnimeContentType.donghua) {
        return false;
      }
      if (lowerFormat != null && lowerFormat.isNotEmpty) {
        final itemType = (item.type ?? '').toLowerCase();
        if (lowerFormat == 'series' || lowerFormat == 'tv') {
          if (itemType != 'tv' && itemType != 'series') return false;
        } else if (!itemType.contains(lowerFormat)) {
          return false;
        }
      }
      if (lowerGenres.length > 1) {
        final itemGenreSet =
            item.genres.map((g) => g.title.toLowerCase()).toSet();
        final slugSet = item.genres.map((g) => g.genreId.toLowerCase()).toSet();
        for (final required in lowerGenres) {
          if (!itemGenreSet.contains(required) && !slugSet.contains(required)) {
            return false;
          }
        }
      }
      if (year != null) {
        final itemYear = item.releaseYear;
        if (year == -1) {
          if (itemYear == null || itemYear >= 2000) return false;
        } else if (itemYear != year) {
          return false;
        }
      }
      if (lowerSeason != null && lowerSeason.isNotEmpty) {
        final itemSeason = (item.releaseSeason ?? '').toLowerCase();
        if (itemSeason != lowerSeason) return false;
      }
      return true;
    }).toList();
  }

  void _sortBrowseItems(List<SearchAnimeItem> items, String sort) {
    switch (sort) {
      case 'rating':
        items.sort((a, b) => b.scoreValue.compareTo(a.scoreValue));
      case 'az':
        items.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
      case 'za':
        items.sort(
          (a, b) => b.title.toLowerCase().compareTo(a.title.toLowerCase()),
        );
      case 'newest':
        items.sort((a, b) {
          final da = a.releaseDate ?? DateTime.fromMillisecondsSinceEpoch(0);
          final db = b.releaseDate ?? DateTime.fromMillisecondsSinceEpoch(0);
          return db.compareTo(da);
        });
      case 'oldest':
        items.sort((a, b) {
          final da = a.releaseDate ?? DateTime(9999);
          final db = b.releaseDate ?? DateTime(9999);
          return da.compareTo(db);
        });
      case 'popular':
        items.sort((a, b) => b.scoreValue.compareTo(a.scoreValue));
      case 'latest_episode':
      default:
        // Keep backend recency order.
        break;
    }
  }

  /// Fetches up to 5 personalized recommendations based on the user's last
  /// watched anime (combining related titles + same genre matches).
  Future<List<CompletedAnimeItem>> getRecommendationsForAnime(
    String animeId, {
    int limit = 5,
    bool forceRefresh = false,
  }) {
    final cleanId = _normalizeSlug(animeId);
    if (cleanId.isEmpty) return Future.value(const <CompletedAnimeItem>[]);

    return cached(
      key: 'av:rec_for:$cleanId:$limit',
      forceRefresh: forceRefresh,
      loader: () async {
        final seen = <String>{cleanId};
        final result = <CompletedAnimeItem>[];

        final detail = await getAnimeDetail(cleanId);
        for (final rel in detail.recommendedAnimeList) {
          if (result.length >= limit) break;
          if (rel.animeId.isNotEmpty && seen.add(rel.animeId)) {
            result.add(
              CompletedAnimeItem(
                animeId: rel.animeId,
                title: rel.title,
                poster: rel.poster,
                status: 'Terkait',
              ),
            );
          }
        }

        if (result.length < limit && detail.genres.isNotEmpty) {
          final genreResult = await getGenreAnime(
            detail.genres.first.title,
            page: 1,
          );
          for (final item in genreResult.items) {
            if (result.length >= limit) break;
            if (item.animeId.isNotEmpty && seen.add(item.animeId)) {
              result.add(
                CompletedAnimeItem(
                  animeId: item.animeId,
                  title: item.title,
                  poster: item.poster,
                  episodes: item.episodes,
                  score: item.score,
                  lastReleaseDate: item.genres.isNotEmpty
                      ? item.genres.first.title
                      : detail.genres.first.title,
                  type: item.type,
                  status: item.status,
                  rilis: item.rilis,
                  genres: item.genres,
                ),
              );
            }
          }
        }

        return List<CompletedAnimeItem>.unmodifiable(result);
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
        final names = <String>{..._discoveredGenres.values};
        if (forceRefresh || names.length < 18) {
          final batches =
              await Future.wait(<Future<List<Map<String, dynamic>>>>[
            _fetchList('/api/v1/series/trending', query: const {'page': 1}),
            _fetchList('/api/v1/series/recommendation', query: const {'page': 1}),
            _fetchList(
              '/api/v1/series',
              query: const <String, dynamic>{'sort': 'desc', 'page': 1},
            ),
            _fetchList(
              '/api/v1/series',
              query: const <String, dynamic>{'sort': 'desc', 'page': 2},
            ),
          ]);
          for (final batch in batches) {
            for (final item in batch) {
              for (final genre in readStringList(item, 'genre')) {
                names.add(genre);
              }
            }
          }
        }
        final sorted = names.toList()..sort();
        return sorted.map(GenreItem.fromName).toList(growable: false);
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

  /// Fetches opening/ending skip timestamps for an episode. Fails softly to `null`.
  Future<EpisodeSkipTimes?> getEpisodeSkipTimes(
    String episodeId, {
    bool forceRefresh = false,
  }) async {
    final cleanId = episodeId.trim();
    if (cleanId.isEmpty) return null;
    try {
      return await cached<EpisodeSkipTimes?>(
        key: 'av:skip:$cleanId',
        forceRefresh: forceRefresh,
        loader: () async {
          final data = await client.getData(
            '/api/v1/episodes/${Uri.encodeComponent(cleanId)}/skip-times',
          );
          if (data is! Map) return null;
          final parsed = EpisodeSkipTimes.fromJson(asJsonMap(data));
          return parsed.hasAny ? parsed : null;
        },
      );
    } catch (_) {
      return null;
    }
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
      final existing = _inFlight[key];
      if (existing != null) {
        return await existing as T;
      }
    }

    final future = loader();
    _inFlight[key] = future;
    try {
      final result = await future;
      cache.set<T>(key, result, cacheTtl);
      return result;
    } finally {
      if (identical(_inFlight[key], future)) {
        _inFlight.remove(key);
      }
    }
  }
}
