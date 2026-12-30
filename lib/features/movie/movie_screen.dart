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

const List<({String value, String label})> _kMovieSorts =
    <({String value, String label})>[
  (value: 'newest', label: 'Terbaru Rilis'),
  (value: 'rating', label: 'Skor Tertinggi'),
  (value: 'az', label: 'Judul A–Z'),
  (value: 'za', label: 'Judul Z–A'),
  (value: 'oldest', label: 'Terlama Rilis'),
];

/// Vertical list-card Movie catalog with sort, genre, and year filtering.
class MovieScreen extends ConsumerStatefulWidget {
  const MovieScreen({super.key});

  @override
  ConsumerState<MovieScreen> createState() => _MovieScreenState();
}

class _MovieScreenState extends ConsumerState<MovieScreen> {
  final ScrollController _scrollController = ScrollController();

  final List<SearchAnimeItem> _items = <SearchAnimeItem>[];
  List<GenreItem> _genres = const <GenreItem>[];

  String _sort = 'newest';
  String? _selectedGenre;
  int? _selectedYear;

  int _currentPage = 1;
  bool _hasNextPage = true;
  bool _isInitialLoading = true;
  bool _isLoadingMore = false;
  String? _initialError;
  String? _loadMoreError;
  int _requestToken = 0;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _fetchPage(1);
    _loadGenres();
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  Future<void> _loadGenres() async {
    try {
      final genres = await ref.read(animeRepositoryProvider).getGenres();
      if (!mounted) return;
      setState(() => _genres = genres);
    } catch (_) {}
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

  void _applyFilters({
    String? sort,
    String? genre,
    bool clearGenre = false,
    int? year,
    bool clearYear = false,
  }) {
    setState(() {
      if (sort != null) _sort = sort;
      if (clearGenre) {
        _selectedGenre = null;
      } else if (genre != null) {
        _selectedGenre = genre;
      }
      if (clearYear) {
        _selectedYear = null;
      } else if (year != null) {
        _selectedYear = year;
      }
      _items.clear();
      _currentPage = 1;
      _hasNextPage = true;
      _initialError = null;
      _loadMoreError = null;
      _isInitialLoading = true;
    });
    _fetchPage(1);
  }

  Future<void> _fetchPage(int page, {bool forceRefresh = false}) async {
    final token = ++_requestToken;
    final isFirst = page == 1;
    if (isFirst) {
      setState(() {
        if (_items.isEmpty) _isInitialLoading = true;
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
      final collected = <SearchAnimeItem>[];
      var lastPage = page;
      var hasMore = true;
      final existingIds = isFirst
          ? <String>{}
          : _items.map((e) => e.animeId).toSet();

      // If a strict year filter is active, scan up to 3 pages per step so results appear quickly.
      final maxScans = _selectedYear != null ? 3 : 1;
      for (var i = 0; i < maxScans; i++) {
        final targetPage = page + i;
        final result = await repo.getMovies(
          genre: _selectedGenre,
          year: _selectedYear,
          sort: _sort,
          page: targetPage,
          forceRefresh: forceRefresh && i == 0,
        );
        if (!mounted || token != _requestToken) return;
        lastPage = result.pagination.currentPage;
        hasMore = result.pagination.hasNextPage;
        for (final item in result.items) {
          if (existingIds.add(item.animeId)) {
            collected.add(item);
          }
        }
        if (!hasMore || collected.length >= 6) break;
      }

      setState(() {
        if (isFirst) {
          _items
            ..clear()
            ..addAll(collected);
        } else {
          _items.addAll(collected);
        }
        _sortLocal(_items);
        _currentPage = lastPage;
        _hasNextPage = hasMore;
        _isInitialLoading = false;
        _isLoadingMore = false;
        _initialError = null;
        _loadMoreError = null;
      });
    } catch (error) {
      if (!mounted || token != _requestToken) return;
      final message = error is AppApiException
          ? error.userMessage
          : 'Gagal memuat daftar movie.';
      setState(() {
        _isInitialLoading = false;
        _isLoadingMore = false;
        if (isFirst && _items.isEmpty) {
          _initialError = message;
        } else if (isFirst) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(message)),
          );
        } else {
          _loadMoreError = message;
        }
      });
    }
  }

  void _sortLocal(List<SearchAnimeItem> list) {
    switch (_sort) {
      case 'rating':
        list.sort((a, b) => b.scoreValue.compareTo(a.scoreValue));
      case 'az':
        list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      case 'za':
        list.sort((a, b) => b.title.toLowerCase().compareTo(a.title.toLowerCase()));
      case 'newest':
        list.sort((a, b) {
          final da = a.releaseDate ?? DateTime.fromMillisecondsSinceEpoch(0);
          final db = b.releaseDate ?? DateTime.fromMillisecondsSinceEpoch(0);
          return db.compareTo(da);
        });
      case 'oldest':
        list.sort((a, b) {
          final da = a.releaseDate ?? DateTime(9999);
          final db = b.releaseDate ?? DateTime(9999);
          return da.compareTo(db);
        });
    }
  }

  String get _sortLabel => _kMovieSorts
      .firstWhere((e) => e.value == _sort, orElse: () => _kMovieSorts.first)
      .label;

  void _showSortSheet() {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: AppColors.surface,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                'Urutkan Movie',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            for (final option in _kMovieSorts)
              ListTile(
                title: Text(option.label),
                trailing: _sort == option.value
                    ? const Icon(Icons.check_rounded, color: AppColors.accentCue)
                    : null,
                onTap: () {
                  Navigator.pop(sheetCtx);
                  if (option.value != _sort) {
                    _applyFilters(sort: option.value);
                  }
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _showGenreSheet() {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (sheetCtx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.68,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Pilih Genre',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (_selectedGenre != null)
                      TextButton(
                        onPressed: () {
                          Navigator.pop(sheetCtx);
                          _applyFilters(clearGenre: true);
                        },
                        child: const Text('Reset'),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Semua'),
                          selected: _selectedGenre == null,
                          showCheckmark: false,
                          onSelected: (_) {
                            Navigator.pop(sheetCtx);
                            _applyFilters(clearGenre: true);
                          },
                        ),
                        ..._genres.map((g) {
                          final selected = _selectedGenre == g.title;
                          return ChoiceChip(
                            label: Text(g.title),
                            selected: selected,
                            showCheckmark: false,
                            onSelected: (_) {
                              Navigator.pop(sheetCtx);
                              _applyFilters(genre: g.title);
                            },
                          );
                        }),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showYearSheet() {
    final currentYear = DateTime.now().year;
    final years = <int>[
      for (var y = currentYear; y >= 2000; y--) y,
      -1,
    ];
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (sheetCtx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.6,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Pilih Tahun Rilis',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (_selectedYear != null)
                      TextButton(
                        onPressed: () {
                          Navigator.pop(sheetCtx);
                          _applyFilters(clearYear: true);
                        },
                        child: const Text('Reset'),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Semua'),
                          selected: _selectedYear == null,
                          showCheckmark: false,
                          onSelected: (_) {
                            Navigator.pop(sheetCtx);
                            _applyFilters(clearYear: true);
                          },
                        ),
                        ...years.map((y) {
                          final label = y == -1 ? '< 2000' : '$y';
                          return ChoiceChip(
                            label: Text(label),
                            selected: _selectedYear == y,
                            showCheckmark: false,
                            onSelected: (_) {
                              Navigator.pop(sheetCtx);
                              _applyFilters(year: y);
                            },
                          );
                        }),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final yearLabel = _selectedYear == null
        ? 'Tahun'
        : (_selectedYear == -1 ? '< 2000' : '$_selectedYear');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Movie'),
        actions: [
          IconButton(
            tooltip: 'Cari anime',
            onPressed: () => context.push('/search'),
            icon: const Icon(Icons.search_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            color: AppColors.canvas,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ActionChip(
                    avatar: const Icon(
                      Icons.sort_rounded,
                      size: 16,
                      color: AppColors.accentText,
                    ),
                    label: Text(_sortLabel),
                    onPressed: _showSortSheet,
                  ),
                  const SizedBox(width: 8),
                  FilterChip(
                    label: Text(_selectedGenre ?? 'Genre'),
                    selected: _selectedGenre != null,
                    showCheckmark: false,
                    onSelected: (_) => _showGenreSheet(),
                  ),
                  const SizedBox(width: 8),
                  FilterChip(
                    label: Text(yearLabel),
                    selected: _selectedYear != null,
                    showCheckmark: false,
                    onSelected: (_) => _showYearSheet(),
                  ),
                  if (_selectedGenre != null || _selectedYear != null) ...[
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () =>
                          _applyFilters(clearGenre: true, clearYear: true),
                      child: const Text('Reset'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.accentCue,
              backgroundColor: AppColors.surface,
              onRefresh: () => _fetchPage(1, forceRefresh: true),
              child: _buildBody(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_isInitialLoading && _items.isEmpty) {
      return ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: 6,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (_, _) => const SkeletonBox(
          height: 122,
          borderRadius: AppRadii.borderMd,
        ),
      );
    }

    if (_initialError != null && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: 360,
            child: AppErrorView(
              title: 'Gagal Memuat Movie',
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
              title: 'Movie Tidak Ditemukan',
              message: 'Coba ubah filter genre atau tahun rilis.',
              icon: Icons.movie_outlined,
            ),
          ),
        ],
      );
    }

    return ListView.separated(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
      itemCount: _items.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        if (index == _items.length) {
          if (_isLoadingMore) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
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
            return Center(
              child: OutlinedButton.icon(
                onPressed: () => _fetchPage(_currentPage + 1),
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Muat Lagi'),
              ),
            );
          }
          if (!_hasNextPage) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Center(
                child: Text(
                  'Semua movie sudah ditampilkan.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            );
          }
          return const SizedBox(height: 16);
        }

        final item = _items[index];
        return _MovieListCard(
          item: item,
          onTap: () => context.push('/anime/${item.animeId}'),
        );
      },
    );
  }
}

class _MovieListCard extends StatelessWidget {
  const _MovieListCard({
    required this.item,
    required this.onTap,
  });

  final SearchAnimeItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final year = item.releaseYear;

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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PosterImage(
                imageUrl: item.poster,
                width: 78,
                height: 112,
                borderRadius: AppRadii.borderSm,
                memCacheWidth: 220,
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
                      style: textTheme.titleSmall?.copyWith(
                        height: 1.3,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (item.score != null && item.score!.isNotEmpty)
                          _InfoChip(
                            icon: Icons.star_rounded,
                            iconColor: const Color(0xFFFFD54F),
                            label: item.score!,
                          ),
                        if (year != null) _InfoChip(label: '$year'),
                        if (item.status != null && item.status!.isNotEmpty)
                          _InfoChip(label: item.status!),
                      ],
                    ),
                    if (item.rilis != null && item.rilis!.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Rilis: ${item.rilis}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelSmall?.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                    if (item.genres.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        item.genres.take(3).map((g) => g.title).join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelSmall?.copyWith(
                          color: AppColors.accentText,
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

class _InfoChip extends StatelessWidget {
  const _InfoChip({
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
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.elevated,
        borderRadius: AppRadii.borderSm,
        border: Border.all(color: AppColors.border, width: 0.75),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12.5, color: iconColor ?? AppColors.textMuted),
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
