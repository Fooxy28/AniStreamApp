import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/poster_image.dart';
import '../../core/widgets/state_views.dart';
import '../../data/models/anime_models.dart';
import '../../data/providers/app_providers.dart';

/// Top 30 Trending ranked list screen with distinct podium design for Top 1–3
/// and crimson-accented cards for Top 4–10.
class TrendingTop30Screen extends ConsumerStatefulWidget {
  const TrendingTop30Screen({super.key});

  @override
  ConsumerState<TrendingTop30Screen> createState() => _TrendingTop30ScreenState();
}

class _TrendingTop30ScreenState extends ConsumerState<TrendingTop30Screen> {
  List<SearchAnimeItem> _items = const <SearchAnimeItem>[];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool forceRefresh = false}) async {
    if (_items.isEmpty) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final result = await ref
          .read(animeRepositoryProvider)
          .getTrendingTop30(forceRefresh: forceRefresh);
      if (!mounted) return;
      setState(() {
        _items = result;
        _isLoading = false;
        _errorMessage = null;
      });
    } catch (error) {
      if (!mounted) return;
      final message = error is AppApiException
          ? error.userMessage
          : 'Gagal memuat daftar trending.';
      setState(() {
        _isLoading = false;
        if (_items.isEmpty) {
          _errorMessage = message;
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(message)),
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.local_fire_department_rounded,
              color: AppColors.accentCue,
              size: 22,
            ),
            SizedBox(width: 8),
            Text('Top 30 Trending'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Cari anime',
            onPressed: () => context.push('/search'),
            icon: const Icon(Icons.search_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: AppColors.accentCue,
        backgroundColor: AppColors.surface,
        onRefresh: () => _load(forceRefresh: true),
        child: _buildBody(context),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_isLoading && _items.isEmpty) {
      return ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: 8,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (_, _) => const SkeletonBox(
          height: 108,
          borderRadius: AppRadii.borderMd,
        ),
      );
    }

    if (_errorMessage != null && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.65,
            child: AppErrorView(
              title: 'Gagal Memuat Trending',
              message: _errorMessage!,
              onRetry: () => _load(forceRefresh: true),
            ),
          ),
        ],
      );
    }

    if (_items.isEmpty) {
      return const AppEmptyView(
        title: 'Belum Ada Trending',
        message: 'Tarik ke bawah untuk memuat ulang.',
        icon: Icons.trending_up_rounded,
      );
    }

    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
      itemCount: _items.length,
      separatorBuilder: (_, index) => SizedBox(height: index < 10 ? 12 : 8),
      itemBuilder: (context, index) {
        final item = _items[index];
        final rank = index + 1;
        if (rank <= 3) {
          return _PodiumTrendingCard(
            rank: rank,
            item: item,
            onTap: () => context.push('/anime/${item.animeId}'),
          );
        }
        if (rank <= 10) {
          return _TopTenTrendingCard(
            rank: rank,
            item: item,
            onTap: () => context.push('/anime/${item.animeId}'),
          );
        }
        return _StandardTrendingCard(
          rank: rank,
          item: item,
          onTap: () => context.push('/anime/${item.animeId}'),
        );
      },
    );
  }
}

class _PodiumTrendingCard extends StatelessWidget {
  const _PodiumTrendingCard({
    required this.rank,
    required this.item,
    required this.onTap,
  });

  final int rank;
  final SearchAnimeItem item;
  final VoidCallback onTap;

  Color get _medalColor {
    switch (rank) {
      case 1:
        return const Color(0xFFFFD54F);
      case 2:
        return const Color(0xFFCFD8DC);
      default:
        return const Color(0xFFFFAB70);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final accent = _medalColor;

    return Material(
      color: Colors.transparent,
      borderRadius: AppRadii.borderLg,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: AppRadii.borderLg,
            border: Border.all(
              color: accent.withValues(alpha: rank == 1 ? 0.85 : 0.55),
              width: rank == 1 ? 1.6 : 1.1,
            ),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                accent.withValues(alpha: rank == 1 ? 0.2 : 0.12),
                AppColors.surface,
                AppColors.canvas,
              ],
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 44,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      rank == 1
                          ? Icons.workspace_premium_rounded
                          : Icons.military_tech_rounded,
                      color: accent,
                      size: rank == 1 ? 28 : 24,
                    ),
                    Text(
                      '#$rank',
                      style: textTheme.headlineSmall?.copyWith(
                        color: accent,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              PosterImage(
                imageUrl: item.poster,
                width: 80,
                height: 116,
                borderRadius: AppRadii.borderMd,
                memCacheWidth: 240,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.2),
                        borderRadius: AppRadii.borderSm,
                        border: Border.all(color: accent.withValues(alpha: 0.5)),
                      ),
                      child: Text(
                        rank == 1 ? 'JUARA #1' : 'TOP $rank',
                        style: textTheme.labelSmall?.copyWith(
                          color: accent,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleMedium?.copyWith(height: 1.25),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (item.score != null && item.score!.isNotEmpty)
                          _RankPill(
                            icon: Icons.star_rounded,
                            iconColor: const Color(0xFFFFD54F),
                            label: item.score!,
                          ),
                        if (item.episodes != null && item.episodes!.isNotEmpty)
                          _RankPill(label: '${item.episodes} Ep'),
                        if (item.type != null && item.type!.isNotEmpty)
                          _RankPill(label: item.type!),
                      ],
                    ),
                    if (item.genres.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        item.genres.take(3).map((g) => g.title).join(' • '),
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
            ],
          ),
        ),
      ),
    );
  }
}

class _TopTenTrendingCard extends StatelessWidget {
  const _TopTenTrendingCard({
    required this.rank,
    required this.item,
    required this.onTap,
  });

  final int rank;
  final SearchAnimeItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Material(
      color: AppColors.surface,
      borderRadius: AppRadii.borderMd,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: AppRadii.borderMd,
            border: Border.all(
              color: AppColors.accentCue.withValues(alpha: 0.45),
            ),
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [
                AppColors.accent.withValues(alpha: 0.14),
                AppColors.surface,
              ],
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 40,
                child: Text(
                  '$rank',
                  textAlign: TextAlign.center,
                  style: textTheme.headlineMedium?.copyWith(
                    color: AppColors.accentText,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              PosterImage(
                imageUrl: item.poster,
                width: 68,
                height: 98,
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
                          _RankPill(
                            icon: Icons.star_rounded,
                            iconColor: const Color(0xFFFFD54F),
                            label: item.score!,
                          ),
                        if (item.status != null && item.status!.isNotEmpty)
                          _RankPill(label: item.status!),
                        if (item.episodes != null && item.episodes!.isNotEmpty)
                          _RankPill(label: '${item.episodes} Ep'),
                      ],
                    ),
                    if (item.genres.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        item.genres.take(2).map((g) => g.title).join(' • '),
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
            ],
          ),
        ),
      ),
    );
  }
}

class _StandardTrendingCard extends StatelessWidget {
  const _StandardTrendingCard({
    required this.rank,
    required this.item,
    required this.onTap,
  });

  final int rank;
  final SearchAnimeItem item;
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
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              SizedBox(
                width: 34,
                child: Text(
                  '$rank',
                  textAlign: TextAlign.center,
                  style: textTheme.titleSmall?.copyWith(
                    color: AppColors.textMuted,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              PosterImage(
                imageUrl: item.poster,
                width: 52,
                height: 76,
                borderRadius: AppRadii.borderSm,
                memCacheWidth: 160,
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
                      style: textTheme.titleSmall?.copyWith(height: 1.25),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        if (item.score != null && item.score!.isNotEmpty) ...[
                          const Icon(
                            Icons.star_rounded,
                            size: 13,
                            color: Color(0xFFFFD54F),
                          ),
                          const SizedBox(width: 3),
                          Text(
                            item.score!,
                            style: textTheme.labelSmall?.copyWith(
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: Text(
                            [
                              if (item.type != null && item.type!.isNotEmpty)
                                item.type!,
                              if (item.episodes != null &&
                                  item.episodes!.isNotEmpty)
                                '${item.episodes} Ep',
                            ].join(' • '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.labelSmall?.copyWith(
                              color: AppColors.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RankPill extends StatelessWidget {
  const _RankPill({
    required this.label,
    this.icon,
    this.iconColor,
  });

  final String label;
  final IconData? icon;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.elevated,
        borderRadius: AppRadii.borderSm,
        border: Border.all(color: AppColors.border, width: 0.75),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11.5, color: iconColor ?? AppColors.textMuted),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppColors.textPrimary,
                  fontSize: 10.5,
                ),
          ),
        ],
      ),
    );
  }
}
