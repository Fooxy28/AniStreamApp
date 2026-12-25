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

/// Main home tab showing continue watching, ongoing anime grid, and completed
/// anime highlights.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  HomeData? _homeData;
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
      final data = await ref
          .read(animeRepositoryProvider)
          .getHome(forceRefresh: forceRefresh);
      if (!mounted) return;
      setState(() {
        _homeData = data;
        _isLoading = false;
        _errorMessage = null;
      });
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
                childCount: data.ongoing.length,
              ),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 12,
                mainAxisSpacing: 16,
                childAspectRatio: 0.50,
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 8)),
        ..._buildHorizontalSections(context, data),
        const SliverToBoxAdapter(child: SizedBox(height: 28)),
      ],
    );
  }

  List<Widget> _buildHorizontalSections(
    BuildContext context,
    HomeData data,
  ) {
    final sections = <({String title, List<CompletedAnimeItem> items, String route})>[
      (title: 'Trending', items: data.trending, route: '/trending'),
      (title: 'Film Pilihan', items: data.movies, route: '/movie'),
      (title: 'Rekomendasi', items: data.recommendations, route: '/recommendation'),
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
    this.actionLabel,
    this.onAction,
  });

  final String title;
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
            height: 16,
            decoration: const BoxDecoration(
              color: AppColors.accentCue,
              borderRadius: BorderRadius.all(Radius.circular(2)),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleLarge,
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

class _ContinueWatchingSection extends StatelessWidget {
  const _ContinueWatchingSection({required this.items});

  final List<WatchHistoryItem> items;

  @override
  Widget build(BuildContext context) {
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
              return _ContinueWatchingCard(
                item: item,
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
    required this.onTap,
  });

  final WatchHistoryItem item;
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
                      height: 94,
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
