import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/anime_poster_card.dart';
import '../../core/widgets/state_views.dart';
import '../../data/models/anime_models.dart';
import '../../data/providers/app_providers.dart';

/// Explore tab with two sub-tabs:
/// 1. **Katalog** — Ongoing, Trending, Film, dan Rekomendasi dari AnimeLovers.
/// 2. **Genre** — daftar genre yang diagregasi dari payload series.
class ExploreScreen extends StatelessWidget {
  const ExploreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Jelajah'),
          actions: [
            IconButton(
              tooltip: 'Cari anime',
              onPressed: () => context.push('/search'),
              icon: const Icon(Icons.search_rounded),
            ),
            const SizedBox(width: 4),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Katalog'),
              Tab(text: 'Genre'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _CatalogExploreTab(),
            _GenreExploreTab(),
          ],
        ),
      ),
    );
  }
}

class _CatalogOption {
  const _CatalogOption(this.value, this.label);

  final String value;
  final String label;
}

const List<_CatalogOption> _kCatalogOptions = <_CatalogOption>[
  _CatalogOption('ongoing', 'Sedang Tayang'),
  _CatalogOption('trending', 'Trending'),
  _CatalogOption('movie', 'Film'),
  _CatalogOption('recommendation', 'Rekomendasi'),
];

class _CatalogExploreTab extends ConsumerStatefulWidget {
  const _CatalogExploreTab();

  @override
  ConsumerState<_CatalogExploreTab> createState() => _CatalogExploreTabState();
}

class _CatalogExploreTabState extends ConsumerState<_CatalogExploreTab>
    with AutomaticKeepAliveClientMixin {
  final ScrollController _scrollController = ScrollController();

  String _selectedCategory = 'trending';
  final List<SearchAnimeItem> _items = <SearchAnimeItem>[];
  int _currentPage = 1;
  bool _hasNextPage = true;
  bool _isInitialLoading = true;
  bool _isLoadingMore = false;
  String? _initialError;
  String? _loadMoreError;
  int _requestToken = 0;

  @override
  bool get wantKeepAlive => true;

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

  void _applyCategory(String value) {
    if (value == _selectedCategory) return;
    setState(() {
      _selectedCategory = value;
      _items.clear();
      _currentPage = 1;
      _hasNextPage = true;
      _initialError = null;
      _loadMoreError = null;
      _isInitialLoading = true;
      _isLoadingMore = false;
    });
    _fetchPage(1);
  }

  Future<void> _fetchPage(int page, {bool forceRefresh = false}) async {
    final token = ++_requestToken;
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
      final result = await ref.read(animeRepositoryProvider).getCatalogList(
            _selectedCategory,
            page: page,
            forceRefresh: forceRefresh,
          );
      if (!mounted || token != _requestToken) return;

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
      if (!mounted || token != _requestToken) return;
      final message = error is AppApiException
          ? error.userMessage
          : 'Gagal memuat katalog. Silakan coba lagi.';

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
    super.build(context);

    return Column(
      children: [
        Container(
          color: AppColors.canvas,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _kCatalogOptions.map((option) {
                final selected = option.value == _selectedCategory;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(option.label),
                    selected: selected,
                    showCheckmark: false,
                    onSelected: (_) => _applyCategory(option.value),
                  ),
                );
              }).toList(growable: false),
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: RefreshIndicator(
            color: AppColors.accentCue,
            backgroundColor: AppColors.surface,
            onRefresh: () => _fetchPage(1, forceRefresh: true),
            child: _buildGridBody(context),
          ),
        ),
      ],
    );
  }

  Widget _buildGridBody(BuildContext context) {
    if (_isInitialLoading && _items.isEmpty) {
      return const PosterGridSkeleton(itemCount: 9);
    }

    if (_initialError != null && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: 360,
            child: AppErrorView(
              title: 'Gagal Memuat Katalog',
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
        children: const [
          SizedBox(
            height: 360,
            child: AppEmptyView(
              title: 'Katalog Kosong',
              message: 'Coba pilih kategori lain atau tarik ke bawah untuk memuat ulang.',
              icon: Icons.calendar_month_outlined,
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
                final subtitleParts = <String>[
                  if (item.type != null && item.type!.isNotEmpty) item.type!,
                  if (item.genres.isNotEmpty) item.genres.first.title,
                ];
                return AnimePosterCard(
                  title: item.title,
                  posterUrl: item.poster,
                  topLeftBadge:
                      (item.status != null && item.status!.isNotEmpty)
                          ? item.status
                          : null,
                  topLeftBadgeAccent:
                      item.status?.toLowerCase().contains('ongoing') ?? false,
                  topRightBadge: (item.score != null && item.score!.isNotEmpty)
                      ? '★ ${item.score}'
                      : null,
                  subtitle: subtitleParts.join(' • '),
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
        SliverToBoxAdapter(child: _buildFooter(context)),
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
            'Akhir daftar katalog ini.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      );
    }

    return const SizedBox(height: 24);
  }
}

class _GenreExploreTab extends ConsumerStatefulWidget {
  const _GenreExploreTab();

  @override
  ConsumerState<_GenreExploreTab> createState() => _GenreExploreTabState();
}

class _GenreExploreTabState extends ConsumerState<_GenreExploreTab>
    with AutomaticKeepAliveClientMixin {
  List<GenreItem> _genres = const <GenreItem>[];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _loadGenres();
  }

  Future<void> _loadGenres({bool forceRefresh = false}) async {
    if (_genres.isEmpty) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      final genres = await ref
          .read(animeRepositoryProvider)
          .getGenres(forceRefresh: forceRefresh);
      if (!mounted) return;
      setState(() {
        _genres = genres;
        _isLoading = false;
        _errorMessage = null;
      });
    } catch (error) {
      if (!mounted) return;
      final message = error is AppApiException
          ? error.userMessage
          : 'Gagal memuat daftar genre.';
      setState(() {
        _isLoading = false;
        _errorMessage = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    if (_isLoading && _genres.isEmpty) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2.5));
    }

    if (_errorMessage != null && _genres.isEmpty) {
      return AppErrorView(
        title: 'Gagal Memuat Genre',
        message: _errorMessage!,
        onRetry: () => _loadGenres(forceRefresh: true),
      );
    }

    if (_genres.isEmpty) {
      return const AppEmptyView(
        title: 'Belum Ada Genre',
        message: 'Tarik ke bawah untuk memuat ulang daftar genre.',
        icon: Icons.category_outlined,
      );
    }

    return RefreshIndicator(
      color: AppColors.accentCue,
      backgroundColor: AppColors.surface,
      onRefresh: () => _loadGenres(forceRefresh: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          Text(
            'Pilih genre untuk melihat daftar anime.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.textMuted,
                ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _genres.map((genre) {
              return ActionChip(
                label: Text(genre.title),
                onPressed: () {
                  final encodedId = Uri.encodeComponent(genre.genreId);
                  final encodedTitle = Uri.encodeComponent(genre.title);
                  context.push('/genre/$encodedId?title=$encodedTitle');
                },
              );
            }).toList(growable: false),
          ),
        ],
      ),
    );
  }
}
