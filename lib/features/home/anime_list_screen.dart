import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/anime_poster_card.dart';
import '../../core/widgets/state_views.dart';
import '../../data/models/anime_models.dart';
import '../../data/providers/app_providers.dart';

/// Paginated full catalog screen for either Ongoing (`/ongoing-anime`) or
/// Completed (`/complete-anime`) anime.
class AnimeListScreen extends ConsumerStatefulWidget {
  const AnimeListScreen({
    super.key,
    required this.isOngoing,
  });

  final bool isOngoing;

  @override
  ConsumerState<AnimeListScreen> createState() => _AnimeListScreenState();
}

class _AnimeListScreenState extends ConsumerState<AnimeListScreen> {
  final ScrollController _scrollController = ScrollController();

  final List<_AnimeCardEntry> _items = <_AnimeCardEntry>[];
  int _currentPage = 1;
  bool _hasNextPage = true;
  bool _isInitialLoading = true;
  bool _isLoadingMore = false;
  String? _initialError;
  String? _loadMoreError;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _fetchPage(1);
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_isInitialLoading || _isLoadingMore || !_hasNextPage) return;
    if (_loadMoreError != null) return;

    final maxScroll = _scrollController.position.maxScrollExtent;
    final currentScroll = _scrollController.position.pixels;
    if (maxScroll - currentScroll <= 320) {
      _fetchPage(_currentPage + 1);
    }
  }

  Future<void> _fetchPage(int page, {bool forceRefresh = false}) async {
    final isFirstPage = page == 1;
    if (isFirstPage) {
      setState(() {
        if (_items.isEmpty) {
          _isInitialLoading = true;
        }
        _initialError = null;
        _loadMoreError = null;
      });
    } else {
      setState(() {
        _isLoadingMore = true;
        _loadMoreError = null;
      });
    }

    try {
      final repo = ref.read(animeRepositoryProvider);
      final List<_AnimeCardEntry> mapped;
      final PaginationInfo pagination;

      if (widget.isOngoing) {
        final result = await repo.getOngoingAnime(
          page: page,
          forceRefresh: forceRefresh,
        );
        pagination = result.pagination;
        mapped = result.items
            .map((item) => _AnimeCardEntry.fromOngoing(item))
            .toList(growable: false);
      } else {
        final result = await repo.getCompleteAnime(
          page: page,
          forceRefresh: forceRefresh,
        );
        pagination = result.pagination;
        mapped = result.items
            .map((item) => _AnimeCardEntry.fromCompleted(item))
            .toList(growable: false);
      }

      if (!mounted) return;
      setState(() {
        if (isFirstPage) {
          _items
            ..clear()
            ..addAll(mapped);
        } else {
          final existingIds = _items.map((e) => e.animeId).toSet();
          for (final entry in mapped) {
            if (existingIds.add(entry.animeId)) {
              _items.add(entry);
            }
          }
        }
        _currentPage = pagination.currentPage;
        _hasNextPage = pagination.hasNextPage && mapped.isNotEmpty;
        _isInitialLoading = false;
        _isLoadingMore = false;
        _initialError = null;
        _loadMoreError = null;
      });
    } catch (error) {
      if (!mounted) return;
      final message = error is AppApiException
          ? error.userMessage
          : 'Gagal memuat daftar anime. Silakan coba lagi.';
      setState(() {
        _isInitialLoading = false;
        _isLoadingMore = false;
        if (isFirstPage && _items.isEmpty) {
          _initialError = message;
        } else if (isFirstPage) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(message)),
          );
        } else {
          _loadMoreError = message;
        }
      });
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
    final title = widget.isOngoing ? 'Sedang Tayang' : 'Anime Tamat';

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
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
        onRefresh: () => _fetchPage(1, forceRefresh: true),
        child: _buildBody(context),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_isInitialLoading && _items.isEmpty) {
      return const PosterGridSkeleton(itemCount: 12);
    }

    if (_initialError != null && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.65,
            child: AppErrorView(
              title: 'Gagal Memuat Daftar',
              message: _initialError!,
              onRetry: () => _fetchPage(1, forceRefresh: true),
            ),
          ),
        ],
      );
    }

    if (_items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.65,
            child: const AppEmptyView(
              title: 'Daftar Anime Kosong',
              message: 'Tarik ke bawah untuk memuat ulang.',
              icon: Icons.movie_outlined,
            ),
          ),
        ],
      );
    }

    final columns = _columnsForWidth(MediaQuery.sizeOf(context).width);

    return CustomScrollView(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          sliver: SliverGrid(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final item = _items[index];
                return AnimePosterCard(
                  title: item.title,
                  posterUrl: item.poster,
                  topLeftBadge: item.topLeftBadge,
                  topLeftBadgeAccent: widget.isOngoing,
                  topRightBadge: item.topRightBadge,
                  subtitle: item.subtitle,
                  onTap: () => context.push('/anime/${item.animeId}'),
                );
              },
              childCount: _items.length,
            ),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: 12,
              mainAxisSpacing: 16,
              childAspectRatio: 0.50,
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: _PaginationFooter(
            isLoadingMore: _isLoadingMore,
            hasNextPage: _hasNextPage,
            errorMessage: _loadMoreError,
            onRetry: () => _fetchPage(_currentPage + 1),
          ),
        ),
      ],
    );
  }
}

class _AnimeCardEntry {
  const _AnimeCardEntry({
    required this.animeId,
    required this.title,
    required this.poster,
    this.topLeftBadge,
    this.topRightBadge,
    this.subtitle,
  });

  final String animeId;
  final String title;
  final String poster;
  final String? topLeftBadge;
  final String? topRightBadge;
  final String? subtitle;

  factory _AnimeCardEntry.fromOngoing(OngoingAnimeItem item) {
    final subtitleParts = <String>[
      if (item.releaseDay != null && item.releaseDay!.isNotEmpty)
        item.releaseDay!,
      if (item.latestReleaseDate != null && item.latestReleaseDate!.isNotEmpty)
        item.latestReleaseDate!,
    ];

    return _AnimeCardEntry(
      animeId: item.animeId,
      title: item.title,
      poster: item.poster,
      topLeftBadge: (item.episodes != null && item.episodes!.isNotEmpty)
          ? 'Ep ${item.episodes}'
          : null,
      subtitle: subtitleParts.join(' • '),
    );
  }

  factory _AnimeCardEntry.fromCompleted(CompletedAnimeItem item) {
    return _AnimeCardEntry(
      animeId: item.animeId,
      title: item.title,
      poster: item.poster,
      topLeftBadge: (item.episodes != null && item.episodes!.isNotEmpty)
          ? '${item.episodes} Ep'
          : null,
      topRightBadge:
          (item.score != null && item.score!.isNotEmpty) ? '★ ${item.score}' : null,
      subtitle: item.lastReleaseDate,
    );
  }
}

class _PaginationFooter extends StatelessWidget {
  const _PaginationFooter({
    required this.isLoadingMore,
    required this.hasNextPage,
    required this.errorMessage,
    required this.onRetry,
  });

  final bool isLoadingMore;
  final bool hasNextPage;
  final String? errorMessage;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (isLoadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
        ),
      );
    }

    if (errorMessage != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: Column(
          children: [
            Text(
              errorMessage!,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Muat Halaman Berikutnya'),
            ),
          ],
        ),
      );
    }

    if (!hasNextPage) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        child: Center(
          child: Text(
            'Semua anime sudah ditampilkan.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      );
    }

    return const SizedBox(height: 24);
  }
}
