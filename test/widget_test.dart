import 'package:anistream_app/app.dart';
import 'package:anistream_app/core/network/animeverse_client.dart';
import 'package:anistream_app/core/network/memory_ttl_cache.dart';
import 'package:anistream_app/core/storage/local_library_store.dart';
import 'package:anistream_app/data/models/anime_models.dart';
import 'package:anistream_app/data/providers/app_providers.dart';
import 'package:anistream_app/data/repositories/anime_repository.dart';
import 'package:anistream_app/features/player/player_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAnimeRepository extends AnimeRepository {
  _FakeAnimeRepository()
      : super(
          client: AnimeVerseClient(store: InMemorySessionStore()),
          cache: MemoryTtlCache(),
        );

  @override
  Future<HomeData> getHome({bool forceRefresh = false}) async {
    return const HomeData(
      ongoing: [
        OngoingAnimeItem(
          animeId: 'frieren-sub-indo',
          title: 'Sousou no Frieren',
          poster: '',
          episodes: '28',
          latestReleaseDate: 'Baru di Upload',
        ),
      ],
      trending: [
        CompletedAnimeItem(
          animeId: 'black-clover',
          title: 'Black Clover',
          poster: '',
          episodes: '170',
          score: '8.14',
        ),
      ],
      movies: [
        CompletedAnimeItem(
          animeId: 'kizumonogatari-i',
          title: 'Kizumonogatari I',
          poster: '',
        ),
      ],
      recommendations: [
        CompletedAnimeItem(
          animeId: 'wotaku',
          title: 'Wotaku ni Koi wa Muzukashii',
          poster: '',
          episodes: '11',
          score: '8.00',
        ),
      ],
    );
  }

  @override
  Future<List<GenreItem>> getGenres({bool forceRefresh = false}) async {
    return const [
      GenreItem(genreId: 'action', title: 'Action'),
      GenreItem(genreId: 'fantasy', title: 'Fantasy'),
    ];
  }

  @override
  Future<PaginatedAnimeResult<SearchAnimeItem>> getCatalogList(
    String category, {
    int page = 1,
    bool forceRefresh = false,
  }) async {
    final item = category == 'movie'
        ? const SearchAnimeItem(
            animeId: 'kimi-no-na-wa',
            title: 'Kimi no Na wa',
            poster: '',
            status: 'Completed',
            score: '8.80',
            type: 'Movie',
          )
        : const SearchAnimeItem(
            animeId: 'dandadan',
            title: 'DAN DA DAN',
            poster: '',
            status: 'Ongoing',
            score: '8.60',
            type: 'TV',
            genres: [GenreItem(genreId: 'action', title: 'Action')],
          );
    return PaginatedAnimeResult<SearchAnimeItem>(
      items: [item],
      pagination: PaginationInfo.fromPage(page, 1),
    );
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('AniStreamApp navigation & offline Pustaka', () {
    testWidgets('navigates across all 4 bottom navigation tabs', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            animeRepositoryProvider.overrideWithValue(_FakeAnimeRepository()),
          ],
          child: const AniStreamApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Tab 0: Beranda
      expect(find.text('AniStreamApp'), findsOneWidget);
      expect(find.text('Sousou no Frieren'), findsOneWidget);
      expect(find.text('Beranda'), findsOneWidget);
      expect(find.text('Jelajah'), findsOneWidget);
      expect(find.text('Film'), findsOneWidget);
      expect(find.text('Pustaka'), findsOneWidget);

      // Tab 1: Jelajah (Katalog default = Trending)
      await tester.tap(find.text('Jelajah'));
      await tester.pumpAndSettle();
      expect(find.text('Katalog'), findsOneWidget);
      expect(find.text('Genre'), findsOneWidget);
      expect(find.text('DAN DA DAN'), findsOneWidget);

      // Tab 2: Film
      await tester.tap(find.text('Film').first);
      await tester.pumpAndSettle();
      expect(find.text('Kimi no Na wa'), findsOneWidget);

      // Tab 3: Pustaka
      await tester.tap(find.text('Pustaka'));
      await tester.pumpAndSettle();
      expect(find.text('Daftar Tonton (0)'), findsOneWidget);
      expect(find.text('Riwayat (0)'), findsOneWidget);
    });

    testWidgets('renders Pustaka bookmarks and watch history offline', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final store = LocalLibraryStore(prefs);

      await store.addBookmark(
        SavedBookmark(
          animeId: 'steins-gate-sub-indo',
          title: 'Steins;Gate',
          poster: '',
          status: 'Completed',
          savedAt: DateTime(2026, 3, 1, 10, 0),
        ),
      );
      await store.recordWatch(
        WatchHistoryItem(
          episodeId: 'steins-gate-ep-12',
          episodeTitle: 'Episode 12',
          animeId: 'steins-gate-sub-indo',
          animeTitle: 'Steins;Gate',
          poster: '',
          watchedAt: DateTime(2026, 3, 2, 20, 30),
        ),
      );

      final router = createAppRouter(initialLocation: '/library');
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            animeRepositoryProvider.overrideWithValue(_FakeAnimeRepository()),
          ],
          child: AniStreamApp(router: router),
        ),
      );
      await tester.pumpAndSettle();

      // Daftar Tonton tab renders saved bookmark offline
      expect(find.text('Daftar Tonton (1)'), findsOneWidget);
      expect(find.text('Steins;Gate'), findsOneWidget);

      // Switch to Riwayat tab
      await tester.tap(find.text('Riwayat (1)'));
      await tester.pumpAndSettle();

      expect(find.text('Steins;Gate'), findsOneWidget);
      expect(find.text('Episode 12'), findsOneWidget);
    });
  });

  group('isAllowedEmbedMainFrameNavigation', () {
    final activeEmbed = Uri.parse('https://www.desustream.net/dstream/play/123');

    test('allows same host navigation', () {
      expect(
        isAllowedEmbedMainFrameNavigation(
          Uri.parse('https://www.desustream.net/dstream/embed/456'),
          activeEmbed,
        ),
        isTrue,
      );
      expect(
        isAllowedEmbedMainFrameNavigation(
          Uri.parse('https://desustream.net/video/456'),
          activeEmbed,
        ),
        isTrue,
      );
    });

    test('allows subdomain navigation', () {
      expect(
        isAllowedEmbedMainFrameNavigation(
          Uri.parse('https://cdn1.desustream.net/stream/789'),
          activeEmbed,
        ),
        isTrue,
      );
    });

    test('allows about:blank', () {
      expect(
        isAllowedEmbedMainFrameNavigation(
          Uri.parse('about:blank'),
          activeEmbed,
        ),
        isTrue,
      );
    });

    test('blocks foreign ad domains', () {
      expect(
        isAllowedEmbedMainFrameNavigation(
          Uri.parse('https://popup-ads.example.com/offer'),
          activeEmbed,
        ),
        isFalse,
      );
      expect(
        isAllowedEmbedMainFrameNavigation(
          Uri.parse('https://notdesustream.net/hijack'),
          activeEmbed,
        ),
        isFalse,
      );
    });

    test('blocks external app schemes like intent:// and market://', () {
      expect(
        isAllowedEmbedMainFrameNavigation(
          Uri.parse('intent://ads.example.com/#Intent;scheme=https;end'),
          activeEmbed,
        ),
        isFalse,
      );
      expect(
        isAllowedEmbedMainFrameNavigation(
          Uri.parse('market://details?id=com.spam.app'),
          activeEmbed,
        ),
        isFalse,
      );
    });
  });

  group('direct video HTML5 wrapper', () {
    test('isDirectVideoUrl detects direct video files and pixeldrain API links',
        () {
      expect(
        isDirectVideoUrl('https://storage.animekita.org/ro/720.mp4'),
        isTrue,
      );
      expect(
        isDirectVideoUrl('https://cdn.example.com/video.mp4?token=1&exp=999'),
        isTrue,
      );
      expect(
        isDirectVideoUrl('https://cdn.example.com/master.m3u8'),
        isTrue,
      );
      expect(
        isDirectVideoUrl('https://pixeldrain.com/api/file/abc123'),
        isTrue,
      );
      expect(
        isDirectVideoUrl('https://www.desustream.net/dstream/play/123'),
        isFalse,
      );
      expect(
        isDirectVideoUrl('javascript:alert(1)'),
        isFalse,
      );
    });

    test('buildDirectVideoHtml wraps video element and escapes attribute chars',
        () {
      const url = 'https://cdn.example.com/ep.mp4?a=1&b="2"';
      final html = buildDirectVideoHtml(url);
      expect(html, contains('<video'));
      expect(html, contains('playsinline'));
      expect(html, contains('controls'));
      expect(html, contains('src="https://cdn.example.com/ep.mp4?a=1&amp;b=&quot;2&quot;"'));
    });
  });
}
