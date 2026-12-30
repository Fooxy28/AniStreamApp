import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/anime_text_utils.dart';
import '../../core/widgets/anime_poster_card.dart';
import '../../core/widgets/state_views.dart';
import '../../data/models/anime_models.dart';
import '../../data/providers/app_providers.dart';

/// Non-endless "Sedang Tayang" screen strictly scoped to the last 7 days,
/// grouped by Indonesian weekday headers (`Hari Ini (Selasa)`, `Kemarin (Senin)`, ...).
class OngoingScheduleScreen extends ConsumerStatefulWidget {
  const OngoingScheduleScreen({super.key});

  @override
  ConsumerState<OngoingScheduleScreen> createState() =>
      _OngoingScheduleScreenState();
}

class _OngoingScheduleScreenState extends ConsumerState<OngoingScheduleScreen> {
  List<OngoingAnimeItem> _items = const <OngoingAnimeItem>[];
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
          .getOngoingLastWeek(forceRefresh: forceRefresh);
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
          : 'Gagal memuat jadwal sedang tayang.';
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

  List<({String label, List<OngoingAnimeItem> items})> _groupByDay(
    List<OngoingAnimeItem> source,
  ) {
    final now = DateTime.now();
    final buckets = <String, ({DateTime sortKey, List<OngoingAnimeItem> items})>{};
    for (final item in source) {
      final date = item.updatedAt;
      final label = date != null ? indonesianDayLabel(date, now: now) : 'Rilis Terbaru';
      final sortKey = date != null
          ? DateTime(date.year, date.month, date.day)
          : DateTime.fromMillisecondsSinceEpoch(0);
      final bucket = buckets.putIfAbsent(
        label,
        () => (sortKey: sortKey, items: <OngoingAnimeItem>[]),
      );
      bucket.items.add(item);
    }

    final ordered = buckets.entries.toList()
      ..sort((a, b) => b.value.sortKey.compareTo(a.value.sortKey));
    return ordered
        .map((e) => (label: e.key, items: e.value.items))
        .toList(growable: false);
  }

  int _columnsForWidth(double width) {
    if (width >= 720) return 5;
    if (width >= 540) return 4;
    if (width >= 340) return 3;
    return 2;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sedang Tayang'),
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
      return const PosterGridSkeleton(itemCount: 9);
    }

    if (_errorMessage != null && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.65,
            child: AppErrorView(
              title: 'Gagal Memuat Jadwal',
              message: _errorMessage!,
              onRetry: () => _load(forceRefresh: true),
            ),
          ),
        ],
      );
    }

    if (_items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(
            height: 360,
            child: AppEmptyView(
              title: 'Belum Ada Rilis Minggu Ini',
              message: 'Tarik ke bawah untuk memuat ulang jadwal terbaru.',
              icon: Icons.live_tv_outlined,
            ),
          ),
        ],
      );
    }

    final groups = _groupByDay(_items);
    final columns = _columnsForWidth(MediaQuery.sizeOf(context).width);

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        for (final group in groups) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: AppColors.accentCue,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      group.label,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            color: AppColors.textPrimary,
                          ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.elevated,
                      borderRadius: AppRadii.borderSm,
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Text(
                      '${group.items.length} anime',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverGrid(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final item = group.items[index];
                  final epBadge =
                      (item.episodes != null && item.episodes!.isNotEmpty)
                          ? 'Ep ${item.episodes}'
                          : null;
                  final scoreBadge =
                      (item.score != null && item.score!.isNotEmpty)
                          ? '★ ${item.score}'
                          : null;
                  return AnimePosterCard(
                    title: item.title,
                    posterUrl: item.poster,
                    topLeftBadge: epBadge,
                    topLeftBadgeAccent: true,
                    topRightBadge: scoreBadge,
                    subtitle: item.type ??
                        (item.genres.isNotEmpty ? item.genres.first.title : null),
                    onTap: () => context.push('/anime/${item.animeId}'),
                  );
                },
                childCount: group.items.length,
              ),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 12,
                mainAxisSpacing: 16,
                childAspectRatio: 0.46,
              ),
            ),
          ),
        ],
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 36),
            child: Column(
              children: [
                const Divider(),
                const SizedBox(height: 12),
                Text(
                  'Menampilkan anime rilis 1 minggu terakhir.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textMuted,
                      ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
