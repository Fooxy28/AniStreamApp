import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/api_exception.dart';
import '../../core/storage/local_library_store.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/anime_poster_card.dart';
import '../../core/widgets/poster_image.dart';
import '../../core/widgets/state_views.dart';
import '../../data/models/anime_models.dart';
import '../../data/providers/app_providers.dart';

/// Main home tab showing Continue Watching, Ongoing, 2-row Genre scroller,
/// Trending, Movie Pilihan, and 5-item vertical Rekomendasi based on last watch.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  HomeData? _homeData;
  List<GenreItem> _genres = const <GenreItem>[];
  List<CompletedAnimeItem>? _personalizedRecs;
  String? _recSourceAnimeId;
  String? _recSourceTitle;

  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadHome();
  }

  Future<void> _loadHome({bool forceRefresh = false}) async {
    if (!forceRefresh && _homeData == null) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final repo = ref.read(animeRepositoryProvider);
      final data = await repo.getHome(forceRefresh: forceRefresh);
      if (!mounted) return;
      setState(() {
        _homeData = data;
        _isLoading = false;
        _errorMessage = null;
      });
      // Fetch genres & personalized recommendations in parallel after home paints.
      unawaited(_loadGenres(forceRefresh: forceRefresh));
      final history = ref.read(watchHistoryProvider);
      if (history.isNotEmpty) {
        unawaited(
          _loadPersonalizedRecs(
            history.first.animeId,
            history.first.animeTitle,
            forceRefresh: forceRefresh,
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;
      final message = error is AppApiException
          ? error.userMessage
          : 'Gagal memuat beranda. Silakan coba lagi.';
      if (_homeData != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
      } else {
        setState(() {
          _isLoading = false;
          _errorMessage = message;
        });
      }
    }
  }

  Future<void> _loadGenres({bool forceRefresh = false}) async {
    try {
      final genres = await ref
          .read(animeRepositoryProvider)
          .getGenres(forceRefresh: forceRefresh);
      if (!mounted) return;
      setState(() {
        _genres = genres;
      });
    } catch (_) {
      // Keep UI usable even if genre aggregation fails softly.
    }
  }

  Future<void> _loadPersonalizedRecs(
    String animeId,
    String animeTitle, {
    bool forceRefresh = false,
  }) async {
    if (animeId.isEmpty) return;
    if (!forceRefresh && _recSourceAnimeId == animeId && _personalizedRecs != null) {
      return;
    }
    _recSourceAnimeId = animeId;
    try {
      final recs = await ref
          .read(animeRepositoryProvider)
          .getRecommendationsForAnime(
            animeId,
            limit: 5,
            forceRefresh: forceRefresh,
          );
      if (!mounted || _recSourceAnimeId != animeId) return;
      setState(() {
        _personalizedRecs = recs.isNotEmpty ? recs : null;
        _recSourceTitle = animeTitle;
      });
    } catch (_) {
      // Fallback smoothly to general home recommendations.
    }
  }

  int _columnsForWidth(double width) {
    if (width >= 720) return 5;
    if (width >= 540) return 4;
    if (width >= 340) return 3;
    return 2;
  }

  @override
  Widget build(BuildContext context) {
    final watchHistory = ref.watch(watchHistoryProvider);
    final recentHistory = watchHistory.take(8).toList(growable: false);

    // Refresh personalized recommendations automatically if user watched a new anime.
    if (watchHistory.isNotEmpty &&
        watchHistory.first.animeId.isNotEmpty &&
        watchHistory.first.animeId != _recSourceAnimeId &&
        _homeData != null) {
      final first = watchHistory.first;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(_loadPersonalizedRecs(first.animeId, first.animeTitle));
      });
    }

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 4,
              height: 20,
              decoration: const BoxDecoration(
                color: AppColors.accent,
                borderRadius: BorderRadius.all(Radius.circular(2)),
              ),
            ),
            const SizedBox(width: 10),
            const Text('AniStreamApp'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Cari anime',
            onPressed: () => context.push('/search'),
            icon: const Icon(Icons.search_rounded),
          ),
          IconButton(
            tooltip: 'Pengaturan',
            onPressed: () => context.push('/settings'),
            icon: const Icon(Icons.settings_outlined),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        color: AppColors.accentCue,
        backgroundColor: AppColors.surface,
        onRefresh: () => _loadHome(forceRefresh: true),
        child: _buildBody(context, recentHistory),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    List<WatchHistoryItem> recentHistory,
  ) {
    if (_isLoading && _homeData == null) {
      return const _HomeLoadingSkeleton();
    }

    if (_errorMessage != null && _homeData == null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (recentHistory.isNotEmpty) ...[
            _ContinueWatchingSection(items: recentHistory),
            const SizedBox(height: 8),
          ],
          SizedBox(
            height: 360,
            child: AppErrorView(
              title: 'Gagal Memuat Beranda',
              message: _errorMessage!,
              onRetry: () => _loadHome(forceRefresh: true),
            ),
          ),
        ],
      );
    }

    final data = _homeData!;
    final width = MediaQuery.sizeOf(context).width;
    final columns = _columnsForWidth(width);
    final recommendations = (_personalizedRecs != null &&
            _personalizedRecs!.isNotEmpty)
        ? _personalizedRecs!.take(5).toList(growable: false)
        : data.recommendations.take(5).toList(growable: false);

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        if (recentHistory.isNotEmpty)
          SliverToBoxAdapter(
            child: _ContinueWatchingSection(items: recentHistory),
          ),
        SliverToBoxAdapter(
          child: _SectionHeader(
            title: 'Sedang Tayang',
            actionLabel: 'Lihat Semua',
            onAction: () => context.push('/ongoing'),
          ),
        ),
        if (data.ongoing.isEmpty)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 24),
              child: AppEmptyView(
                title: 'Belum Ada Anime Tayang',
                message: 'Tarik ke bawah untuk memuat ulang daftar terbaru.',
                icon: Icons.live_tv_outlined,
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverGrid(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final item = data.ongoing[index];
                  final epBadge =
                      (item.episodes != null && item.episodes!.isNotEmpty)
                          ? 'Ep ${item.episodes}'
                          : null;
                  final subtitleParts = <String>[
                    if (item.releaseDay != null && item.releaseDay!.isNotEmpty)
                      item.releaseDay!,
                    if (item.latestReleaseDate != null &&
                        item.latestReleaseDate!.isNotEmpty)
                      item.latestReleaseDate!,
                  ];
                  return AnimePosterCard(
                    title: item.title,
                    posterUrl: item.poster,
                    topLeftBadge: epBadge,
                    topLeftBadgeAccent: true,
                    subtitle: subtitleParts.join(' • '),
                    onTap: () => context.push('/anime/${item.animeId}'),
                  );
                },
                childCount: data.ongoing.length >= 9 ? 9 : data.ongoing.length,
              ),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 12,
                mainAxisSpacing: 16,
                childAspectRatio: 0.46,
              ),
            ),
          ),

        // 2-row horizontally scrollable Genre section
        if (_genres.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: _SectionHeader(
              title: 'Genre',
              actionLabel: 'Lihat Semua',
              onAction: () => context.push('/genres'),
            ),
          ),
          SliverToBoxAdapter(
            child: _GenreTwoRowScroller(
              genres: _genres,
              onSelect: (genre) {
                final id = Uri.encodeComponent(genre.genreId);
                final title = Uri.encodeComponent(genre.title);
                context.push('/genre/$id?title=$title');
              },
            ),
          ),
        ],

        const SliverToBoxAdapter(child: SizedBox(height: 4)),
        ..._buildHorizontalSections(context, data),

        // 5-item vertical Rekomendasi section (no "Lihat Semua", no separate page)
        SliverToBoxAdapter(
          child: _SectionHeader(
            title: 'Rekomendasi',
            subtitle: (_personalizedRecs != null &&
                    _recSourceTitle != null &&
                    _recSourceTitle!.isNotEmpty)
                ? 'Berdasarkan tontonan terakhirmu: $_recSourceTitle'
                : 'Pilihan terbaik untuk kamu tonton',
          ),
        ),
        if (recommendations.isEmpty)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              child: AppEmptyView(
                title: 'Belum Ada Rekomendasi',
                message: 'Tonton anime terlebih dahulu untuk rekomendasi personal.',
                icon: Icons.recommend_outlined,
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.separated(
              itemCount: recommendations.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final item = recommendations[index];
                return _RecommendationListCard(
                  item: item,
                  onTap: () => context.push('/anime/${item.animeId}'),
                );
              },
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 36)),
      ],
    );
  }

  List<Widget> _buildHorizontalSections(
    BuildContext context,
    HomeData data,
  ) {
    final sections = <({String title, List<CompletedAnimeItem> items, String route})>[
      (title: 'Trending', items: data.trending, route: '/trending'),
      (title: 'Movie Pilihan', items: data.movies, route: '/movie'),
    ];

    final slivers = <Widget>[];
    for (final section in sections) {
      slivers.add(
        SliverToBoxAdapter(
          child: _SectionHeader(
            title: section.title,
            actionLabel: 'Lihat Semua',
            onAction: () => section.route == '/movie'
                ? context.go('/movie')
                : context.push(section.route),
          ),
        ),
      );
      if (section.items.isEmpty) {
        slivers.add(
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              child: AppEmptyView(
                title: 'Belum Ada ${section.title}',
                message: 'Tarik ke bawah untuk memuat ulang.',
                icon: Icons.movie_filter_outlined,
              ),
            ),
          ),
        );
      } else {
        slivers.add(
          SliverToBoxAdapter(
            child: SizedBox(
              height: 124,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                itemCount: section.items.length,
                separatorBuilder: (context, index) => const SizedBox(width: 12),
                itemBuilder: (context, index) {
                  final item = section.items[index];
                  return _CompletedHighlightCard(
                    item: item,
                    onTap: () => context.push('/anime/${item.animeId}'),
                  );
                },
              ),
            ),
          ),
        );
      }
      slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 4)));
    }
    return slivers;
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 10),
      child: Row(
        children: [
          Container(
            width: 3,
            height: subtitle != null ? 28 : 16,
            decoration: const BoxDecoration(
              color: AppColors.accentCue,
              borderRadius: BorderRadius.all(Radius.circular(2)),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.textMuted,
                          fontWeight: FontWeight.w400,
                        ),
                  ),
                ],
              ],
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(
              onPressed: onAction,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(actionLabel!),
                  const SizedBox(width: 2),
                  const Icon(Icons.chevron_right_rounded, size: 18),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _GenreTwoRowScroller extends StatelessWidget {
  const _GenreTwoRowScroller({
    required this.genres,
    required this.onSelect,
  });

  final List<GenreItem> genres;
  final ValueChanged<GenreItem> onSelect;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 92,
      child: GridView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        itemCount: genres.length,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 0.34,
        ),
        itemBuilder: (context, index) {
          final genre = genres[index];
          return Material(
            color: AppColors.surface,
            shape: const RoundedRectangleBorder(
              borderRadius: AppRadii.borderMd,
              side: BorderSide(color: AppColors.border),
            ),
            child: InkWell(
              onTap: () => onSelect(genre),
              borderRadius: AppRadii.borderMd,
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  genre.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: AppColors.textPrimary,
                      ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ContinueWatchingSection extends ConsumerWidget {
  const _ContinueWatchingSection({required this.items});

  final List<WatchHistoryItem> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(title: 'Lanjut Tonton'),
        SizedBox(
          height: 112,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (context, index) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final item = items[index];
              final progress = ref.watch(
                episodeProgressProvider.select((m) => m[item.episodeId]),
              );
              return _ContinueWatchingCard(
                item: item,
                progressFraction: progress?.progressFraction ?? 0.0,
                onTap: () {
                  context.push(
                    '/watch/${item.episodeId}',
                    extra: <String, String?>{
                      'animeId': item.animeId,
                      'animeTitle': item.animeTitle,
                      'poster': item.poster,
                    },
                  );
                },
              );
            },
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _ContinueWatchingCard extends StatelessWidget {
  const _ContinueWatchingCard({
    required this.item,
    required this.progressFraction,
    required this.onTap,
  });

  final WatchHistoryItem item;
  final double progressFraction;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return SizedBox(
      width: 248,
      child: Material(
        color: AppColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: AppRadii.borderMd,
          side: BorderSide(color: AppColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    children: [
                      Stack(
                        alignment: Alignment.center,
                        children: [
                          PosterImage(
                            imageUrl: item.poster,
                            width: 66,
                            height: 92,
                            borderRadius: AppRadii.borderSm,
                            memCacheWidth: 180,
                          ),
                          Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: AppColors.scrim,
                              shape: BoxShape.circle,
                              border: Border.all(color: AppColors.accentCue),
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              size: 20,
                              color: AppColors.onAccent,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              item.animeTitle.isNotEmpty
                                  ? item.animeTitle
                                  : item.episodeTitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.titleSmall?.copyWith(height: 1.25),
                            ),
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: const BoxDecoration(
                                color: AppColors.elevated,
                                borderRadius: AppRadii.borderSm,
                              ),
                              child: Text(
                                item.episodeTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.labelSmall?.copyWith(
                                  color: AppColors.accentText,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (progressFraction > 0.01)
                LinearProgressIndicator(
                  value: progressFraction.clamp(0.0, 1.0),
                  minHeight: 3,
                  backgroundColor: AppColors.elevated,
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    AppColors.accentCue,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompletedHighlightCard extends StatelessWidget {
  const _CompletedHighlightCard({
    required this.item,
    required this.onTap,
  });

  final CompletedAnimeItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return SizedBox(
      width: 268,
      child: Material(
        color: AppColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: AppRadii.borderMd,
          side: BorderSide(color: AppColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                PosterImage(
                  imageUrl: item.poster,
                  width: 72,
                  height: 106,
                  borderRadius: AppRadii.borderSm,
                  memCacheWidth: 200,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleSmall?.copyWith(height: 1.3),
                      ),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (item.score != null && item.score!.isNotEmpty)
                            _MetaPill(
                              icon: Icons.star_rounded,
                              label: item.score!,
                              highlight: true,
                            ),
                          if (item.episodes != null &&
                              item.episodes!.isNotEmpty)
                            _MetaPill(label: '${item.episodes} Ep'),
                        ],
                      ),
                      if (item.lastReleaseDate != null &&
                          item.lastReleaseDate!.isNotEmpty)
                        Text(
                          item.lastReleaseDate!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.labelSmall?.copyWith(
                            color: AppColors.textMuted,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RecommendationListCard extends StatelessWidget {
  const _RecommendationListCard({
    required this.item,
    required this.onTap,
  });

  final CompletedAnimeItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Material(
      color: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: AppRadii.borderMd,
        side: BorderSide(color: AppColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              PosterImage(
                imageUrl: item.poster,
                width: 64,
                height: 92,
                borderRadius: AppRadii.borderSm,
                memCacheWidth: 200,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall?.copyWith(height: 1.3),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (item.score != null && item.score!.isNotEmpty)
                          _MetaPill(
                            icon: Icons.star_rounded,
                            label: item.score!,
                            highlight: true,
                          ),
                        if (item.episodes != null && item.episodes!.isNotEmpty)
                          _MetaPill(label: '${item.episodes} Ep'),
                        if (item.status != null && item.status!.isNotEmpty)
                          _MetaPill(label: item.status!),
                      ],
                    ),
                    if (item.lastReleaseDate != null &&
                        item.lastReleaseDate!.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        item.lastReleaseDate!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelSmall?.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textMuted,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({
    required this.label,
    this.icon,
    this.highlight = false,
  });

  final String label;
  final IconData? icon;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: highlight
            ? AppColors.accent.withValues(alpha: 0.22)
            : AppColors.elevated,
        borderRadius: AppRadii.borderSm,
        border: Border.all(
          color: highlight ? AppColors.accentCue : AppColors.border,
          width: 0.75,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(
              icon,
              size: 12,
              color: highlight ? AppColors.accentText : AppColors.textMuted,
            ),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: highlight
                      ? AppColors.textPrimary
                      : AppColors.textMuted,
                  fontSize: 10.5,
                ),
          ),
        ],
      ),
    );
  }
}

class _HomeLoadingSkeleton extends StatelessWidget {
  const _HomeLoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(top: 16, bottom: 24),
      children: const [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: SkeletonBox(
            width: 150,
            height: 20,
            borderRadius: AppRadii.borderSm,
          ),
        ),
        SizedBox(height: 12),
        PosterGridSkeleton(
          itemCount: 9,
          crossAxisCount: 3,
          padding: EdgeInsets.symmetric(horizontal: 16),
          shrinkWrap: true,
          physics: NeverScrollableScrollPhysics(),
        ),
      ],
    );
  }
}
