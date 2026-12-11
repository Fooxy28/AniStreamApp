import 'package:anistream_app/core/storage/local_library_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('LocalLibraryStore', () {
    late LocalLibraryStore store;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      store = LocalLibraryStore(prefs);
    });

    test('bookmarks add, sort newest first, toggle, and remove', () async {
      final older = SavedBookmark(
        animeId: 'anime-1',
        title: 'Anime One',
        poster: 'https://img.test/1.jpg',
        status: 'Ongoing',
        savedAt: DateTime(2026, 12, 10, 12, 0),
      );
      final newer = SavedBookmark(
        animeId: 'anime-2',
        title: 'Anime Two',
        poster: 'https://img.test/2.jpg',
        status: 'Completed',
        savedAt: DateTime(2026, 12, 11, 12, 0),
      );

      await store.addBookmark(older);
      await store.addBookmark(newer);

      final list = store.getBookmarks();
      expect(list.map((e) => e.animeId).toList(), <String>['anime-2', 'anime-1']);
      expect(store.isBookmarked('anime-1'), isTrue);

      final toggledOff = await store.toggleBookmark(older);
      expect(toggledOff, isFalse);
      expect(store.isBookmarked('anime-1'), isFalse);

      final toggledOn = await store.toggleBookmark(older);
      expect(toggledOn, isTrue);
      expect(store.isBookmarked('anime-1'), isTrue);

      await store.removeBookmark('anime-2');
      expect(store.getBookmarks().map((e) => e.animeId).toList(), <String>['anime-1']);
    });

    test('watch history deduplicates by animeId/episodeId and caps at 50 items', () async {
      final baseTime = DateTime(2026, 12, 1, 0, 0);

      // Record episode 1 then episode 2 for the same anime -> deduplicated to 1 entry.
      await store.recordWatch(
        WatchHistoryItem(
          episodeId: 'naruto-ep-1',
          episodeTitle: 'Episode 1',
          animeId: 'naruto',
          animeTitle: 'Naruto',
          poster: 'https://img.test/naruto.jpg',
          watchedAt: baseTime,
        ),
      );
      await store.recordWatch(
        WatchHistoryItem(
          episodeId: 'naruto-ep-2',
          episodeTitle: 'Episode 2',
          animeId: 'naruto',
          animeTitle: 'Naruto',
          poster: 'https://img.test/naruto.jpg',
          watchedAt: baseTime.add(const Duration(minutes: 5)),
        ),
      );

      expect(store.getWatchHistory(), hasLength(1));
      expect(store.getWatchHistory().first.episodeId, 'naruto-ep-2');

      // Insert 55 distinct anime entries -> capped at 50, newest first.
      for (var i = 1; i <= 55; i++) {
        await store.recordWatch(
          WatchHistoryItem(
            episodeId: 'ep-$i',
            episodeTitle: 'Episode $i',
            animeId: 'anime-$i',
            animeTitle: 'Anime $i',
            poster: 'https://img.test/$i.jpg',
            watchedAt: baseTime.add(Duration(hours: i)),
          ),
        );
      }

      final history = store.getWatchHistory();
      expect(history, hasLength(kMaxWatchHistoryItems));
      expect(history.first.animeId, 'anime-55');
      expect(history.last.animeId, 'anime-6');

      await store.removeWatchHistoryItem('ep-55');
      expect(store.getWatchHistory().first.animeId, 'anime-54');

      await store.clearWatchHistory();
      expect(store.getWatchHistory(), isEmpty);
    });
  });
}
