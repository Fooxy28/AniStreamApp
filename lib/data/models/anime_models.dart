/// Immutable data models for the AnimeLovers V3 API (`api.animeverse.id`).
///
/// The backend returns `{success, message, data, timestamp}` envelopes where
/// every body is encrypted (OpenSSL `Salted__` AES-256-CBC). Models expose the
/// same UI-facing field names the screens already consume while normalising
/// backend naming (`judul`, `cover`, `url` slug, `total_episode`, `genre`, ...).
library;

import '../../core/utils/anime_text_utils.dart';
import '../../core/utils/defensive_json.dart';

/// Removes trailing slashes from a series/episode slug.
String _cleanSlug(String raw) {
  var value = raw.trim();
  while (value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }
  return value;
}

String _slugFrom(Map<String, dynamic> json) => _cleanSlug(
      readString(json, 'url', aliases: const <String>['animeId', 'slug']),
    );

/// Strips placeholder strings such as `"N/A"`, `"-"`, or `"null"`.
String? _cleanMeta(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final lower = trimmed.toLowerCase();
  if (lower == 'n/a' || lower == 'null' || lower == '-') return null;
  return trimmed;
}

/// Parses an episode count from `total_episode`, `last_ch`, or a numeric list.
String? _episodeCountFrom(Map<String, dynamic> json) {
  final total = parseEpisodesCount(json['total_episode']);
  if (total != null) return total;

  final lastChapter = readNullableString(json, 'last_ch');
  if (lastChapter != null) {
    final match = RegExp(r'([0-9]+(?:\.[0-9]+)?)').firstMatch(lastChapter);
    if (match != null) return match.group(1);
  }

  final rawEpisodes = json['episodes'];
  if (rawEpisodes is List) {
    return rawEpisodes.length.toString();
  }
  return parseEpisodesCount(rawEpisodes);
}

/// Parses `genre` (list of names) into [GenreItem]s.
List<GenreItem> _genresFrom(Map<String, dynamic> json) {
  final raw = readList(
    json,
    'genre',
    aliases: const <String>['genreList', 'genres'],
  );
  final result = <GenreItem>[];
  for (final item in raw) {
    if (item is String) {
      final name = item.trim();
      if (name.isNotEmpty) result.add(GenreItem.fromName(name));
    } else if (item is Map) {
      final genre = GenreItem.fromJson(asJsonMap(item));
      if (genre.title.isNotEmpty) result.add(genre);
    }
  }
  return List<GenreItem>.unmodifiable(result);
}

/// Formats a Unix epoch (seconds or milliseconds, number or string) as
/// `yyyy-MM-dd`.
String? formatAnimeVerseTimestamp(dynamic value) {
  final date = parseUnixTimestamp(value);
  if (date == null) return null;
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

/// Time window (seconds) for skipping opening (`op`) or ending (`ed`).
class SkipWindow {
  const SkipWindow({
    required this.startSeconds,
    required this.endSeconds,
  });

  final double startSeconds;
  final double endSeconds;

  bool contains(double seconds) =>
      seconds >= startSeconds && seconds < endSeconds;

  static SkipWindow? fromDynamic(dynamic raw) {
    if (raw == null || raw is! Map) return null;
    final map = asJsonMap(raw);
    double? readSec(List<String> keys) {
      for (final key in keys) {
        final v = map[key];
        if (v is num) return v.toDouble();
        if (v is String) {
          final parsed = double.tryParse(v.trim());
          if (parsed != null) return parsed;
        }
      }
      return null;
    }

    final start = readSec(const <String>[
      'start',
      'start_time',
      'startTime',
      'begin',
      'from',
    ]);
    final end = readSec(const <String>[
      'end',
      'end_time',
      'endTime',
      'stop',
      'to',
    ]);
    if (start == null || end == null || end <= start) return null;
    return SkipWindow(startSeconds: start, endSeconds: end);
  }
}

/// Opening & ending skip timestamps from `/api/v1/episodes/{id}/skip-times`.
class EpisodeSkipTimes {
  const EpisodeSkipTimes({
    this.op,
    this.ed,
    this.isEstimated = false,
  });

  final SkipWindow? op;
  final SkipWindow? ed;
  final bool isEstimated;

  bool get hasAny => op != null || ed != null;

  factory EpisodeSkipTimes.fromJson(Map<String, dynamic> json) {
    final op = SkipWindow.fromDynamic(json['op'] ?? json['opening']);
    final ed = SkipWindow.fromDynamic(json['ed'] ?? json['ending'] ?? json['outro']);
    return EpisodeSkipTimes(op: op, ed: ed, isEstimated: false);
  }
}

/// Home screen aggregate data containing all AnimeLovers catalog sections.
class HomeData {
  const HomeData({
    required this.ongoing,
    required this.trending,
    required this.movies,
    required this.recommendations,
  });

  final List<OngoingAnimeItem> ongoing;
  final List<CompletedAnimeItem> trending;
  final List<CompletedAnimeItem> movies;
  final List<CompletedAnimeItem> recommendations;
}

/// Series card from `/api/v1/series/ongoing` or `/api/v1/series?status=Ongoing`.
class OngoingAnimeItem {
  const OngoingAnimeItem({
    required this.animeId,
    required this.title,
    required this.poster,
    this.episodes,
    this.releaseDay,
    this.latestReleaseDate,
    this.updatedAt,
    this.type,
    this.score,
    this.genres = const <GenreItem>[],
  });

  final String animeId;
  final String title;
  final String poster;
  final String? episodes;
  final String? releaseDay;
  final String? latestReleaseDate;
  final DateTime? updatedAt;
  final String? type;
  final String? score;
  final List<GenreItem> genres;

  AnimeContentType get contentType => detectContentType(
        type: type,
        genres: genres.map((g) => g.title),
        title: title,
        animeId: animeId,
      );

  factory OngoingAnimeItem.fromJson(Map<String, dynamic> json) {
    final lastUp = readNullableString(
      json,
      'last_up',
      aliases: const <String>['latestReleaseDate', 'lastReleaseDate'],
    );
    final updated = json['updated'] ?? json['time_update'];
    // Only derive a weekday label from a real timestamp (never from "Baru di Upload").
    final updatedAt = parseUnixTimestamp(updated);
    return OngoingAnimeItem(
      animeId: _slugFrom(json),
      title: readString(json, 'judul', aliases: const <String>['title']),
      poster: readString(json, 'cover', aliases: const <String>['poster']),
      episodes: _episodeCountFrom(json),
      releaseDay: updatedAt != null ? indonesianDayLabel(updatedAt) : null,
      latestReleaseDate: _cleanMeta(lastUp) ?? formatAnimeVerseTimestamp(updated),
      updatedAt: updatedAt,
      type: _cleanMeta(readNullableString(json, 'type')),
      score: _cleanMeta(readNullableString(json, 'score')),
      genres: _genresFrom(json),
    );
  }
}

/// Completed/trending/movie/recommendation card parsed from AnimeLovers lists.
class CompletedAnimeItem {
  const CompletedAnimeItem({
    required this.animeId,
    required this.title,
    required this.poster,
    this.episodes,
    this.score,
    this.lastReleaseDate,
    this.type,
    this.status,
    this.rilis,
    this.genres = const <GenreItem>[],
    this.updatedAt,
  });

  final String animeId;
  final String title;
  final String poster;
  final String? episodes;
  final String? score;
  final String? lastReleaseDate;
  final String? type;
  final String? status;
  final String? rilis;
  final List<GenreItem> genres;
  final DateTime? updatedAt;

  AnimeContentType get contentType => detectContentType(
        type: type,
        genres: genres.map((g) => g.title),
        title: title,
        animeId: animeId,
      );

  factory CompletedAnimeItem.fromJson(Map<String, dynamic> json) {
    final updated = json['updated'] ?? json['time_update'];
    return CompletedAnimeItem(
      animeId: _slugFrom(json),
      title: readString(json, 'judul', aliases: const <String>['title']),
      poster: readString(json, 'cover', aliases: const <String>['poster']),
      episodes: _episodeCountFrom(json),
      score: _cleanMeta(readNullableString(json, 'score')),
      lastReleaseDate: _cleanMeta(
            readNullableString(
              json,
              'last_up',
              aliases: const <String>['latestReleaseDate', 'lastReleaseDate'],
            ),
          ) ??
          _cleanMeta(readNullableString(json, 'rilis')) ??
          formatAnimeVerseTimestamp(updated),
      type: _cleanMeta(readNullableString(json, 'type')),
      status: _cleanMeta(readNullableString(json, 'status')),
      rilis: _cleanMeta(
        readNullableString(json, 'rilis', aliases: const <String>['aired']),
      ),
      genres: _genresFrom(json),
      updatedAt: parseUnixTimestamp(updated),
    );
  }
}

/// Pagination metadata. AnimeLovers returns 10 items per page without a total,
/// so [hasNextPage] is inferred from a full page being returned.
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

  factory PaginationInfo.fromPage(
    int page,
    int itemCount, {
    int pageSize = 10,
  }) {
    final hasNext = itemCount >= pageSize;
    return PaginationInfo(
      currentPage: page,
      hasPrevPage: page > 1,
      prevPage: page > 1 ? page - 1 : null,
      hasNextPage: hasNext,
      nextPage: hasNext ? page + 1 : null,
    );
  }
}

/// Generic paginated list wrapper for AnimeLovers collections.
class PaginatedAnimeResult<T> {
  const PaginatedAnimeResult({
    required this.items,
    required this.pagination,
  });

  final List<T> items;
  final PaginationInfo pagination;
}

/// Genre chip (`genre` names are returned inline on series payloads).
class GenreItem {
  const GenreItem({
    required this.genreId,
    required this.title,
  });

  final String genreId;
  final String title;

  factory GenreItem.fromName(String name) {
    final title = name.trim();
    return GenreItem(
      genreId: title.toLowerCase().replaceAll(RegExp(r'\s+'), '-'),
      title: title,
    );
  }

  factory GenreItem.fromJson(Map<String, dynamic> json) {
    final title = readString(
      json,
      'title',
      aliases: const <String>['name', 'judul'],
    );
    return GenreItem(
      genreId: readString(
        json,
        'genreId',
        aliases: const <String>['slug', 'id'],
        fallback: title.toLowerCase().replaceAll(RegExp(r'\s+'), '-'),
      ),
      title: title,
    );
  }
}

/// Search / catalog / genre item parsed from `/api/v1/series` payloads.
class SearchAnimeItem {
  const SearchAnimeItem({
    required this.animeId,
    required this.title,
    required this.poster,
    this.status,
    this.score,
    this.episodes,
    this.genres = const <GenreItem>[],
    this.type,
    this.rilis,
    this.updatedAt,
  });

  final String animeId;
  final String title;
  final String poster;
  final String? status;
  final String? score;
  final String? episodes;
  final List<GenreItem> genres;
  final String? type;
  final String? rilis;
  final DateTime? updatedAt;

  AnimeContentType get contentType => detectContentType(
        type: type,
        genres: genres.map((g) => g.title),
        title: title,
        animeId: animeId,
      );

  double get scoreValue => double.tryParse((score ?? '').trim()) ?? 0.0;
  int? get releaseYear => parseReleaseYear(rilis);
  String? get releaseSeason => parseReleaseSeason(rilis);
  DateTime? get releaseDate => parseReleaseDate(rilis) ?? updatedAt;

  factory SearchAnimeItem.fromJson(Map<String, dynamic> json) {
    return SearchAnimeItem(
      animeId: _slugFrom(json),
      title: readString(json, 'judul', aliases: const <String>['title']),
      poster: readString(json, 'cover', aliases: const <String>['poster']),
      status: _cleanMeta(readNullableString(json, 'status')),
      score: _cleanMeta(readNullableString(json, 'score')),
      episodes: _episodeCountFrom(json),
      genres: _genresFrom(json),
      type: _cleanMeta(readNullableString(json, 'type')),
      rilis: _cleanMeta(
        readNullableString(json, 'rilis', aliases: const <String>['aired']),
      ),
      updatedAt: parseUnixTimestamp(json['updated'] ?? json['time_update']),
    );
  }
}

/// Episode reference in a series detail or player navigation.
class EpisodeItem {
  const EpisodeItem({
    required this.episodeId,
    required this.title,
    this.episodeUrl,
  });

  /// Numeric episode ID used by `/api/v1/episodes/{id}` and the `/watch` route.
  final String episodeId;

  /// Human readable title (e.g. `Episode 12 (End)`).
  final String title;

  /// Episode slug (`al-{seriesId}-{n}`) used by `/api/v1/episodes/lookup`.
  final String? episodeUrl;

  /// Compact display label formatted as `"Episode N"` when extractable.
  String get normalizedLabel => normalizeEpisodeLabel(title, episodeId);

  factory EpisodeItem.fromSeriesEpisode(
    Map<String, dynamic> json, {
    int fallbackIndex = 0,
  }) {
    final id = readInt(json, 'id');
    final episodeText = readNullableString(json, 'episode') ??
        readNullableString(json, 'indexEps') ??
        (fallbackIndex + 1).toString();
    return EpisodeItem(
      episodeId: id > 0 ? id.toString() : '',
      title: episodeText.startsWith('Episode')
          ? episodeText
          : 'Episode $episodeText',
      episodeUrl: readNullableString(json, 'url'),
    );
  }

  /// Builds an [EpisodeItem] whose label is normalised (e.g. for prev/next).
  factory EpisodeItem.fromLabel({
    required String episodeId,
    required String label,
    String? episodeUrl,
  }) {
    return EpisodeItem(
      episodeId: episodeId,
      title: normalizeEpisodeLabel(label, episodeId),
      episodeUrl: episodeUrl,
    );
  }
}

/// Related anime entry inside `AnimeDetail` (`related[]`).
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
      animeId: _slugFrom(json),
      title: readString(json, 'judul', aliases: const <String>['title']),
      poster: readString(json, 'cover', aliases: const <String>['poster']),
    );
  }
}

/// Full series metadata, synopsis, episodes, and related titles.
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

  AnimeContentType get contentType => detectContentType(
        type: type,
        genres: genres.map((g) => g.title),
        title: title,
        animeId: animeId,
      );

  factory AnimeDetail.fromJson(
    Map<String, dynamic> json, {
    String fallbackAnimeId = '',
  }) {
    final synopsis = readNullableString(json, 'sinopsis');
    final episodeItems = <EpisodeItem>[];
    final rawEpisodes = readList(json, 'episodes');
    for (var i = 0; i < rawEpisodes.length; i++) {
      final episode = EpisodeItem.fromSeriesEpisode(
        asJsonMap(rawEpisodes[i]),
        fallbackIndex: i,
      );
      if (episode.episodeId.isNotEmpty) episodeItems.add(episode);
    }

    final related = readList(
      json,
      'related',
      aliases: const <String>['recommendedAnimeList'],
    )
        .map((item) => RecommendedAnimeItem.fromJson(asJsonMap(item)))
        .where((rec) => rec.animeId.isNotEmpty)
        .toList(growable: false);

    final totalEpisodes = _episodeCountFrom(json);

    return AnimeDetail(
      animeId: _slugFrom(json).isEmpty
          ? _cleanSlug(fallbackAnimeId)
          : _slugFrom(json),
      title: readString(json, 'judul', aliases: const <String>['title']),
      poster: readString(json, 'cover', aliases: const <String>['poster']),
      japanese: readNullableString(
        json,
        'titleAlt',
        aliases: const <String>['japanese'],
      ),
      score: _cleanMeta(readNullableString(json, 'score')),
      producers: _cleanMeta(readNullableString(json, 'studio')),
      type: _cleanMeta(readNullableString(json, 'type')),
      status: _cleanMeta(readNullableString(json, 'status')),
      episodes: totalEpisodes,
      duration: readNullableString(json, 'duration'),
      aired: readNullableString(json, 'rilis', aliases: const <String>['aired']),
      studios: readNullableString(json, 'studio', aliases: const <String>['studios']),
      synopsisParagraphs: synopsis == null ? const <String>[] : <String>[synopsis],
      genres: _genresFrom(json),
      episodeList: List<EpisodeItem>.unmodifiable(episodeItems),
      recommendedAnimeList: related,
    );
  }
}

/// Individual streaming source inside a resolution group.
///
/// For AnimeLovers, [serverId] stores the direct MP4/download URL because the
/// backend returns playable links immediately (no separate embed resolver).
class ServerMirror {
  const ServerMirror({
    required this.title,
    required this.serverId,
  });

  final String title;
  final String serverId;
}

/// Resolution group (e.g. `480p`, `720p`) of streaming sources.
class ServerQualityGroup {
  const ServerQualityGroup({
    required this.title,
    required this.serverList,
  });

  final String title;
  final List<ServerMirror> serverList;
}

/// External/direct download mirror link.
class DownloadMirror {
  const DownloadMirror({
    required this.title,
    required this.url,
  });

  final String title;
  final String url;
}

/// Download quality group (e.g. `720p`) with mirror links ordered by priority.
class DownloadQualityGroup {
  const DownloadQualityGroup({
    required this.title,
    this.size,
    required this.urls,
  });

  final String title;
  final String? size;
  final List<DownloadMirror> urls;
}

/// Streaming episode details, resolution groups, prev/next links, downloads.
class EpisodeDetail {
  const EpisodeDetail({
    required this.episodeId,
    required this.title,
    required this.animeId,
    this.releaseTime,
    required this.defaultStreamingUrl,
    this.defaultQualityTitle,
    this.defaultServerIndex = 0,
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
  final String? defaultQualityTitle;
  final int defaultServerIndex;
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

  AnimeContentType get contentType => detectContentType(
        type: type,
        genres: genres.map((g) => g.title),
        title: title,
        animeId: animeId,
      );

  /// Priority ranking for streaming/download providers (lower is better).
  static int providerRank(int provider) {
    switch (provider) {
      case 871:
        return 0;
      case 15:
        return 1;
      case 11:
        return 2;
      case 99:
        return 3;
      default:
        return 4;
    }
  }

  /// Default priority ranking for video resolutions (lower is preferred).
  static int resolutionRank(String reso) {
    switch (reso.toLowerCase()) {
      case '720p':
        return 0;
      case '1080p':
        return 1;
      case '480p':
        return 2;
      case '360p':
        return 3;
      default:
        return 4;
    }
  }

  /// Finds the best matching quality group for [preferredResolution] (e.g. `'720p'`).
  ServerQualityGroup? findBestQualityGroup(String preferredResolution) {
    if (serverQualities.isEmpty) return null;
    final pref = preferredResolution.trim().toLowerCase();
    for (final group in serverQualities) {
      if (group.title.trim().toLowerCase() == pref) return group;
    }
    final sorted = List<ServerQualityGroup>.from(serverQualities)
      ..sort((a, b) => resolutionRank(a.title).compareTo(resolutionRank(b.title)));
    return sorted.first;
  }

  /// Finds the best matching download quality group ordered with optimal servers first.
  DownloadQualityGroup? findBestDownloadGroup(String preferredResolution) {
    if (downloadQualities.isEmpty) return null;
    final pref = preferredResolution.trim().toLowerCase();
    for (final group in downloadQualities) {
      if (group.title.trim().toLowerCase() == pref) return group;
    }
    final sorted = List<DownloadQualityGroup>.from(downloadQualities)
      ..sort((a, b) => resolutionRank(a.title).compareTo(resolutionRank(b.title)));
    return sorted.first;
  }

  /// Builds the player payload from `/api/v1/episodes/{id}` plus the parent
  /// series detail (needed for `episodeList` and prev/next navigation).
  factory EpisodeDetail.fromAnimeVerse({
    required Map<String, dynamic> episodeJson,
    required AnimeDetail series,
    required List<EpisodeItem> episodeList,
    required int currentIndex,
  }) {
    final episodeId = readString(
      episodeJson,
      'id',
      fallback: currentIndex >= 0 && currentIndex < episodeList.length
          ? episodeList[currentIndex].episodeId
          : '',
    );
    final episodeNumber = readNullableString(episodeJson, 'episode') ?? '';
    final seriesTitle = readString(
      episodeJson,
      'title',
      aliases: const <String>[],
    );
    final resolvedSeriesTitle =
        series.title.isNotEmpty ? series.title : seriesTitle;
    final label = episodeNumber.isEmpty
        ? 'Episode'
        : 'Episode $episodeNumber';

    final serverQualities = <ServerQualityGroup>[];
    final downloadQualities = <DownloadQualityGroup>[];
    final candidates = <({String reso, int providerRank, int provider, String url})>[];

    final streamGroups = readList(episodeJson, 'stream');
    for (final groupRaw in streamGroups) {
      final group = asJsonMap(groupRaw);
      final reso = readString(group, 'reso');
      final videos = readList(group, 'video_data');
      final entries = <({int rank, int code, String rawUrl, String playUrl})>[];
      for (final videoRaw in videos) {
        final video = asJsonMap(videoRaw);
        final url = readString(video, 'data');
        if (url.isEmpty) continue;
        final provide = video['provide'] ?? group['provide'];
        final providerCode = int.tryParse(provide?.toString() ?? '') ?? 0;
        final rank = providerRank(providerCode);
        final playUrl = _playbackUrl(url);
        entries.add((
          rank: rank,
          code: providerCode,
          rawUrl: url,
          playUrl: playUrl,
        ));
        candidates.add((
          reso: reso,
          providerRank: rank,
          provider: providerCode,
          url: playUrl,
        ));
      }
      if (entries.isNotEmpty) {
        // Order mirrors by provider priority so Server 1 is always optimal.
        entries.sort((a, b) {
          final rankCmp = a.rank.compareTo(b.rank);
          if (rankCmp != 0) return rankCmp;
          return a.code.compareTo(b.code);
        });
        final mirrors = <ServerMirror>[];
        final downloads = <DownloadMirror>[];
        for (var i = 0; i < entries.length; i++) {
          final labelName = 'Server ${i + 1}';
          mirrors.add(
            ServerMirror(title: labelName, serverId: entries[i].playUrl),
          );
          downloads.add(
            DownloadMirror(title: labelName, url: entries[i].rawUrl),
          );
        }
        serverQualities.add(
          ServerQualityGroup(
            title: reso.isEmpty ? 'Auto' : reso,
            serverList: List<ServerMirror>.unmodifiable(mirrors),
          ),
        );
        downloadQualities.add(
          DownloadQualityGroup(
            title: reso.isEmpty ? 'Auto' : reso,
            urls: List<DownloadMirror>.unmodifiable(downloads),
          ),
        );
      }
    }

    candidates.sort((a, b) {
      final resoCompare =
          resolutionRank(a.reso).compareTo(resolutionRank(b.reso));
      if (resoCompare != 0) return resoCompare;
      final providerCompare = a.providerRank.compareTo(b.providerRank);
      if (providerCompare != 0) return providerCompare;
      return a.provider.compareTo(b.provider);
    });

    final defaultUrl = candidates.isEmpty ? '' : candidates.first.url;
    final defaultQuality = candidates.isEmpty
        ? (serverQualities.isEmpty ? null : serverQualities.first.title)
        : (candidates.first.reso.isEmpty ? 'Auto' : candidates.first.reso);

    EpisodeItem? prev;
    EpisodeItem? next;
    if (currentIndex > 0 && currentIndex < episodeList.length) {
      prev = episodeList[currentIndex - 1];
    }
    if (currentIndex >= 0 && currentIndex + 1 < episodeList.length) {
      next = episodeList[currentIndex + 1];
    }

    final title = episodeNumber.isEmpty
        ? (resolvedSeriesTitle.isEmpty ? label : resolvedSeriesTitle)
        : (resolvedSeriesTitle.isEmpty
            ? label
            : '$resolvedSeriesTitle $label');

    return EpisodeDetail(
      episodeId: episodeId.isEmpty ? '$currentIndex' : episodeId,
      title: title,
      animeId: series.animeId,
      releaseTime: formatAnimeVerseTimestamp(episodeJson['time_update']),
      defaultStreamingUrl: defaultUrl,
      defaultQualityTitle: defaultQuality,
      defaultServerIndex: 0,
      hasPrevEpisode: prev != null,
      prevEpisode: prev,
      hasNextEpisode: next != null,
      nextEpisode: next,
      serverQualities: List<ServerQualityGroup>.unmodifiable(serverQualities),
      downloadQualities: List<DownloadQualityGroup>.unmodifiable(downloadQualities),
      duration: series.duration,
      type: series.type,
      genres: series.genres,
      episodeList: List<EpisodeItem>.unmodifiable(episodeList),
    );
  }

  /// Pixeldrain `?download` memaksa unduhan; untuk pemutaran pakai URL inline.
  static String _playbackUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return rawUrl;
    final host = uri.host.toLowerCase();
    if (host != 'pixeldrain.com' && !host.endsWith('.pixeldrain.com')) {
      return rawUrl;
    }
    final params = Map<String, String>.from(uri.queryParameters)
      ..remove('download');
    if (params.isEmpty) {
      final port = uri.hasPort ? ':${uri.port}' : '';
      return '${uri.scheme}://${uri.host}$port${uri.path}';
    }
    return uri.replace(queryParameters: params).toString();
  }
}
