import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../utils/defensive_json.dart';

/// SharedPreferences key for saved anime bookmarks.
const String kBookmarksStorageKey = 'anistream_bookmarks_v1';

/// SharedPreferences key for local watch history.
const String kWatchHistoryStorageKey = 'anistream_history_v1';

/// Maximum number of watch history entries persisted locally.
const int kMaxWatchHistoryItems = 50;

/// A locally bookmarked anime entry ("Daftar Tonton").
class SavedBookmark {
  const SavedBookmark({
    required this.animeId,
    required this.title,
    required this.poster,
    this.status,
    required this.savedAt,
  });

  final String animeId;
  final String title;
  final String poster;
  final String? status;
  final DateTime savedAt;

  factory SavedBookmark.fromJson(Map<String, dynamic> json) {
    final rawSavedAt = readNullableString(json, 'savedAt');
    return SavedBookmark(
      animeId: readString(json, 'animeId'),
      title: readString(json, 'title'),
      poster: readString(json, 'poster'),
      status: readNullableString(json, 'status'),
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
      'savedAt': savedAt.toIso8601String(),
    };
  }

  SavedBookmark copyWith({
    String? animeId,
    String? title,
    String? poster,
    String? status,
    DateTime? savedAt,
  }) {
    return SavedBookmark(
      animeId: animeId ?? this.animeId,
      title: title ?? this.title,
      poster: poster ?? this.poster,
      status: status ?? this.status,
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
        other.savedAt == savedAt;
  }

  @override
  int get hashCode => Object.hash(animeId, title, poster, status, savedAt);
}

/// A locally recorded watch history entry ("Riwayat Tontonan").
class WatchHistoryItem {
  const WatchHistoryItem({
    required this.episodeId,
    required this.episodeTitle,
    required this.animeId,
    required this.animeTitle,
    required this.poster,
    required this.watchedAt,
  });

  final String episodeId;
  final String episodeTitle;
  final String animeId;
  final String animeTitle;
  final String poster;
  final DateTime watchedAt;

  factory WatchHistoryItem.fromJson(Map<String, dynamic> json) {
    final rawWatchedAt = readNullableString(json, 'watchedAt');
    return WatchHistoryItem(
      episodeId: readString(json, 'episodeId'),
      episodeTitle: readString(json, 'episodeTitle'),
      animeId: readString(json, 'animeId'),
      animeTitle: readString(json, 'animeTitle'),
      poster: readString(json, 'poster'),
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
      'watchedAt': watchedAt.toIso8601String(),
    };
  }

  WatchHistoryItem copyWith({
    String? episodeId,
    String? episodeTitle,
    String? animeId,
    String? animeTitle,
    String? poster,
    DateTime? watchedAt,
  }) {
    return WatchHistoryItem(
      episodeId: episodeId ?? this.episodeId,
      episodeTitle: episodeTitle ?? this.episodeTitle,
      animeId: animeId ?? this.animeId,
      animeTitle: animeTitle ?? this.animeTitle,
      poster: poster ?? this.poster,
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
        other.watchedAt == watchedAt;
  }

  @override
  int get hashCode => Object.hash(
        episodeId,
        episodeTitle,
        animeId,
        animeTitle,
        poster,
        watchedAt,
      );
}

/// `SharedPreferences`-backed local storage for bookmarks and watch history.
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

  Future<void> _saveBookmarks(List<SavedBookmark> items) async {
    final encoded = jsonEncode(items.map((item) => item.toJson()).toList());
    await _prefs.setString(kBookmarksStorageKey, encoded);
  }

  Future<void> _saveWatchHistory(List<WatchHistoryItem> items) async {
    final encoded = jsonEncode(items.map((item) => item.toJson()).toList());
    await _prefs.setString(kWatchHistoryStorageKey, encoded);
  }
}
