import 'package:anistream_app/app.dart';
import 'package:anistream_app/core/network/dio_client.dart';
import 'package:anistream_app/core/network/memory_ttl_cache.dart';
import 'package:anistream_app/core/storage/local_library_store.dart';
import 'package:anistream_app/data/models/anime_models.dart';
import 'package:anistream_app/data/providers/app_providers.dart';
import 'package:anistream_app/data/repositories/anime_repository.dart';
import 'package:anistream_app/data/repositories/season_repository.dart';
import 'package:anistream_app/features/player/player_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAnimeRepository extends AnimeRepository {
  _FakeAnimeRepository()
      : super(
          dioClient: DioClient(),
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
          releaseDay: 'Jumat',
          latestReleaseDate: '22 Mar',
        ),
      ],
      completed: [
        CompletedAnimeItem(
          animeId: 'fmab-sub-indo',
          title: 'Fullmetal Alchemist: Brotherhood',
          poster: '',
          episodes: '64',
          score: '9.10',
          lastReleaseDate: '04 Jul',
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
  Future<List<ScheduleDay>> getSchedule({bool forceRefresh = false}) async {
    const sampleItem = ScheduleAnimeItem(
      animeId: 'solo-leveling-sub-indo',
      title: 'Solo Leveling',
      poster: '',
    );
    return const [
      ScheduleDay(day: 'Senin', animeList: [sampleItem]),
      ScheduleDay(day: 'Selasa', animeList: [sampleItem]),
      ScheduleDay(day: 'Rabu', animeList: [sampleItem]),
      ScheduleDay(day: 'Kamis', animeList: [sampleItem]),
      ScheduleDay(day: 'Jumat', animeList: [sampleItem]),
      ScheduleDay(day: 'Sabtu', animeList: [sampleItem]),
      ScheduleDay(day: 'Minggu', animeList: [sampleItem]),
    ];
  }
}

class _FakeSeasonRepository extends SeasonRepository {
  _FakeSeasonRepository()
      : super(
          dioClient: DioClient(),
          cache: MemoryTtlCache(),
        );

  @override
  Future<SeasonPageResult> getSeasonAnime({
    required String season,
    required int year,
    int page = 1,
    String sort = 'POPULARITY_DESC',
    bool forceRefresh = false,
  }) async {
    return const SeasonPageResult(
      items: [
        SeasonAnimeItem(
          id: 1,
          romajiTitle: 'Dandadan',
          englishTitle: 'DAN DA DAN',
          coverImage: '',
          averageScore: 86,
          episodes: '12',
          format: 'TV',
        ),
      ],
      currentPage: 1,
      lastPage: 1,
      hasNextPage: false,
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
            seasonRepositoryProvider.overrideWithValue(_FakeSeasonRepository()),
          ],
          child: const AniStreamApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Tab 0: Beranda
      expect(find.text('AniStream'), findsOneWidget);
      expect(find.text('Sousou no Frieren'), findsOneWidget);
      expect(find.text('Beranda'), findsOneWidget);
      expect(find.text('Jelajah'), findsOneWidget);
      expect(find.text('Jadwal'), findsOneWidget);
      expect(find.text('Pustaka'), findsOneWidget);

      // Tab 1: Jelajah
      await tester.tap(find.text('Jelajah'));
      await tester.pumpAndSettle();
      expect(find.text('Musim'), findsOneWidget);
      expect(find.text('Genre'), findsOneWidget);
      expect(find.text('DAN DA DAN'), findsOneWidget);

      // Tab 2: Jadwal
      await tester.tap(find.text('Jadwal'));
      await tester.pumpAndSettle();
      expect(find.text('Jadwal Rilis'), findsOneWidget);
      expect(find.text('Solo Leveling'), findsOneWidget);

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
            seasonRepositoryProvider.overrideWithValue(_FakeSeasonRepository()),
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
}
