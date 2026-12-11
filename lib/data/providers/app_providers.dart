import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/network/dio_client.dart';
import '../../core/network/memory_ttl_cache.dart';
import '../../core/storage/local_library_store.dart';
import '../repositories/anime_repository.dart';
import '../repositories/season_repository.dart';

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

/// Provides the shared [DioClient] for Otakudesu REST & AniList GraphQL APIs.
final dioClientProvider = Provider<DioClient>((ref) => DioClient());

/// Provides the shared in-memory TTL cache used across repositories.
final memoryCacheProvider = Provider<MemoryTtlCache>((ref) => MemoryTtlCache());

/// Provides [AnimeRepository] for all Otakudesu catalog, detail, and mirror calls.
final animeRepositoryProvider = Provider<AnimeRepository>(
  (ref) => AnimeRepository(
    dioClient: ref.watch(dioClientProvider),
    cache: ref.watch(memoryCacheProvider),
  ),
);

/// Provides [SeasonRepository] for AniList GraphQL seasonal catalog queries.
final seasonRepositoryProvider = Provider<SeasonRepository>(
  (ref) => SeasonRepository(
    dioClient: ref.watch(dioClientProvider),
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
