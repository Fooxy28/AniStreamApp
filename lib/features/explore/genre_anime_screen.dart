import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/anime_poster_card.dart';
import '../../core/widgets/state_views.dart';
import '../../data/models/anime_models.dart';
import '../../data/providers/app_providers.dart';

/// Paginated anime catalog filtered by a specific AnimeLovers genre.
class GenreAnimeScreen extends ConsumerStatefulWidget {
  const GenreAnimeScreen({
    super.key,
    required this.genreId,
    this.genreTitle,
  });

  final String genreId;
  final String? genreTitle;

  @override
  ConsumerState<GenreAnimeScreen> createState() => _GenreAnimeScreenState();
}

class _GenreAnimeScreenState extends ConsumerState<GenreAnimeScreen> {
  final ScrollController _scrollController = ScrollController();

  final List<SearchAnimeItem> _items = <SearchAnimeItem>[];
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
      final result = await ref
          .read(animeRepositoryProvider)
          .getGenreAnime(
            widget.genreTitle?.trim().isNotEmpty == true
                ? widget.genreTitle!.trim()
                : widget.genreId,
            page: page,
            forceRefresh: forceRefresh,
          );
      if (!mounted) return;

      setState(() {
        if (isFirstPage) {
          _items
            ..clear()
            ..addAll(result.items);
        } else {
          final existingIds = _items.map((e) => e.animeId).toSet();
          for (final item in result.items) {
            if (existingIds.add(item.animeId)) {
              _items.add(item);
            }
          }
        }
        _currentPage = result.pagination.currentPage;
        _hasNextPage = result.pagination.hasNextPage && result.items.isNotEmpty;
        _isInitialLoading = false;
        _isLoadingMore = false;
        _initialError = null;
        _loadMoreError = null;
      });
    } catch (error) {
      if (!mounted) return;
      final message = error is AppApiException
          ? error.userMessage
          : 'Gagal memuat anime genre ini. Silakan coba lagi.';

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

  String _displayTitle() {
    final explicit = widget.genreTitle?.trim();
    if (explicit != null && explicit.isNotEmpty) {
      return explicit;
    }
    return widget.genreId
        .split('-')
        .where((part) => part.isNotEmpty)
        .map((part) => part[0].toUpperCase() + part.substring(1))
        .join(' ');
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
        title: Text(_displayTitle()),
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
              title: 'Gagal Memuat Genre',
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
              title: 'Belum Ada Anime',
              message: 'Tidak ada anime yang ditemukan pada genre ini.',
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
                final epBadge =
                    (item.episodes != null && item.episodes!.isNotEmpty)
                        ? '${item.episodes} Ep'
                        : item.status;
                final scoreBadge =
                    (item.score != null && item.score!.isNotEmpty)
                        ? '★ ${item.score}'
                        : null;
                final firstGenre =
                    item.genres.isNotEmpty ? item.genres.first.title : null;
                return AnimePosterCard(
                  title: item.title,
                  posterUrl: item.poster,
                  topLeftBadge: epBadge,
                  topRightBadge: scoreBadge,
                  subtitle: firstGenre,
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
          child: _buildFooter(context),
        ),
      ],
    );
  }

  Widget _buildFooter(BuildContext context) {
    if (_isLoadingMore) {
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

    if (_loadMoreError != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: Column(
          children: [
            Text(
              _loadMoreError!,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _fetchPage(_currentPage + 1),
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Muat Halaman Berikutnya'),
            ),
          ],
        ),
      );
    }

    if (!_hasNextPage) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
        child: Center(
          child: Text(
            'Semua anime pada genre ini sudah ditampilkan.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      );
    }

    return const SizedBox(height: 24);
  }
}
