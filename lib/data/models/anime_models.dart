/// Immutable data models for Otakudesu REST API and AniList GraphQL API.
library;

import '../../core/utils/anime_text_utils.dart';
import '../../core/utils/defensive_json.dart';

/// Home screen aggregate data containing ongoing and completed anime lists.
class HomeData {
  const HomeData({
    required this.ongoing,
    required this.completed,
  });

  final List<OngoingAnimeItem> ongoing;
  final List<CompletedAnimeItem> completed;

  factory HomeData.fromJson(Map<String, dynamic> json) {
    final ongoingMap = readMap(json, 'ongoing');
    final completedMap = readMap(json, 'completed');

    final ongoingList = readList(ongoingMap, 'animeList')
        .map((item) => OngoingAnimeItem.fromJson(asJsonMap(item)))
        .where((item) => item.animeId.isNotEmpty)
        .toList(growable: false);

    final completedList = readList(completedMap, 'animeList')
        .map((item) => CompletedAnimeItem.fromJson(asJsonMap(item)))
        .where((item) => item.animeId.isNotEmpty)
        .toList(growable: false);

    return HomeData(
      ongoing: ongoingList,
      completed: completedList,
    );
  }
}

/// An ongoing anime card item from `/home` or `/ongoing-anime`.
class OngoingAnimeItem {
  const OngoingAnimeItem({
    required this.animeId,
    required this.title,
    required this.poster,
    this.episodes,
    this.releaseDay,
    this.latestReleaseDate,
  });

  final String animeId;
  final String title;
  final String poster;
  final String? episodes;
  final String? releaseDay;
  final String? latestReleaseDate;

  factory OngoingAnimeItem.fromJson(Map<String, dynamic> json) {
    return OngoingAnimeItem(
      animeId: readString(json, 'animeId', aliases: const <String>['slug']),
      title: readString(json, 'title'),
      poster: readString(json, 'poster'),
      episodes: parseEpisodesCount(json['episodes']),
      releaseDay: readNullableString(json, 'releaseDay'),
      latestReleaseDate: readNullableString(
        json,
        'latestReleaseDate',
        aliases: const <String>['lastReleaseDate'],
      ),
    );
  }
}

/// A completed anime card item from `/home` or `/complete-anime`.
class CompletedAnimeItem {
  const CompletedAnimeItem({
    required this.animeId,
    required this.title,
    required this.poster,
    this.episodes,
    this.score,
    this.lastReleaseDate,
  });

  final String animeId;
  final String title;
  final String poster;
  final String? episodes;
  final String? score;
  final String? lastReleaseDate;

  factory CompletedAnimeItem.fromJson(Map<String, dynamic> json) {
    return CompletedAnimeItem(
      animeId: readString(json, 'animeId', aliases: const <String>['slug']),
      title: readString(json, 'title'),
      poster: readString(json, 'poster'),
      episodes: parseEpisodesCount(json['episodes']),
      score: readNullableString(json, 'score'),
      lastReleaseDate: readNullableString(
        json,
        'lastReleaseDate',
        aliases: const <String>['latestReleaseDate'],
      ),
    );
  }
}

/// Pagination metadata returned by paginated Otakudesu endpoints.
class PaginationInfo {
  const PaginationInfo({
    required this.currentPage,
    required this.hasPrevPage,
    this.prevPage,
    required this.hasNextPage,
    this.nextPage,
    this.totalPages,
  });

  final int currentPage;
  final bool hasPrevPage;
  final int? prevPage;
  final bool hasNextPage;
  final int? nextPage;
  final int? totalPages;

  factory PaginationInfo.fromJson(
    Map<String, dynamic>? json, {
    int fallbackPage = 1,
  }) {
    if (json == null || json.isEmpty) {
      return PaginationInfo(
        currentPage: fallbackPage,
        hasPrevPage: fallbackPage > 1,
        prevPage: fallbackPage > 1 ? fallbackPage - 1 : null,
        hasNextPage: false,
      );
    }

    final currentPage = readInt(
      json,
      'currentPage',
      fallback: fallbackPage,
    );
    final totalPages = readNullableInt(
      json,
      'totalPages',
      aliases: const <String>['lastPage'],
    );
    final hasPrev = readBool(
      json,
      'hasPrevPage',
      fallback: currentPage > 1,
    );
    final hasNext = readBool(
      json,
      'hasNextPage',
      fallback: totalPages != null && currentPage < totalPages,
    );

    return PaginationInfo(
      currentPage: currentPage,
      hasPrevPage: hasPrev,
      prevPage: readNullableInt(json, 'prevPage'),
      hasNextPage: hasNext,
      nextPage: readNullableInt(json, 'nextPage'),
      totalPages: totalPages,
    );
  }
}

/// Generic paginated list wrapper for Otakudesu anime collections.
class PaginatedAnimeResult<T> {
  const PaginatedAnimeResult({
    required this.items,
    required this.pagination,
  });

  final List<T> items;
  final PaginationInfo pagination;
}

/// Genre item returned by `/genre`, `/search`, `/anime/{id}`, and `/episode/{id}`.
class GenreItem {
  const GenreItem({
    required this.genreId,
    required this.title,
  });

  final String genreId;
  final String title;

  factory GenreItem.fromJson(Map<String, dynamic> json) {
    return GenreItem(
      genreId: readString(json, 'genreId', aliases: const <String>['slug']),
      title: readString(json, 'title'),
    );
  }
}

/// Anime item returned by `/search/{keyword}` and `/genre/{genreId}`.
class SearchAnimeItem {
  const SearchAnimeItem({
    required this.animeId,
    required this.title,
    required this.poster,
    this.status,
    this.score,
    this.episodes,
    this.genres = const <GenreItem>[],
  });

  final String animeId;
  final String title;
  final String poster;
  final String? status;
  final String? score;
  final String? episodes;
  final List<GenreItem> genres;

  factory SearchAnimeItem.fromJson(Map<String, dynamic> json) {
    final genres = readList(json, 'genreList', aliases: const <String>['genres'])
        .map((item) => GenreItem.fromJson(asJsonMap(item)))
        .where((g) => g.title.isNotEmpty)
        .toList(growable: false);

    return SearchAnimeItem(
      animeId: readString(json, 'animeId', aliases: const <String>['slug']),
      title: readString(json, 'title'),
      poster: readString(json, 'poster'),
      status: readNullableString(json, 'status'),
      score: readNullableString(json, 'score'),
      episodes: parseEpisodesCount(json['episodes']),
      genres: genres,
    );
  }
}

/// Anime entry inside a weekly release schedule day (`/schedule`).
class ScheduleAnimeItem {
  const ScheduleAnimeItem({
    required this.animeId,
    required this.title,
    required this.poster,
  });

  final String animeId;
  final String title;
  final String poster;

  factory ScheduleAnimeItem.fromJson(Map<String, dynamic> json) {
    return ScheduleAnimeItem(
      animeId: readString(json, 'slug', aliases: const <String>['animeId']),
      title: readString(json, 'title'),
      poster: readString(json, 'poster'),
    );
  }
}

/// A single weekday schedule group from `/schedule`.
class ScheduleDay {
  const ScheduleDay({
    required this.day,
    required this.animeList,
  });

  final String day;
  final List<ScheduleAnimeItem> animeList;

  factory ScheduleDay.fromJson(Map<String, dynamic> json) {
    final items = readList(
      json,
      'anime_list',
      aliases: const <String>['animeList'],
    )
        .map((item) => ScheduleAnimeItem.fromJson(asJsonMap(item)))
        .where((item) => item.animeId.isNotEmpty)
        .toList(growable: false);

    return ScheduleDay(
      day: readString(json, 'day'),
      animeList: items,
    );
  }
}

/// Episode reference item in anime detail or episode detail navigation.
class EpisodeItem {
  const EpisodeItem({
    required this.episodeId,
    required this.title,
  });

  final String episodeId;
  final String title;

  /// Compact display label formatted as `"Episode N"` when extractable.
  String get normalizedLabel => normalizeEpisodeLabel(title, episodeId);

  factory EpisodeItem.fromJson(Map<String, dynamic> json) {
    return EpisodeItem(
      episodeId: readString(json, 'episodeId', aliases: const <String>['slug']),
      title: readString(json, 'title'),
    );
  }
}

/// Recommended anime entry inside `AnimeDetail`.
class RecommendedAnimeItem {
  const RecommendedAnimeItem({
    required this.animeId,
    required this.title,
    required this.poster,
  });

  final String animeId;
  final String title;
  final String poster;

  factory RecommendedAnimeItem.fromJson(Map<String, dynamic> json) {
    return RecommendedAnimeItem(
      animeId: readString(json, 'animeId', aliases: const <String>['slug']),
      title: readString(json, 'title'),
      poster: readString(json, 'poster'),
    );
  }
}

/// Full anime metadata, synopsis, episodes, and recommendations (`/anime/{id}`).
class AnimeDetail {
  const AnimeDetail({
    required this.animeId,
    required this.title,
    required this.poster,
    this.japanese,
    this.score,
    this.producers,
    this.type,
    this.status,
    this.episodes,
    this.duration,
    this.aired,
    this.studios,
    this.synopsisParagraphs = const <String>[],
    this.genres = const <GenreItem>[],
    this.episodeList = const <EpisodeItem>[],
    this.recommendedAnimeList = const <RecommendedAnimeItem>[],
  });

  final String animeId;
  final String title;
  final String poster;
  final String? japanese;
  final String? score;
  final String? producers;
  final String? type;
  final String? status;
  final String? episodes;
  final String? duration;
  final String? aired;
  final String? studios;
  final List<String> synopsisParagraphs;
  final List<GenreItem> genres;
  final List<EpisodeItem> episodeList;
  final List<RecommendedAnimeItem> recommendedAnimeList;

  /// Joined synopsis text separated by blank lines.
  String get synopsisText => synopsisParagraphs.join('\n\n');

  factory AnimeDetail.fromJson(
    Map<String, dynamic> json, {
    String fallbackAnimeId = '',
  }) {
    final synopsisMap = readMap(json, 'synopsis');
    final paragraphs = readParagraphs(synopsisMap);

    final genres = readList(json, 'genreList', aliases: const <String>['genres'])
        .map((item) => GenreItem.fromJson(asJsonMap(item)))
        .where((g) => g.title.isNotEmpty)
        .toList(growable: false);

    final episodesList = readList(json, 'episodeList')
        .map((item) => EpisodeItem.fromJson(asJsonMap(item)))
        .where((ep) => ep.episodeId.isNotEmpty)
        .toList(growable: false);

    final recommended = readList(json, 'recommendedAnimeList')
        .map((item) => RecommendedAnimeItem.fromJson(asJsonMap(item)))
        .where((rec) => rec.animeId.isNotEmpty)
        .toList(growable: false);

    return AnimeDetail(
      animeId: readString(
        json,
        'animeId',
        aliases: const <String>['slug'],
        fallback: fallbackAnimeId,
      ),
      title: readString(json, 'title'),
      poster: readString(json, 'poster'),
      japanese: readNullableString(json, 'japanese'),
      score: readNullableString(json, 'score'),
      producers: readNullableString(json, 'producers'),
      type: readNullableString(json, 'type'),
      status: readNullableString(json, 'status'),
      episodes: parseEpisodesCount(json['episodes']),
      duration: readNullableString(json, 'duration'),
      aired: readNullableString(json, 'aired'),
      studios: readNullableString(json, 'studios'),
      synopsisParagraphs: paragraphs,
      genres: genres,
      episodeList: episodesList,
      recommendedAnimeList: recommended,
    );
  }
}

/// Individual streaming mirror server option inside a quality group.
class ServerMirror {
  const ServerMirror({
    required this.title,
    required this.serverId,
  });

  final String title;
  final String serverId;

  factory ServerMirror.fromJson(Map<String, dynamic> json) {
    return ServerMirror(
      title: readString(json, 'title'),
      serverId: readString(json, 'serverId'),
    );
  }
}

/// Resolution group (e.g. `360p`, `480p`, `720p`) of streaming mirrors.
class ServerQualityGroup {
  const ServerQualityGroup({
    required this.title,
    required this.serverList,
  });

  final String title;
  final List<ServerMirror> serverList;

  factory ServerQualityGroup.fromJson(Map<String, dynamic> json) {
    final mirrors = readList(json, 'serverList')
        .map((item) => ServerMirror.fromJson(asJsonMap(item)))
        .where((mirror) => mirror.serverId.isNotEmpty)
        .toList(growable: false);

    return ServerQualityGroup(
      title: readString(json, 'title'),
      serverList: mirrors,
    );
  }
}

/// External download mirror link.
class DownloadMirror {
  const DownloadMirror({
    required this.title,
    required this.url,
  });

  final String title;
  final String url;

  factory DownloadMirror.fromJson(Map<String, dynamic> json) {
    return DownloadMirror(
      title: readString(json, 'title'),
      url: readString(json, 'url'),
    );
  }
}

/// Download quality group (e.g. `Mp4_360p`, `Mp4_720p`) with mirror links.
class DownloadQualityGroup {
  const DownloadQualityGroup({
    required this.title,
    this.size,
    required this.urls,
  });

  final String title;
  final String? size;
  final List<DownloadMirror> urls;

  factory DownloadQualityGroup.fromJson(Map<String, dynamic> json) {
    final links = readUrls(json)
        .map((item) => DownloadMirror.fromJson(asJsonMap(item)))
        .where((link) => link.url.isNotEmpty)
        .toList(growable: false);

    return DownloadQualityGroup(
      title: readString(json, 'title'),
      size: readNullableString(json, 'size'),
      urls: links,
    );
  }
}

/// Streaming episode details, mirrors, prev/next links, and downloads (`/episode/{id}`).
class EpisodeDetail {
  const EpisodeDetail({
    required this.episodeId,
    required this.title,
    required this.animeId,
    this.releaseTime,
    required this.defaultStreamingUrl,
    required this.hasPrevEpisode,
    this.prevEpisode,
    required this.hasNextEpisode,
    this.nextEpisode,
    this.serverQualities = const <ServerQualityGroup>[],
    this.downloadQualities = const <DownloadQualityGroup>[],
    this.duration,
    this.type,
    this.genres = const <GenreItem>[],
    this.episodeList = const <EpisodeItem>[],
  });

  final String episodeId;
  final String title;
  final String animeId;
  final String? releaseTime;
  final String defaultStreamingUrl;
  final bool hasPrevEpisode;
  final EpisodeItem? prevEpisode;
  final bool hasNextEpisode;
  final EpisodeItem? nextEpisode;
  final List<ServerQualityGroup> serverQualities;
  final List<DownloadQualityGroup> downloadQualities;
  final String? duration;
  final String? type;
  final List<GenreItem> genres;
  final List<EpisodeItem> episodeList;

  /// Compact display label formatted as `"Episode N"` when extractable.
  String get normalizedLabel => normalizeEpisodeLabel(title, episodeId);

  factory EpisodeDetail.fromJson(
    Map<String, dynamic> json, {
    String fallbackEpisodeId = '',
  }) {
    final prevMap = readNullableMap(json, 'prevEpisode');
    final nextMap = readNullableMap(json, 'nextEpisode');

    final prevEp = prevMap != null ? EpisodeItem.fromJson(prevMap) : null;
    final nextEp = nextMap != null ? EpisodeItem.fromJson(nextMap) : null;

    final serverMap = readMap(json, 'server');
    final serverQualities = readQualities(serverMap)
        .map((item) => ServerQualityGroup.fromJson(asJsonMap(item)))
        .where((group) => group.serverList.isNotEmpty)
        .toList(growable: false);

    final downloadMap = readMap(json, 'downloadUrl');
    final downloadQualities = readQualities(downloadMap)
        .map((item) => DownloadQualityGroup.fromJson(asJsonMap(item)))
        .where((group) => group.urls.isNotEmpty)
        .toList(growable: false);

    final infoMap = readMap(json, 'info');
    final genres = readList(infoMap, 'genreList', aliases: const <String>['genres'])
        .map((item) => GenreItem.fromJson(asJsonMap(item)))
        .where((g) => g.title.isNotEmpty)
        .toList(growable: false);

    final episodeList = readList(infoMap, 'episodeList')
        .map((item) => EpisodeItem.fromJson(asJsonMap(item)))
        .where((ep) => ep.episodeId.isNotEmpty)
        .toList(growable: false);

    return EpisodeDetail(
      episodeId: readString(
        json,
        'episodeId',
        fallback: fallbackEpisodeId,
      ),
      title: readString(json, 'title'),
      animeId: readString(json, 'animeId'),
      releaseTime: readNullableString(json, 'releaseTime'),
      defaultStreamingUrl: readString(json, 'defaultStreamingUrl'),
      hasPrevEpisode:
          readBool(json, 'hasPrevEpisode') && (prevEp?.episodeId.isNotEmpty ?? false),
      prevEpisode: (prevEp?.episodeId.isNotEmpty ?? false) ? prevEp : null,
      hasNextEpisode:
          readBool(json, 'hasNextEpisode') && (nextEp?.episodeId.isNotEmpty ?? false),
      nextEpisode: (nextEp?.episodeId.isNotEmpty ?? false) ? nextEp : null,
      serverQualities: serverQualities,
      downloadQualities: downloadQualities,
      duration: readNullableString(infoMap, 'duration'),
      type: readNullableString(infoMap, 'type'),
      genres: genres,
      episodeList: episodeList,
    );
  }
}

/// Seasonal anime catalog item from AniList GraphQL API.
class SeasonAnimeItem {
  const SeasonAnimeItem({
    required this.id,
    required this.romajiTitle,
    this.englishTitle,
    required this.coverImage,
    this.averageScore,
    this.episodes,
    this.format,
  });

  final int id;
  final String romajiTitle;
  final String? englishTitle;
  final String coverImage;
  final int? averageScore;
  final String? episodes;
  final String? format;

  /// Preferred display title (Romaji fallback if English is unavailable).
  String get displayTitle {
    if (englishTitle != null && englishTitle!.isNotEmpty) {
      return englishTitle!;
    }
    return romajiTitle;
  }

  /// Score converted from AniList 0-100 scale to 0.0-10.0 scale (e.g. `82 -> "8.2"`).
  String? get formattedScore {
    if (averageScore == null) return null;
    return (averageScore! / 10).toStringAsFixed(1);
  }

  factory SeasonAnimeItem.fromJson(Map<String, dynamic> json) {
    final titleMap = readMap(json, 'title');
    final coverMap = readMap(json, 'coverImage');

    return SeasonAnimeItem(
      id: readInt(json, 'id'),
      romajiTitle: readString(titleMap, 'romaji'),
      englishTitle: readNullableString(titleMap, 'english'),
      coverImage: readString(coverMap, 'large', aliases: const <String>['medium']),
      averageScore: readNullableInt(json, 'averageScore'),
      episodes: parseEpisodesCount(json['episodes']),
      format: readNullableString(json, 'format'),
    );
  }
}

/// Paginated seasonal catalog response from AniList GraphQL API.
class SeasonPageResult {
  const SeasonPageResult({
    required this.items,
    required this.currentPage,
    required this.lastPage,
    required this.hasNextPage,
  });

  final List<SeasonAnimeItem> items;
  final int currentPage;
  final int lastPage;
  final bool hasNextPage;

  factory SeasonPageResult.fromJson(
    Map<String, dynamic> pageMap, {
    int fallbackPage = 1,
  }) {
    final pageInfo = readMap(pageMap, 'pageInfo');
    final mediaList = readList(pageMap, 'media')
        .map((item) => SeasonAnimeItem.fromJson(asJsonMap(item)))
        .where((item) => item.id > 0 && item.romajiTitle.isNotEmpty)
        .toList(growable: false);

    return SeasonPageResult(
      items: mediaList,
      currentPage: readInt(pageInfo, 'currentPage', fallback: fallbackPage),
      lastPage: readInt(pageInfo, 'lastPage', fallback: fallbackPage),
      hasNextPage: readBool(pageInfo, 'hasNextPage'),
    );
  }
}
