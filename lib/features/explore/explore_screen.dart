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

const List<({String value, String label})> _kSortOptions =
    <({String value, String label})>[
  (value: 'latest_episode', label: 'Episode Terbaru'),
  (value: 'popular', label: 'Paling Populer'),
  (value: 'rating', label: 'Rating Tertinggi'),
  (value: 'az', label: 'Judul A–Z'),
  (value: 'za', label: 'Judul Z–A'),
  (value: 'newest', label: 'Baru Rilis'),
];

const List<String> _kFormats = <String>['TV', 'Movie', 'Special', 'OVA', 'ONA'];
const List<String> _kStatuses = <String>['Ongoing', 'Completed'];
const List<String> _kSeasons = <String>['Winter', 'Spring', 'Summer', 'Fall'];

class _ExploreFilters {
  const _ExploreFilters({
    this.genres = const <String>[],
    this.status,
    this.format,
    this.contentType,
    this.year,
    this.season,
    this.sort = 'latest_episode',
  });

  final List<String> genres;
  final String? status;
  final String? format;
  final String? contentType; // 'anime' | 'donghua' | null
  final int? year;
  final String? season;
  final String sort;

  int get activeFilterCount =>
      genres.length +
      (status != null ? 1 : 0) +
      (format != null ? 1 : 0) +
      (contentType != null ? 1 : 0) +
      (year != null ? 1 : 0) +
      (season != null ? 1 : 0);

  _ExploreFilters copyWith({
    List<String>? genres,
    String? status,
    bool clearStatus = false,
    String? format,
    bool clearFormat = false,
    String? contentType,
    bool clearContentType = false,
    int? year,
    bool clearYear = false,
    String? season,
    bool clearSeason = false,
    String? sort,
  }) {
    return _ExploreFilters(
      genres: genres ?? this.genres,
      status: clearStatus ? null : (status ?? this.status),
      format: clearFormat ? null : (format ?? this.format),
      contentType: clearContentType ? null : (contentType ?? this.contentType),
      year: clearYear ? null : (year ?? this.year),
      season: clearSeason ? null : (season ?? this.season),
      sort: sort ?? this.sort,
    );
  }
}

/// Full-catalog Jelajah Anime screen with multi-genre, year, season, status,
/// format, type (Anime/Donghua), and sort filters (separated from Genres page).
class ExploreScreen extends ConsumerStatefulWidget {
  const ExploreScreen({super.key});

  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> {
  final ScrollController _scrollController = ScrollController();

  _ExploreFilters _filters = const _ExploreFilters();
  List<GenreItem> _allGenres = const <GenreItem>[];
  final List<SearchAnimeItem> _items = <SearchAnimeItem>[];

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
      setState(() => _allGenres = genres);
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

  void _applyFilters(_ExploreFilters next) {
    setState(() {
      _filters = next;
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
      final existingIds = isFirst
          ? <String>{}
          : _items.map((e) => e.animeId).toSet();
      var lastPage = page;
      var hasMore = true;

      // Scan up to 3 pages when strict client-side filters are active.
      final strictFilter = _filters.genres.length > 1 ||
          _filters.year != null ||
          _filters.season != null ||
          (_filters.contentType == 'anime');
      final maxScans = strictFilter ? 3 : 1;

      for (var i = 0; i < maxScans; i++) {
        final result = await repo.browseAnime(
          genres: _filters.genres,
          status: _filters.status,
          format: _filters.format,
          contentType: _filters.contentType,
          year: _filters.year,
          season: _filters.season,
          sort: _filters.sort,
          page: page + i,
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
        if (!hasMore || collected.length >= 9) break;
      }

      setState(() {
        if (isFirst) {
          _items
            ..clear()
            ..addAll(collected);
        } else {
          _items.addAll(collected);
        }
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
          : 'Gagal memuat daftar anime.';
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

  void _openFilterSheet() {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (sheetCtx) {
        return _FilterBottomSheet(
          initial: _filters,
          genres: _allGenres,
          onApply: (next) {
            Navigator.pop(sheetCtx);
            _applyFilters(next);
          },
        );
      },
    );
  }

  String get _sortLabel => _kSortOptions
      .firstWhere(
        (e) => e.value == _filters.sort,
        orElse: () => _kSortOptions.first,
      )
      .label;

  int _columnsForWidth(double width) {
    if (width >= 720) return 5;
    if (width >= 540) return 4;
    if (width >= 340) return 3;
    return 2;
  }

  @override
  Widget build(BuildContext context) {
    final filterCount = _filters.activeFilterCount;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Jelajah'),
        actions: [
          IconButton(
            tooltip: 'Semua Genre',
            onPressed: () => context.push('/genres'),
            icon: const Icon(Icons.category_outlined),
          ),
          IconButton(
            tooltip: 'Cari anime',
            onPressed: () => context.push('/search'),
            icon: const Icon(Icons.search_rounded),
          ),
          const SizedBox(width: 4),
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
                  FilterChip(
                    avatar: const Icon(
                      Icons.tune_rounded,
                      size: 16,
                      color: AppColors.onAccent,
                    ),
                    label: Text(
                      filterCount > 0 ? 'Filter ($filterCount)' : 'Filter',
                    ),
                    selected: filterCount > 0,
                    showCheckmark: false,
                    onSelected: (_) => _openFilterSheet(),
                  ),
                  const SizedBox(width: 8),
                  ActionChip(
                    avatar: const Icon(
                      Icons.sort_rounded,
                      size: 16,
                      color: AppColors.accentText,
                    ),
                    label: Text(_sortLabel),
                    onPressed: _openFilterSheet,
                  ),
                  if (_filters.contentType != null) ...[
                    const SizedBox(width: 8),
                    InputChip(
                      label: Text(
                        _filters.contentType == 'donghua' ? 'Donghua' : 'Anime',
                      ),
                      onDeleted: () => _applyFilters(
                        _filters.copyWith(clearContentType: true),
                      ),
                    ),
                  ],
                  if (_filters.format != null) ...[
                    const SizedBox(width: 8),
                    InputChip(
                      label: Text(_filters.format!),
                      onDeleted: () =>
                          _applyFilters(_filters.copyWith(clearFormat: true)),
                    ),
                  ],
                  if (_filters.status != null) ...[
                    const SizedBox(width: 8),
                    InputChip(
                      label: Text(_filters.status!),
                      onDeleted: () =>
                          _applyFilters(_filters.copyWith(clearStatus: true)),
                    ),
                  ],
                  if (_filters.season != null) ...[
                    const SizedBox(width: 8),
                    InputChip(
                      label: Text(_filters.season!),
                      onDeleted: () =>
                          _applyFilters(_filters.copyWith(clearSeason: true)),
                    ),
                  ],
                  if (_filters.year != null) ...[
                    const SizedBox(width: 8),
                    InputChip(
                      label: Text(
                        _filters.year == -1 ? '< 2000' : '${_filters.year}',
                      ),
                      onDeleted: () =>
                          _applyFilters(_filters.copyWith(clearYear: true)),
                    ),
                  ],
                  for (final genre in _filters.genres) ...[
                    const SizedBox(width: 8),
                    InputChip(
                      label: Text(genre),
                      onDeleted: () {
                        final nextGenres =
                            List<String>.from(_filters.genres)..remove(genre);
                        _applyFilters(_filters.copyWith(genres: nextGenres));
                      },
                    ),
                  ],
                  if (filterCount > 0) ...[
                    const SizedBox(width: 6),
                    TextButton(
                      onPressed: () =>
                          _applyFilters(_ExploreFilters(sort: _filters.sort)),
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
              child: _buildGrid(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGrid(BuildContext context) {
    if (_isInitialLoading && _items.isEmpty) {
      return const PosterGridSkeleton(itemCount: 12);
    }

    if (_initialError != null && _items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: 360,
            child: AppErrorView(
              title: 'Gagal Memuat Jelajah',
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
            height: 360,
            child: AppEmptyView(
              title: 'Tidak Ada Anime yang Cocok',
              message: 'Coba kurangi filter yang dipilih atau reset filter.',
              icon: Icons.filter_list_off_rounded,
              action: OutlinedButton(
                onPressed: () => _applyFilters(const _ExploreFilters()),
                child: const Text('Reset Filter'),
              ),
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
                  topLeftBadge: (item.status != null && item.status!.isNotEmpty)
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
              childAspectRatio: 0.46,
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
        child: Center(
          child: OutlinedButton.icon(
            onPressed: () => _fetchPage(_currentPage + 1),
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('Muat Halaman Berikutnya'),
          ),
        ),
      );
    }
    if (!_hasNextPage) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        child: Center(
          child: Text(
            'Akhir daftar jelajah.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      );
    }
    return const SizedBox(height: 24);
  }
}

class _FilterBottomSheet extends StatefulWidget {
  const _FilterBottomSheet({
    required this.initial,
    required this.genres,
    required this.onApply,
  });

  final _ExploreFilters initial;
  final List<GenreItem> genres;
  final ValueChanged<_ExploreFilters> onApply;

  @override
  State<_FilterBottomSheet> createState() => _FilterBottomSheetState();
}

class _FilterBottomSheetState extends State<_FilterBottomSheet> {
  late _ExploreFilters _draft = widget.initial;

  @override
  Widget build(BuildContext context) {
    final currentYear = DateTime.now().year;
    final years = <int>[for (var y = currentYear; y >= 2000; y--) y, -1];
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.86,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  const Icon(Icons.tune_rounded, color: AppColors.accentText),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('Filter & Urutan', style: textTheme.titleMedium),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() => _draft = const _ExploreFilters());
                    },
                    child: const Text('Reset'),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Urutan', style: textTheme.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _kSortOptions.map((opt) {
                        return ChoiceChip(
                          label: Text(opt.label),
                          selected: _draft.sort == opt.value,
                          showCheckmark: false,
                          onSelected: (_) =>
                              setState(() => _draft = _draft.copyWith(sort: opt.value)),
                        );
                      }).toList(growable: false),
                    ),
                    const SizedBox(height: 16),
                    Text('Tipe Konten', style: textTheme.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Semua'),
                          selected: _draft.contentType == null,
                          showCheckmark: false,
                          onSelected: (_) => setState(
                            () => _draft = _draft.copyWith(clearContentType: true),
                          ),
                        ),
                        ChoiceChip(
                          label: const Text('Anime'),
                          selected: _draft.contentType == 'anime',
                          showCheckmark: false,
                          onSelected: (_) => setState(
                            () => _draft = _draft.copyWith(contentType: 'anime'),
                          ),
                        ),
                        ChoiceChip(
                          label: const Text('Donghua'),
                          selected: _draft.contentType == 'donghua',
                          showCheckmark: false,
                          onSelected: (_) => setState(
                            () => _draft = _draft.copyWith(contentType: 'donghua'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text('Format', style: textTheme.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Semua'),
                          selected: _draft.format == null,
                          showCheckmark: false,
                          onSelected: (_) => setState(
                            () => _draft = _draft.copyWith(clearFormat: true),
                          ),
                        ),
                        ..._kFormats.map((fmt) {
                          return ChoiceChip(
                            label: Text(fmt == 'TV' ? 'Series/TV' : fmt),
                            selected: _draft.format == fmt,
                            showCheckmark: false,
                            onSelected: (_) => setState(
                              () => _draft = _draft.copyWith(format: fmt),
                            ),
                          );
                        }),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text('Status', style: textTheme.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Semua'),
                          selected: _draft.status == null,
                          showCheckmark: false,
                          onSelected: (_) => setState(
                            () => _draft = _draft.copyWith(clearStatus: true),
                          ),
                        ),
                        ..._kStatuses.map((st) {
                          return ChoiceChip(
                            label: Text(st),
                            selected: _draft.status == st,
                            showCheckmark: false,
                            onSelected: (_) => setState(
                              () => _draft = _draft.copyWith(status: st),
                            ),
                          );
                        }),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text('Musim Rilis', style: textTheme.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Semua'),
                          selected: _draft.season == null,
                          showCheckmark: false,
                          onSelected: (_) => setState(
                            () => _draft = _draft.copyWith(clearSeason: true),
                          ),
                        ),
                        ..._kSeasons.map((s) {
                          return ChoiceChip(
                            label: Text(s),
                            selected: _draft.season == s,
                            showCheckmark: false,
                            onSelected: (_) => setState(
                              () => _draft = _draft.copyWith(season: s),
                            ),
                          );
                        }),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text('Tahun Rilis', style: textTheme.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Semua'),
                          selected: _draft.year == null,
                          showCheckmark: false,
                          onSelected: (_) => setState(
                            () => _draft = _draft.copyWith(clearYear: true),
                          ),
                        ),
                        ...years.map((y) {
                          return ChoiceChip(
                            label: Text(y == -1 ? '< 2000' : '$y'),
                            selected: _draft.year == y,
                            showCheckmark: false,
                            onSelected: (_) => setState(
                              () => _draft = _draft.copyWith(year: y),
                            ),
                          );
                        }),
                      ],
                    ),
                    if (widget.genres.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Text('Genre (bisa pilih lebih dari 1)', style: textTheme.labelLarge),
                          if (_draft.genres.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1,
                              ),
                              decoration: const BoxDecoration(
                                color: AppColors.accent,
                                borderRadius: AppRadii.borderSm,
                              ),
                              child: Text(
                                '${_draft.genres.length}',
                                style: textTheme.labelSmall?.copyWith(
                                  color: AppColors.onAccent,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: widget.genres.map((g) {
                          final selected = _draft.genres.contains(g.title);
                          return FilterChip(
                            label: Text(g.title),
                            selected: selected,
                            onSelected: (value) {
                              final next = List<String>.from(_draft.genres);
                              if (value) {
                                if (!next.contains(g.title)) next.add(g.title);
                              } else {
                                next.remove(g.title);
                              }
                              setState(() => _draft = _draft.copyWith(genres: next));
                            },
                          );
                        }).toList(growable: false),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => widget.onApply(_draft),
                  child: const Text('Terapkan Filter'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
