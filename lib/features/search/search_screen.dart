import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/anime_poster_card.dart';
import '../../core/widgets/state_views.dart';
import '../../data/models/anime_models.dart';
import '../../data/providers/app_providers.dart';

/// Global anime search screen with 400ms debounced input and `[batch]`-filtered
/// results from Otakudesu.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({
    super.key,
    this.initialQuery,
  });

  final String? initialQuery;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  Timer? _debounce;

  List<SearchAnimeItem> _results = const <SearchAnimeItem>[];
  String _activeQuery = '';
  bool _isLoading = false;
  bool _hasSearched = false;
  String? _errorMessage;
  int _requestToken = 0;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialQuery?.trim() ?? '';
    _controller = TextEditingController(text: initial);
    _focusNode = FocusNode();

    if (initial.isNotEmpty) {
      _activeQuery = initial;
      _performSearch(initial);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    setState(() {});
    _debounce?.cancel();
    final trimmed = value.trim();

    if (trimmed.isEmpty) {
      _requestToken++;
      setState(() {
        _activeQuery = '';
        _results = const <SearchAnimeItem>[];
        _isLoading = false;
        _hasSearched = false;
        _errorMessage = null;
      });
      return;
    }

    _debounce = Timer(const Duration(milliseconds: 400), () {
      _performSearch(trimmed);
    });
  }

  void _submitImmediately(String value) {
    _debounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) return;
    _performSearch(trimmed);
  }

  void _clearQuery() {
    _debounce?.cancel();
    _requestToken++;
    _controller.clear();
    setState(() {
      _activeQuery = '';
      _results = const <SearchAnimeItem>[];
      _isLoading = false;
      _hasSearched = false;
      _errorMessage = null;
    });
    _focusNode.requestFocus();
  }

  Future<void> _performSearch(
    String query, {
    bool forceRefresh = false,
  }) async {
    final token = ++_requestToken;
    setState(() {
      _activeQuery = query;
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final items = await ref
          .read(animeRepositoryProvider)
          .searchAnime(query, forceRefresh: forceRefresh);
      if (!mounted || token != _requestToken) return;
      setState(() {
        _results = items;
        _isLoading = false;
        _hasSearched = true;
        _errorMessage = null;
      });
    } catch (error) {
      if (!mounted || token != _requestToken) return;
      final message = error is AppApiException
          ? error.userMessage
          : 'Gagal mencari anime. Silakan coba lagi.';
      setState(() {
        _isLoading = false;
        _hasSearched = true;
        _errorMessage = message;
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
    final shouldAutofocus =
        widget.initialQuery == null || widget.initialQuery!.trim().isEmpty;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(right: 12),
          child: TextField(
            controller: _controller,
            focusNode: _focusNode,
            autofocus: shouldAutofocus,
            textInputAction: TextInputAction.search,
            onChanged: _onQueryChanged,
            onSubmitted: _submitImmediately,
            style: Theme.of(context).textTheme.bodyMedium,
            decoration: InputDecoration(
              hintText: 'Cari judul anime...',
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: _controller.text.isNotEmpty
                  ? IconButton(
                      tooltip: 'Hapus pencarian',
                      onPressed: _clearQuery,
                      icon: const Icon(Icons.close_rounded, size: 18),
                    )
                  : null,
            ),
          ),
        ),
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_isLoading) {
      return const PosterGridSkeleton(itemCount: 9);
    }

    if (_errorMessage != null) {
      return AppErrorView(
        title: 'Pencarian Gagal',
        message: _errorMessage!,
        onRetry: _activeQuery.isNotEmpty
            ? () => _performSearch(_activeQuery, forceRefresh: true)
            : null,
      );
    }

    if (!_hasSearched || _activeQuery.isEmpty) {
      return const AppEmptyView(
        title: 'Cari Anime Favoritmu',
        message:
            'Ketik judul anime pada kolom pencarian di atas untuk mulai mencari.',
        icon: Icons.search_rounded,
      );
    }

    if (_results.isEmpty) {
      return AppEmptyView(
        title: 'Anime Tidak Ditemukan',
        message:
            'Tidak ada hasil untuk "$_activeQuery".\nCoba persingkat kata kunci pencarian jika anime belum ditemukan.',
        icon: Icons.search_off_rounded,
      );
    }

    final columns = _columnsForWidth(MediaQuery.sizeOf(context).width);

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: Text(
              'Ditemukan ${_results.length} anime untuk "$_activeQuery"',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textMuted,
                  ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
          sliver: SliverGrid(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final item = _results[index];
                final statusBadge =
                    (item.status != null && item.status!.isNotEmpty)
                        ? item.status
                        : null;
                final isOngoing =
                    statusBadge?.toLowerCase().contains('ongoing') ?? false;
                final scoreBadge =
                    (item.score != null && item.score!.isNotEmpty)
                        ? '★ ${item.score}'
                        : null;
                final firstGenre =
                    item.genres.isNotEmpty ? item.genres.first.title : null;

                return AnimePosterCard(
                  title: item.title,
                  posterUrl: item.poster,
                  topLeftBadge: statusBadge,
                  topLeftBadgeAccent: isOngoing,
                  topRightBadge: scoreBadge,
                  subtitle: firstGenre,
                  onTap: () => context.push('/anime/${item.animeId}'),
                );
              },
              childCount: _results.length,
            ),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: 12,
              mainAxisSpacing: 16,
              childAspectRatio: 0.50,
            ),
          ),
        ),
      ],
    );
  }
}
