import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../utils/anime_text_utils.dart';
import '../utils/defensive_json.dart';

/// SharedPreferences key for saved anime bookmarks.
const String kBookmarksStorageKey = 'anistream_bookmarks_v1';

/// SharedPreferences key for local watch history.
const String kWatchHistoryStorageKey = 'anistream_history_v1';

/// SharedPreferences key for per-episode playback progress & watched markers.
const String kEpisodeProgressStorageKey = 'anistream_episode_progress_v1';

/// SharedPreferences key for user-configurable app settings.
const String kAppSettingsStorageKey = 'anistream_settings_v1';

/// Maximum number of watch history entries persisted locally.
const int kMaxWatchHistoryItems = 50;

/// Maximum number of episode progress entries persisted locally.
const int kMaxEpisodeProgressItems = 500;

/// Fraction threshold at which an episode is automatically marked as watched
/// (even if the user stops during the outro).
const double kWatchedThresholdFraction = 0.85;

/// A locally bookmarked anime entry ("Daftar Tonton").
class SavedBookmark {
  const SavedBookmark({
    required this.animeId,
    required this.title,
    required this.poster,
    this.status,
    this.contentType = 'anime',
    required this.savedAt,
  });

  final String animeId;
  final String title;
  final String poster;
  final String? status;
  final String contentType;
  final DateTime savedAt;

  bool get isDonghua => contentType.toLowerCase().contains('donghua');

  factory SavedBookmark.fromJson(Map<String, dynamic> json) {
    final rawSavedAt = readNullableString(json, 'savedAt');
    return SavedBookmark(
      animeId: readString(json, 'animeId'),
      title: readString(json, 'title'),
      poster: readString(json, 'poster'),
      status: readNullableString(json, 'status'),
      contentType: normalizeContentTypeKey(
        readNullableString(json, 'contentType'),
      ),
      savedAt: rawSavedAt != null
          ? (DateTime.tryParse(rawSavedAt) ??
              DateTime.fromMillisecondsSinceEpoch(0))
          : DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'animeId': animeId,
      'title': title,
      'poster': poster,
      'status': status,
      'contentType': contentType,
      'savedAt': savedAt.toIso8601String(),
    };
  }

  SavedBookmark copyWith({
    String? animeId,
    String? title,
    String? poster,
    String? status,
    String? contentType,
    DateTime? savedAt,
  }) {
    return SavedBookmark(
      animeId: animeId ?? this.animeId,
      title: title ?? this.title,
      poster: poster ?? this.poster,
      status: status ?? this.status,
      contentType: contentType ?? this.contentType,
      savedAt: savedAt ?? this.savedAt,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SavedBookmark &&
        other.animeId == animeId &&
        other.title == title &&
        other.poster == poster &&
        other.status == status &&
        other.contentType == contentType &&
        other.savedAt == savedAt;
  }

  @override
  int get hashCode =>
      Object.hash(animeId, title, poster, status, contentType, savedAt);
}

/// A locally recorded watch history entry ("Riwayat Tontonan").
class WatchHistoryItem {
  const WatchHistoryItem({
    required this.episodeId,
    required this.episodeTitle,
    required this.animeId,
    required this.animeTitle,
    required this.poster,
    this.contentType = 'anime',
    required this.watchedAt,
  });

  final String episodeId;
  final String episodeTitle;
  final String animeId;
  final String animeTitle;
  final String poster;
  final String contentType;
  final DateTime watchedAt;

  bool get isDonghua => contentType.toLowerCase().contains('donghua');

  factory WatchHistoryItem.fromJson(Map<String, dynamic> json) {
    final rawWatchedAt = readNullableString(json, 'watchedAt');
    return WatchHistoryItem(
      episodeId: readString(json, 'episodeId'),
      episodeTitle: readString(json, 'episodeTitle'),
      animeId: readString(json, 'animeId'),
      animeTitle: readString(json, 'animeTitle'),
      poster: readString(json, 'poster'),
      contentType: normalizeContentTypeKey(
        readNullableString(json, 'contentType'),
      ),
      watchedAt: rawWatchedAt != null
          ? (DateTime.tryParse(rawWatchedAt) ??
              DateTime.fromMillisecondsSinceEpoch(0))
          : DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'episodeId': episodeId,
      'episodeTitle': episodeTitle,
      'animeId': animeId,
      'animeTitle': animeTitle,
      'poster': poster,
      'contentType': contentType,
      'watchedAt': watchedAt.toIso8601String(),
    };
  }

  WatchHistoryItem copyWith({
    String? episodeId,
    String? episodeTitle,
    String? animeId,
    String? animeTitle,
    String? poster,
    String? contentType,
    DateTime? watchedAt,
  }) {
    return WatchHistoryItem(
      episodeId: episodeId ?? this.episodeId,
      episodeTitle: episodeTitle ?? this.episodeTitle,
      animeId: animeId ?? this.animeId,
      animeTitle: animeTitle ?? this.animeTitle,
      poster: poster ?? this.poster,
      contentType: contentType ?? this.contentType,
      watchedAt: watchedAt ?? this.watchedAt,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is WatchHistoryItem &&
        other.episodeId == episodeId &&
        other.episodeTitle == episodeTitle &&
        other.animeId == animeId &&
        other.animeTitle == animeTitle &&
        other.poster == poster &&
        other.contentType == contentType &&
        other.watchedAt == watchedAt;
  }

  @override
  int get hashCode => Object.hash(
        episodeId,
        episodeTitle,
        animeId,
        animeTitle,
        poster,
        contentType,
        watchedAt,
      );
}

/// Playback progress persisted per episode.
class EpisodeProgress {
  const EpisodeProgress({
    required this.episodeId,
    required this.animeId,
    required this.positionMs,
    required this.durationMs,
    this.watched = false,
    required this.updatedAt,
  });

  final String episodeId;
  final String animeId;
  final int positionMs;
  final int durationMs;
  final bool watched;
  final DateTime updatedAt;

  /// Progress ratio in `[0.0, 1.0]`.
  double get progressFraction {
    if (durationMs <= 0) return watched ? 1.0 : 0.0;
    return (positionMs / durationMs).clamp(0.0, 1.0);
  }

  /// Considered watched when explicitly flagged (e.g. reached outro) or >= 85%.
  bool get isWatched => watched || progressFraction >= kWatchedThresholdFraction;

  factory EpisodeProgress.fromJson(Map<String, dynamic> json) {
    final rawUpdatedAt = readNullableString(json, 'updatedAt');
    return EpisodeProgress(
      episodeId: readString(json, 'episodeId'),
      animeId: readString(json, 'animeId'),
      positionMs: readInt(json, 'positionMs'),
      durationMs: readInt(json, 'durationMs'),
      watched: json['watched'] == true,
      updatedAt: rawUpdatedAt != null
          ? (DateTime.tryParse(rawUpdatedAt) ??
              DateTime.fromMillisecondsSinceEpoch(0))
          : DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'episodeId': episodeId,
        'animeId': animeId,
        'positionMs': positionMs,
        'durationMs': durationMs,
        'watched': watched,
        'updatedAt': updatedAt.toIso8601String(),
      };

  EpisodeProgress copyWith({
    int? positionMs,
    int? durationMs,
    bool? watched,
    DateTime? updatedAt,
  }) {
    return EpisodeProgress(
      episodeId: episodeId,
      animeId: animeId,
      positionMs: positionMs ?? this.positionMs,
      durationMs: durationMs ?? this.durationMs,
      watched: watched ?? this.watched,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is EpisodeProgress &&
        other.episodeId == episodeId &&
        other.animeId == animeId &&
        other.positionMs == positionMs &&
        other.durationMs == durationMs &&
        other.watched == watched &&
        other.updatedAt == updatedAt;
  }

  @override
  int get hashCode => Object.hash(
        episodeId,
        animeId,
        positionMs,
        durationMs,
        watched,
        updatedAt,
      );
}

/// User-configurable playback & download settings.
class AppSettings {
  const AppSettings({
    this.autoSkipIntro = false,
    this.autoSkipOutro = false,
    this.useEstimatedSkipTimes = true,
    this.autoPlayNextEpisode = true,
    this.doubleTapSeekSeconds = 10,
    this.defaultStreamResolution = '720p',
    this.defaultDownloadResolution = '720p',
    this.downloadWifiOnly = false,
  });

  final bool autoSkipIntro;
  final bool autoSkipOutro;
  final bool useEstimatedSkipTimes;
  final bool autoPlayNextEpisode;
  final int doubleTapSeekSeconds;
  final String defaultStreamResolution;
  final String defaultDownloadResolution;
  final bool downloadWifiOnly;

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final seekSec = readInt(json, 'doubleTapSeekSeconds', fallback: 10);
    return AppSettings(
      autoSkipIntro: json['autoSkipIntro'] == true,
      autoSkipOutro: json['autoSkipOutro'] == true,
      useEstimatedSkipTimes: json['useEstimatedSkipTimes'] != false,
      autoPlayNextEpisode: json['autoPlayNextEpisode'] != false,
      doubleTapSeekSeconds:
          const <int>[5, 10, 15, 30].contains(seekSec) ? seekSec : 10,
      defaultStreamResolution: readString(
        json,
        'defaultStreamResolution',
        fallback: '720p',
      ),
      defaultDownloadResolution: readString(
        json,
        'defaultDownloadResolution',
        fallback: '720p',
      ),
      downloadWifiOnly: json['downloadWifiOnly'] == true,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'autoSkipIntro': autoSkipIntro,
        'autoSkipOutro': autoSkipOutro,
        'useEstimatedSkipTimes': useEstimatedSkipTimes,
        'autoPlayNextEpisode': autoPlayNextEpisode,
        'doubleTapSeekSeconds': doubleTapSeekSeconds,
        'defaultStreamResolution': defaultStreamResolution,
        'defaultDownloadResolution': defaultDownloadResolution,
        'downloadWifiOnly': downloadWifiOnly,
      };

  AppSettings copyWith({
    bool? autoSkipIntro,
    bool? autoSkipOutro,
    bool? useEstimatedSkipTimes,
    bool? autoPlayNextEpisode,
    int? doubleTapSeekSeconds,
    String? defaultStreamResolution,
    String? defaultDownloadResolution,
    bool? downloadWifiOnly,
  }) {
    return AppSettings(
      autoSkipIntro: autoSkipIntro ?? this.autoSkipIntro,
      autoSkipOutro: autoSkipOutro ?? this.autoSkipOutro,
      useEstimatedSkipTimes:
          useEstimatedSkipTimes ?? this.useEstimatedSkipTimes,
      autoPlayNextEpisode: autoPlayNextEpisode ?? this.autoPlayNextEpisode,
      doubleTapSeekSeconds: doubleTapSeekSeconds ?? this.doubleTapSeekSeconds,
      defaultStreamResolution:
          defaultStreamResolution ?? this.defaultStreamResolution,
      defaultDownloadResolution:
          defaultDownloadResolution ?? this.defaultDownloadResolution,
      downloadWifiOnly: downloadWifiOnly ?? this.downloadWifiOnly,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AppSettings &&
        other.autoSkipIntro == autoSkipIntro &&
        other.autoSkipOutro == autoSkipOutro &&
        other.useEstimatedSkipTimes == useEstimatedSkipTimes &&
        other.autoPlayNextEpisode == autoPlayNextEpisode &&
        other.doubleTapSeekSeconds == doubleTapSeekSeconds &&
        other.defaultStreamResolution == defaultStreamResolution &&
        other.defaultDownloadResolution == defaultDownloadResolution &&
        other.downloadWifiOnly == downloadWifiOnly;
  }

  @override
  int get hashCode => Object.hash(
        autoSkipIntro,
        autoSkipOutro,
        useEstimatedSkipTimes,
        autoPlayNextEpisode,
        doubleTapSeekSeconds,
        defaultStreamResolution,
        defaultDownloadResolution,
        downloadWifiOnly,
      );
}

/// `SharedPreferences`-backed local storage for bookmarks, watch history,
/// episode progress, and settings.
class LocalLibraryStore {
  LocalLibraryStore(this._prefs);

  final SharedPreferences _prefs;

  /// Returns all bookmarks sorted newest [SavedBookmark.savedAt] first.
  List<SavedBookmark> getBookmarks() {
    final raw = _prefs.getString(kBookmarksStorageKey);
    if (raw == null || raw.isEmpty) {
      return const <SavedBookmark>[];
    }

    try {
      final decoded = jsonDecode(raw);
      final items = asJsonList(decoded)
          .map((entry) => SavedBookmark.fromJson(asJsonMap(entry)))
          .where((item) => item.animeId.isNotEmpty)
          .toList();
      items.sort((a, b) => b.savedAt.compareTo(a.savedAt));
      return List<SavedBookmark>.unmodifiable(items);
    } on FormatException {
      return const <SavedBookmark>[];
    }
  }

  /// Returns `true` if [animeId] is currently in bookmarks.
  bool isBookmarked(String animeId) {
    if (animeId.isEmpty) return false;
    return getBookmarks().any((item) => item.animeId == animeId);
  }

  /// Adds or updates [bookmark], persists the list sorted newest first, and
  /// returns the updated bookmark list.
  Future<List<SavedBookmark>> addBookmark(SavedBookmark bookmark) async {
    final current = List<SavedBookmark>.from(getBookmarks())
      ..removeWhere((item) => item.animeId == bookmark.animeId)
      ..insert(0, bookmark)
      ..sort((a, b) => b.savedAt.compareTo(a.savedAt));

    await _saveBookmarks(current);
    return List<SavedBookmark>.unmodifiable(current);
  }

  /// Removes the bookmark with [animeId] and returns the updated list.
  Future<List<SavedBookmark>> removeBookmark(String animeId) async {
    final current = List<SavedBookmark>.from(getBookmarks())
      ..removeWhere((item) => item.animeId == animeId);

    await _saveBookmarks(current);
    return List<SavedBookmark>.unmodifiable(current);
  }

  /// Toggles bookmark state for [bookmark].
  /// Returns `true` if the anime is now bookmarked, `false` if removed.
  Future<bool> toggleBookmark(SavedBookmark bookmark) async {
    if (isBookmarked(bookmark.animeId)) {
      await removeBookmark(bookmark.animeId);
      return false;
    }
    await addBookmark(bookmark);
    return true;
  }

  /// Returns all watch history entries sorted newest [WatchHistoryItem.watchedAt]
  /// first (at most [kMaxWatchHistoryItems]).
  List<WatchHistoryItem> getWatchHistory() {
    final raw = _prefs.getString(kWatchHistoryStorageKey);
    if (raw == null || raw.isEmpty) {
      return const <WatchHistoryItem>[];
    }

    try {
      final decoded = jsonDecode(raw);
      final items = asJsonList(decoded)
          .map((entry) => WatchHistoryItem.fromJson(asJsonMap(entry)))
          .where((item) => item.episodeId.isNotEmpty)
          .toList();
      items.sort((a, b) => b.watchedAt.compareTo(a.watchedAt));
      final capped = items.length > kMaxWatchHistoryItems
          ? items.sublist(0, kMaxWatchHistoryItems)
          : items;
      return List<WatchHistoryItem>.unmodifiable(capped);
    } on FormatException {
      return const <WatchHistoryItem>[];
    }
  }

  /// Records [item] in watch history.
  ///
  /// Deduplicates existing entries sharing the same [WatchHistoryItem.animeId]
  /// (when non-empty) or [WatchHistoryItem.episodeId], sorts newest first, and
  /// caps the persisted list at [kMaxWatchHistoryItems] (50).
  Future<List<WatchHistoryItem>> recordWatch(WatchHistoryItem item) async {
    final current = List<WatchHistoryItem>.from(getWatchHistory())
      ..removeWhere((existing) {
        final sameEpisode = existing.episodeId == item.episodeId;
        final sameAnime =
            item.animeId.isNotEmpty && existing.animeId == item.animeId;
        return sameEpisode || sameAnime;
      })
      ..insert(0, item)
      ..sort((a, b) => b.watchedAt.compareTo(a.watchedAt));

    final capped = current.length > kMaxWatchHistoryItems
        ? current.sublist(0, kMaxWatchHistoryItems)
        : current;

    await _saveWatchHistory(capped);
    return List<WatchHistoryItem>.unmodifiable(capped);
  }

  /// Removes a watch history entry matching [episodeId] (or [animeId] if
  /// provided) and returns the updated list.
  Future<List<WatchHistoryItem>> removeWatchHistoryItem(
    String episodeId, {
    String? animeId,
  }) async {
    final current = List<WatchHistoryItem>.from(getWatchHistory())
      ..removeWhere((existing) {
        if (existing.episodeId == episodeId) return true;
        if (animeId != null && animeId.isNotEmpty) {
          return existing.animeId == animeId;
        }
        return false;
      });

    await _saveWatchHistory(current);
    return List<WatchHistoryItem>.unmodifiable(current);
  }

  /// Clears all watch history entries from storage.
  Future<void> clearWatchHistory() async {
    await _prefs.remove(kWatchHistoryStorageKey);
  }

  /// Returns saved per-episode playback progress keyed by `episodeId`.
  Map<String, EpisodeProgress> getEpisodeProgressMap() {
    final raw = _prefs.getString(kEpisodeProgressStorageKey);
    if (raw == null || raw.isEmpty) {
      return const <String, EpisodeProgress>{};
    }
    try {
      final decoded = asJsonMap(jsonDecode(raw));
      final map = <String, EpisodeProgress>{};
      for (final entry in decoded.entries) {
        final progress = EpisodeProgress.fromJson(asJsonMap(entry.value));
        if (progress.episodeId.isNotEmpty) {
          map[progress.episodeId] = progress;
        }
      }
      return Map<String, EpisodeProgress>.unmodifiable(map);
    } on FormatException {
      return const <String, EpisodeProgress>{};
    }
  }

  /// Saves playback progress for one episode, keeping the watched bit sticky.
  Future<Map<String, EpisodeProgress>> saveEpisodeProgress(
    EpisodeProgress entry,
  ) async {
    final current = Map<String, EpisodeProgress>.from(getEpisodeProgressMap());
    final existing = current[entry.episodeId];
    final watched =
        entry.watched || entry.isWatched || (existing?.watched ?? false);
    final durationMs = entry.durationMs > 0
        ? entry.durationMs
        : (existing?.durationMs ?? 0);
    current[entry.episodeId] = entry.copyWith(
      durationMs: durationMs,
      watched: watched,
    );

    if (current.length > kMaxEpisodeProgressItems) {
      final entries = current.entries.toList()
        ..sort((a, b) => b.value.updatedAt.compareTo(a.value.updatedAt));
      current
        ..clear()
        ..addEntries(entries.take(kMaxEpisodeProgressItems));
    }

    final encoded = jsonEncode(
      current.map((key, value) => MapEntry(key, value.toJson())),
    );
    await _prefs.setString(kEpisodeProgressStorageKey, encoded);
    return Map<String, EpisodeProgress>.unmodifiable(current);
  }

  /// Loads persisted [AppSettings], returning defaults if absent/corrupt.
  AppSettings getSettings() {
    final raw = _prefs.getString(kAppSettingsStorageKey);
    if (raw == null || raw.isEmpty) {
      return const AppSettings();
    }
    try {
      return AppSettings.fromJson(asJsonMap(jsonDecode(raw)));
    } on FormatException {
      return const AppSettings();
    }
  }

  /// Persists [settings].
  Future<void> saveSettings(AppSettings settings) async {
    await _prefs.setString(
      kAppSettingsStorageKey,
      jsonEncode(settings.toJson()),
    );
  }

  Future<void> _saveBookmarks(List<SavedBookmark> items) async {
    final encoded = jsonEncode(items.map((item) => item.toJson()).toList());
    await _prefs.setString(kBookmarksStorageKey, encoded);
  }

  Future<void> _saveWatchHistory(List<WatchHistoryItem> items) async {
    final encoded = jsonEncode(items.map((item) => item.toJson()).toList());
    await _prefs.setString(kWatchHistoryStorageKey, encoded);
  }
}
