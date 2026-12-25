import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'core/theme/app_theme.dart';
import 'features/detail/anime_detail_screen.dart';
import 'features/explore/explore_screen.dart';
import 'features/explore/genre_anime_screen.dart';
import 'features/home/anime_list_screen.dart';
import 'features/home/home_screen.dart';
import 'features/library/library_screen.dart';
import 'features/player/player_screen.dart';
import 'features/search/search_screen.dart';
import 'features/shell/main_shell_screen.dart';

/// Builds the [GoRouter] configuration for AniStreamApp.
GoRouter createAppRouter({String initialLocation = '/'}) {
  final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: initialLocation,
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return MainShellScreen(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/',
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/explore',
                builder: (context, state) => const ExploreScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/movie',
                builder: (context, state) =>
                    const AnimeListScreen(category: AnimeListCategory.movie),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/library',
                builder: (context, state) => const LibraryScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/search',
        builder: (context, state) {
          final query = state.uri.queryParameters['q'];
          return SearchScreen(initialQuery: query);
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/anime/:animeId',
        builder: (context, state) {
          final animeId = state.pathParameters['animeId'] ?? '';
          return AnimeDetailScreen(animeId: animeId);
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/watch/:episodeId',
        builder: (context, state) {
          final episodeId = state.pathParameters['episodeId'] ?? '';
          final extra = state.extra;
          String? animeId;
          String? animeTitle;
          String? poster;
          var startFullscreen = false;
          if (extra is Map) {
            animeId = extra['animeId']?.toString();
            animeTitle = extra['animeTitle']?.toString();
            poster = extra['poster']?.toString();
            startFullscreen = extra['startFullscreen'] == true;
          }
          return PlayerScreen(
            episodeId: episodeId,
            animeId: animeId,
            animeTitle: animeTitle,
            poster: poster,
            startFullscreen: startFullscreen,
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/ongoing',
        builder: (context, state) =>
            const AnimeListScreen(category: AnimeListCategory.ongoing),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/complete',
        builder: (context, state) =>
            const AnimeListScreen(category: AnimeListCategory.completed),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/trending',
        builder: (context, state) =>
            const AnimeListScreen(category: AnimeListCategory.trending),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/recommendation',
        builder: (context, state) =>
            const AnimeListScreen(category: AnimeListCategory.recommendation),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/genre/:genreId',
        builder: (context, state) {
          final genreId = state.pathParameters['genreId'] ?? '';
          final genreTitle = state.uri.queryParameters['title'];
          return GenreAnimeScreen(
            genreId: genreId,
            genreTitle: genreTitle,
          );
        },
      ),
    ],
  );
}

/// Root widget for AniStreamApp.
class AniStreamApp extends StatefulWidget {
  const AniStreamApp({
    super.key,
    this.router,
  });

  final GoRouter? router;

  @override
  State<AniStreamApp> createState() => _AniStreamAppState();
}

class _AniStreamAppState extends State<AniStreamApp> {
  late final GoRouter _router = widget.router ?? createAppRouter();

  @override
  void dispose() {
    if (widget.router == null) {
      _router.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'AniStreamApp',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      routerConfig: _router,
    );
  }
}
