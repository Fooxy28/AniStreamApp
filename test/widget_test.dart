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
          animeId: 'rec-1',
          title: 'Wotaku ni Koi wa Muzukashii',
          poster: '',
          episodes: '11',
          score: '8.00',
        ),
        CompletedAnimeItem(
          animeId: 'rec-2',
          title: 'Horimiya',
          poster: '',
          episodes: '13',
          score: '8.20',
        ),
        CompletedAnimeItem(
          animeId: 'rec-3',
          title: 'Kaguya-sama',
          poster: '',
          episodes: '12',
          score: '8.50',
        ),
        CompletedAnimeItem(
          animeId: 'rec-4',
          title: 'Mob Psycho 100',
          poster: '',
          episodes: '12',
          score: '8.60',
        ),
        CompletedAnimeItem(
          animeId: 'rec-5',
          title: 'Vinland Saga',
          poster: '',
          episodes: '24',
          score: '8.80',
        ),
        CompletedAnimeItem(
          animeId: 'rec-6',
          title: 'Should Not Render 6th',
          poster: '',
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
  Future<PaginatedAnimeResult<SearchAnimeItem>> browseAnime({
    List<String> genres = const <String>[],
    String? status,
    String? format,
    String? contentType,
    int? year,
    String? season,
    String sort = 'latest_episode',
    int page = 1,
    bool forceRefresh = false,
  }) async {
    final item = format == 'Movie'
        ? const SearchAnimeItem(
            animeId: 'kimi-no-na-wa',
            title: 'Kimi no Na wa',
            poster: '',
            status: 'Completed',
            score: '8.80',
            type: 'Movie',
            rilis: '26 Agustus 2016',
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

  @override
  Future<List<CompletedAnimeItem>> getRecommendationsForAnime(
    String animeId, {
    int limit = 5,
    bool forceRefresh = false,
  }) async {
    return const [
      CompletedAnimeItem(
        animeId: 'personal-1',
        title: 'Steins;Gate 0',
        poster: '',
        score: '8.50',
      ),
    ];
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
      expect(find.text('Movie'), findsOneWidget);
      expect(find.text('Pustaka'), findsOneWidget);
      expect(find.text('Should Not Render 6th'), findsNothing);

      // Tab 1: Jelajah (multi-filter catalog, no Katalog/Genre sub-tabs)
      await tester.tap(find.text('Jelajah'));
      await tester.pumpAndSettle();
      expect(find.text('Filter'), findsOneWidget);
      expect(find.text('DAN DA DAN'), findsOneWidget);
      expect(find.text('Katalog'), findsNothing);

      // Tab 2: Movie
      await tester.tap(find.text('Movie').first);
      await tester.pumpAndSettle();
      expect(find.text('Kimi no Na wa'), findsOneWidget);

      // Tab 3: Pustaka (3 tabs: Tonton, Riwayat, Download)
      await tester.tap(find.text('Pustaka'));
      await tester.pumpAndSettle();
      expect(find.text('Tonton (0)'), findsOneWidget);
      expect(find.text('Riwayat (0)'), findsOneWidget);
      expect(find.text('Download (0)'), findsOneWidget);
      expect(find.text('Anime'), findsOneWidget);
      expect(find.text('Donghua'), findsOneWidget);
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
          contentType: 'anime',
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
          contentType: 'anime',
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
      expect(find.text('Tonton (1)'), findsOneWidget);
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
      expect(
        html,
        contains('src="https://cdn.example.com/ep.mp4?a=1&amp;b=&quot;2&quot;"'),
      );
    });
  });
}
