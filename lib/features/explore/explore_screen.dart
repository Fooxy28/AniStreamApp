import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/anime_poster_card.dart';
import '../../core/widgets/state_views.dart';
import '../../data/models/anime_models.dart';
import '../../data/providers/app_providers.dart';

/// Explore tab with two sub-tabs:
/// 1. **Musim** (AniList seasonal catalog with season/year/sort filters)
/// 2. **Genre** (Otakudesu genre chips)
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
              Tab(text: 'Musim'),
              Tab(text: 'Genre'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [
            _SeasonExploreTab(),
            _GenreExploreTab(),
          ],
        ),
      ),
    );
  }
}

class _SeasonOption {
  const _SeasonOption(this.value, this.label);

  final String value;
  final String label;
}

const List<_SeasonOption> _kSeasonOptions = <_SeasonOption>[
  _SeasonOption('WINTER', 'Musim Dingin'),
  _SeasonOption('SPRING', 'Musim Semi'),
  _SeasonOption('SUMMER', 'Musim Panas'),
  _SeasonOption('FALL', 'Musim Gugur'),
];

class _SeasonExploreTab extends ConsumerStatefulWidget {
  const _SeasonExploreTab();

  @override
  ConsumerState<_SeasonExploreTab> createState() => _SeasonExploreTabState();
}

class _SeasonExploreTabState extends ConsumerState<_SeasonExploreTab>
    with AutomaticKeepAliveClientMixin {
  final ScrollController _scrollController = ScrollController();

  late String _selectedSeason;
  late int _selectedYear;
  late final List<int> _availableYears;
  String _selectedSort = 'POPULARITY_DESC';

  final List<SeasonAnimeItem> _items = <SeasonAnimeItem>[];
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
    final now = DateTime.now();
    _selectedYear = now.year;
    _selectedSeason = _seasonForMonth(now.month);
    final maxYear = now.year >= 2000 ? now.year : 2026;
    _availableYears = List<int>.generate(
      maxYear - 2000 + 1,
      (index) => maxYear - index,
      growable: false,
    );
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

  String _seasonForMonth(int month) {
    if (month <= 3) return 'WINTER';
    if (month <= 6) return 'SPRING';
    if (month <= 9) return 'SUMMER';
    return 'FALL';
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

  void _applyFilter({String? season, int? year, String? sort}) {
    final nextSeason = season ?? _selectedSeason;
    final nextYear = year ?? _selectedYear;
    final nextSort = sort ?? _selectedSort;
    if (nextSeason == _selectedSeason &&
        nextYear == _selectedYear &&
        nextSort == _selectedSort) {
      return;
    }

    setState(() {
      _selectedSeason = nextSeason;
      _selectedYear = nextYear;
      _selectedSort = nextSort;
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
      final result = await ref.read(seasonRepositoryProvider).getSeasonAnime(
            season: _selectedSeason,
            year: _selectedYear,
            page: page,
            sort: _selectedSort,
            forceRefresh: forceRefresh,
          );
      if (!mounted || token != _requestToken) return;

      setState(() {
        if (isFirstPage) {
          _items
            ..clear()
            ..addAll(result.items);
        } else {
          final existingIds = _items.map((e) => e.id).toSet();
          for (final item in result.items) {
            if (existingIds.add(item.id)) {
              _items.add(item);
            }
          }
        }
        _currentPage = result.currentPage;
        _hasNextPage = result.hasNextPage && result.items.isNotEmpty;
        _isInitialLoading = false;
        _isLoadingMore = false;
        _initialError = null;
        _loadMoreError = null;
      });
    } catch (error) {
      if (!mounted || token != _requestToken) return;
      final message = error is AppApiException
          ? error.userMessage
          : 'Gagal memuat katalog musim. Silakan coba lagi.';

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
        _SeasonFilterBar(
          selectedSeason: _selectedSeason,
          selectedYear: _selectedYear,
          availableYears: _availableYears,
          selectedSort: _selectedSort,
          onSeasonChanged: (season) => _applyFilter(season: season),
          onYearChanged: (year) => _applyFilter(year: year),
          onSortChanged: (sort) => _applyFilter(sort: sort),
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
              title: 'Gagal Memuat Musim',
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
              title: 'Tidak Ada Anime di Musim Ini',
              message: 'Coba pilih kombinasi musim atau tahun lain.',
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
                final score = item.formattedScore;
                final subtitleParts = <String>[
                  if (item.format != null && item.format!.isNotEmpty)
                    item.format!,
                  if (item.episodes != null && item.episodes!.isNotEmpty)
                    '${item.episodes} Ep',
                ];
                return AnimePosterCard(
                  title: item.displayTitle,
                  posterUrl: item.coverImage,
                  topRightBadge: score != null ? '★ $score' : null,
                  subtitle: subtitleParts.join(' • '),
                  onTap: () {
                    final encoded = Uri.encodeQueryComponent(item.romajiTitle);
                    context.push('/search?q=$encoded');
                  },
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
            'Akhir daftar musim ini.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      );
    }

    return const SizedBox(height: 24);
  }
}

class _SeasonFilterBar extends StatelessWidget {
  const _SeasonFilterBar({
    required this.selectedSeason,
    required this.selectedYear,
    required this.availableYears,
    required this.selectedSort,
    required this.onSeasonChanged,
    required this.onYearChanged,
    required this.onSortChanged,
  });

  final String selectedSeason;
  final int selectedYear;
  final List<int> availableYears;
  final String selectedSort;
  final ValueChanged<String> onSeasonChanged;
  final ValueChanged<int> onYearChanged;
  final ValueChanged<String> onSortChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.canvas,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: _kSeasonOptions.map((option) {
                final selected = option.value == selectedSeason;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(option.label),
                    selected: selected,
                    showCheckmark: false,
                    onSelected: (_) => onSeasonChanged(option.value),
                  ),
                );
              }).toList(growable: false),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: AppRadii.borderMd,
                  border: Border.all(color: AppColors.border),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    value: selectedYear,
                    dropdownColor: AppColors.elevated,
                    icon: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: AppColors.textMuted,
                    ),
                    style: Theme.of(context).textTheme.labelMedium,
                    items: availableYears
                        .map(
                          (year) => DropdownMenuItem<int>(
                            value: year,
                            child: Text('$year'),
                          ),
                        )
                        .toList(growable: false),
                    onChanged: (value) {
                      if (value != null) onYearChanged(value);
                    },
                  ),
                ),
              ),
              const Spacer(),
              ChoiceChip(
                label: const Text('Populer'),
                selected: selectedSort == 'POPULARITY_DESC',
                showCheckmark: false,
                onSelected: (_) => onSortChanged('POPULARITY_DESC'),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('Skor'),
                selected: selectedSort == 'SCORE_DESC',
                showCheckmark: false,
                onSelected: (_) => onSortChanged('SCORE_DESC'),
              ),
            ],
          ),
        ],
      ),
    );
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
    if (!forceRefresh && _genres.isEmpty) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final result = await ref
          .read(animeRepositoryProvider)
          .getGenres(forceRefresh: forceRefresh);
      if (!mounted) return;
      setState(() {
        _genres = result;
        _isLoading = false;
        _errorMessage = null;
      });
    } catch (error) {
      if (!mounted) return;
      final message = error is AppApiException
          ? error.userMessage
          : 'Gagal memuat daftar genre. Silakan coba lagi.';
      if (_genres.isNotEmpty) {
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

  @override
  Widget build(BuildContext context) {
    super.build(context);

    return RefreshIndicator(
      color: AppColors.accentCue,
      backgroundColor: AppColors.surface,
      onRefresh: () => _loadGenres(forceRefresh: true),
      child: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_isLoading && _genres.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: List<Widget>.generate(
              18,
              (index) => SkeletonBox(
                width: 78 + (index % 4) * 18,
                height: 38,
                borderRadius: AppRadii.borderMd,
              ),
            ),
          ),
        ],
      );
    }

    if (_errorMessage != null && _genres.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: 360,
            child: AppErrorView(
              title: 'Gagal Memuat Genre',
              message: _errorMessage!,
              onRetry: () => _loadGenres(forceRefresh: true),
            ),
          ),
        ],
      );
    }

    if (_genres.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const [
          SizedBox(
            height: 360,
            child: AppEmptyView(
              title: 'Genre Tidak Tersedia',
              message: 'Tarik ke bawah untuk mencoba memuat ulang.',
              icon: Icons.category_outlined,
            ),
          ),
        ],
      );
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        Text(
          'Pilih genre untuk menelusuri koleksi anime',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: _genres.map((genre) {
            return Material(
              color: AppColors.surface,
              shape: const RoundedRectangleBorder(
                borderRadius: AppRadii.borderMd,
                side: BorderSide(color: AppColors.border),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () {
                  final encodedTitle = Uri.encodeQueryComponent(genre.title);
                  context.push('/genre/${genre.genreId}?title=$encodedTitle');
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: AppColors.accentCue,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        genre.title,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                              fontSize: 13,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(growable: false),
        ),
      ],
    );
  }
}
