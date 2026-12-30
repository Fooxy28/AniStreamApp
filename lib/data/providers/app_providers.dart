import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/network/animeverse_client.dart';
import '../../core/network/animeverse_session_store.dart';
import '../../core/network/memory_ttl_cache.dart';
import '../../core/storage/local_library_store.dart';
import '../../features/player/player_device_controls.dart';
import '../repositories/anime_repository.dart';

/// Must be overridden in `ProviderScope` inside `main.dart` with the initialized
/// [SharedPreferences] instance.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError(
    'sharedPreferencesProvider must be overridden in ProviderScope',
  ),
);

/// Provides the `SharedPreferences`-backed [LocalLibraryStore].
final localLibraryStoreProvider = Provider<LocalLibraryStore>(
  (ref) => LocalLibraryStore(ref.watch(sharedPreferencesProvider)),
);

/// Provides the encrypted [AnimeVerseClient] (X25519 handshake + AES transport)
/// with its session persisted in [SharedPreferences].
final animeVerseClientProvider = Provider<AnimeVerseClient>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  return AnimeVerseClient(
    store: SharedPreferencesSessionStore(prefs),
  );
});

/// Provides the shared in-memory TTL cache used across repositories.
final memoryCacheProvider = Provider<MemoryTtlCache>((ref) => MemoryTtlCache());

/// Provides [AnimeRepository] for all AnimeLovers catalog, detail, and stream calls.
final animeRepositoryProvider = Provider<AnimeRepository>(
  (ref) => AnimeRepository(
    client: ref.watch(animeVerseClientProvider),
    cache: ref.watch(memoryCacheProvider),
  ),
);

/// Reactive notifier managing the user's local anime bookmarks ("Daftar Tonton").
class BookmarksNotifier extends Notifier<List<SavedBookmark>> {
  LocalLibraryStore get _store => ref.read(localLibraryStoreProvider);

  @override
  List<SavedBookmark> build() {
    return ref.watch(localLibraryStoreProvider).getBookmarks();
  }

  /// Returns `true` if [animeId] is currently bookmarked.
  bool isBookmarked(String animeId) {
    return state.any((item) => item.animeId == animeId);
  }

  /// Adds or updates [bookmark] and refreshes state.
  Future<void> add(SavedBookmark bookmark) async {
    state = await _store.addBookmark(bookmark);
  }

  /// Removes bookmark by [animeId] and refreshes state.
  Future<void> remove(String animeId) async {
    state = await _store.removeBookmark(animeId);
  }

  /// Toggles bookmark state for [bookmark].
  /// Returns `true` if now bookmarked, `false` if removed.
  Future<bool> toggle(SavedBookmark bookmark) async {
    final added = await _store.toggleBookmark(bookmark);
    state = _store.getBookmarks();
    return added;
  }
}

/// Provides the reactive list of [SavedBookmark]s sorted newest first.
final bookmarksProvider =
    NotifierProvider<BookmarksNotifier, List<SavedBookmark>>(
  BookmarksNotifier.new,
);

/// Reactive notifier managing the user's local watch history ("Riwayat Tontonan").
class WatchHistoryNotifier extends Notifier<List<WatchHistoryItem>> {
  LocalLibraryStore get _store => ref.read(localLibraryStoreProvider);

  @override
  List<WatchHistoryItem> build() {
    return ref.watch(localLibraryStoreProvider).getWatchHistory();
  }

  /// Records a watched episode (deduplicated & capped at 50 items).
  Future<void> record(WatchHistoryItem item) async {
    state = await _store.recordWatch(item);
  }

  /// Removes a watch history entry by [episodeId] (and optional [animeId]).
  Future<void> remove(String episodeId, {String? animeId}) async {
    state = await _store.removeWatchHistoryItem(episodeId, animeId: animeId);
  }

  /// Clears all watch history entries.
  Future<void> clearAll() async {
    await _store.clearWatchHistory();
    state = const <WatchHistoryItem>[];
  }
}

/// Provides the reactive list of [WatchHistoryItem]s sorted newest first.
final watchHistoryProvider =
    NotifierProvider<WatchHistoryNotifier, List<WatchHistoryItem>>(
  WatchHistoryNotifier.new,
);

/// Reactive map of per-episode playback progress keyed by `episodeId`.
class EpisodeProgressNotifier extends Notifier<Map<String, EpisodeProgress>> {
  LocalLibraryStore get _store => ref.read(localLibraryStoreProvider);

  @override
  Map<String, EpisodeProgress> build() {
    return ref.watch(localLibraryStoreProvider).getEpisodeProgressMap();
  }

  Future<void> recordProgress({
    required String episodeId,
    required String animeId,
    required Duration position,
    required Duration duration,
    bool reachedOutro = false,
  }) async {
    if (episodeId.isEmpty) return;
    final entry = EpisodeProgress(
      episodeId: episodeId,
      animeId: animeId,
      positionMs: position.inMilliseconds < 0 ? 0 : position.inMilliseconds,
      durationMs: duration.inMilliseconds < 0 ? 0 : duration.inMilliseconds,
      watched: reachedOutro,
      updatedAt: DateTime.now(),
    );
    state = await _store.saveEpisodeProgress(entry);
  }
}

final episodeProgressProvider =
    NotifierProvider<EpisodeProgressNotifier, Map<String, EpisodeProgress>>(
  EpisodeProgressNotifier.new,
);

/// Reactive notifier managing user-configurable [AppSettings].
class AppSettingsNotifier extends Notifier<AppSettings> {
  LocalLibraryStore get _store => ref.read(localLibraryStoreProvider);

  @override
  AppSettings build() {
    return ref.watch(localLibraryStoreProvider).getSettings();
  }

  Future<void> update(AppSettings next) async {
    state = next;
    await _store.saveSettings(next);
  }

  Future<void> toggleAutoSkipIntro(bool v) =>
      update(state.copyWith(autoSkipIntro: v));

  Future<void> toggleAutoSkipOutro(bool v) =>
      update(state.copyWith(autoSkipOutro: v));

  Future<void> toggleUseEstimatedSkipTimes(bool v) =>
      update(state.copyWith(useEstimatedSkipTimes: v));

  Future<void> toggleAutoPlayNext(bool v) =>
      update(state.copyWith(autoPlayNextEpisode: v));

  Future<void> setDoubleTapSeekSeconds(int seconds) =>
      update(state.copyWith(doubleTapSeekSeconds: seconds));

  Future<void> setDefaultStreamResolution(String reso) =>
      update(state.copyWith(defaultStreamResolution: reso));

  Future<void> setDefaultDownloadResolution(String reso) =>
      update(state.copyWith(defaultDownloadResolution: reso));

  Future<void> toggleDownloadWifiOnly(bool v) =>
      update(state.copyWith(downloadWifiOnly: v));
}

final appSettingsProvider = NotifierProvider<AppSettingsNotifier, AppSettings>(
  AppSettingsNotifier.new,
);

/// Tracks whether the device currently has validated internet connectivity.
/// Defaults to `true` initially; updated via native `ConnectivityManager`.
class ConnectivityNotifier extends Notifier<bool> {
  Timer? _timer;

  @override
  bool build() {
    unawaited(refresh());
    _timer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(refresh()),
    );
    ref.onDispose(() => _timer?.cancel());
    return true;
  }

  Future<bool> refresh() async {
    final online = await PlayerDeviceControls.isOnline();
    if (online != state) {
      state = online;
    }
    return online;
  }

  void setOnline(bool online) {
    if (online != state) {
      state = online;
    }
  }
}

final connectivityProvider = NotifierProvider<ConnectivityNotifier, bool>(
  ConnectivityNotifier.new,
);
