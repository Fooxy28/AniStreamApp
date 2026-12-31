import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import 'core/theme/app_theme.dart';
import 'core/widgets/mini_player_bar.dart';
import 'core/widgets/offline_banner.dart';
import 'data/providers/download_provider.dart';
import 'data/providers/mini_player_provider.dart';
import 'features/detail/anime_detail_screen.dart';
import 'features/downloads/download_queue_screen.dart';
import 'features/downloads/downloaded_anime_detail_screen.dart';
import 'features/downloads/downloads_screen.dart';
import 'features/explore/all_genres_screen.dart';
import 'features/explore/explore_screen.dart';
import 'features/explore/genre_anime_screen.dart';
import 'features/home/ongoing_screen.dart';
import 'features/home/trending_screen.dart';
import 'features/home/home_screen.dart';
import 'features/library/library_screen.dart';
import 'features/movie/movie_screen.dart';
import 'features/player/player_screen.dart';
import 'features/search/search_screen.dart';
import 'features/settings/settings_screen.dart';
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
                builder: (context, state) => const MovieScreen(),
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
          String? localFilePath;
          List<Map<String, String>>? offlinePlaylist;
          VideoPlayerController? existingController;
          var startFullscreen = false;
          if (extra is Map) {
            animeId = extra['animeId']?.toString();
            animeTitle = extra['animeTitle']?.toString();
            poster = extra['poster']?.toString();
            localFilePath = extra['localFilePath']?.toString();
            startFullscreen = extra['startFullscreen'] == true;
            if (extra['existingController'] is VideoPlayerController) {
              existingController =
                  extra['existingController'] as VideoPlayerController;
            }
            final rawList = extra['offlinePlaylist'];
            if (rawList is List) {
              offlinePlaylist = rawList
                  .whereType<Map>()
                  .map(
                    (e) => e.map(
                      (k, v) => MapEntry(k.toString(), v?.toString() ?? ''),
                    ),
                  )
                  .toList(growable: false);
            }
          }
          return PlayerScreen(
            episodeId: episodeId,
            animeId: animeId,
            animeTitle: animeTitle,
            poster: poster,
            localFilePath: localFilePath,
            offlinePlaylist: offlinePlaylist,
            existingController: existingController,
            startFullscreen: startFullscreen,
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/ongoing',
        builder: (context, state) => const OngoingScheduleScreen(),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/trending',
        builder: (context, state) => const TrendingTop30Screen(),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/genres',
        builder: (context, state) => const AllGenresScreen(),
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
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/downloads',
        builder: (context, state) => const DownloadsScreen(),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/downloads/queue',
        builder: (context, state) => const DownloadQueueScreen(),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/downloads/:animeId',
        builder: (context, state) {
          final animeId = state.pathParameters['animeId'] ?? '';
          return DownloadedAnimeDetailScreen(animeId: animeId);
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/settings',
        builder: (context, state) => const SettingsScreen(),
      ),
    ],
  );
}

const Set<String> _kShellRoutes = <String>{
  '/',
  '/explore',
  '/movie',
  '/library',
};

/// Root widget for AniStreamApp.
class AniStreamApp extends ConsumerStatefulWidget {
  const AniStreamApp({
    super.key,
    this.router,
    this.initialLocation = '/',
  });

  final GoRouter? router;
  final String initialLocation;

  @override
  ConsumerState<AniStreamApp> createState() => _AniStreamAppState();
}

class _AniStreamAppState extends ConsumerState<AniStreamApp>
    with WidgetsBindingObserver {
  late final GoRouter _router =
      widget.router ?? createAppRouter(initialLocation: widget.initialLocation);
  String _location = '/';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _location = _currentLocation();
    _router.routerDelegate.addListener(_handleRouteChange);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _router.routerDelegate.removeListener(_handleRouteChange);
    if (widget.router == null) {
      _router.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Pause minimized player only when app actually enters background,
    // NOT when pulling down the notification shade (inactive).
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      ref.read(miniPlayerProvider.notifier).pauseForBackground();
    } else if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(downloadsProvider.notifier).syncFromBackground());
    }
  }

  String _currentLocation() {
    try {
      final config = _router.routerDelegate.currentConfiguration;
      if (config.isEmpty) return widget.initialLocation;
      // Use the top-most matched route (covers push/pushReplacement, not just base uri).
      return config.last.matchedLocation;
    } catch (_) {
      return widget.initialLocation;
    }
  }

  void _handleRouteChange() {
    final next = _currentLocation();
    if (next == _location || !mounted) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final latest = _currentLocation();
        if (latest != _location) {
          setState(() {
            _location = latest;
          });
        }
      });
    } else {
      setState(() {
        _location = next;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isWatchRoute = _location.startsWith('/watch/');
    final isDownloadsRoute = _location.startsWith('/downloads');
    final isShellRoute = _kShellRoutes.contains(_location);

    return MaterialApp.router(
      title: 'AniStreamApp',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      routerConfig: _router,
      builder: (context, child) {
        final bottomPadding = MediaQuery.paddingOf(context).bottom;
        final topPadding = MediaQuery.paddingOf(context).top;
        final miniBottomOffset = isShellRoute ? 65.0 + bottomPadding : bottomPadding;

        return Stack(
          children: [
            ?child,
            if (!isWatchRoute && !isDownloadsRoute)
              Positioned(
                top: topPadding,
                left: 0,
                right: 0,
                child: OfflineBanner(
                  onOpenDownloads: () => _router.push('/downloads'),
                ),
              ),
            if (!isWatchRoute)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: MiniPlayerBar(
                  bottomOffset: miniBottomOffset,
                  onExpand: (session) {
                    // Detach controller in click handler (never inside PlayerScreen.initState).
                    final liveController = ref
                        .read(miniPlayerProvider.notifier)
                        .takeControllerForEpisode(session.episodeId);
                    _router.push(
                      '/watch/${session.episodeId}',
                      extra: <String, Object?>{
                        'animeId': session.animeId,
                        'animeTitle': session.animeTitle,
                        'poster': session.poster,
                        if (session.isLocalFile) 'localFilePath': session.streamUrl,
                        'existingController': liveController,
                      },
                    );
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}
