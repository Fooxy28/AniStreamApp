import 'dart:async';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/api_exception.dart';
import '../../core/storage/local_library_store.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/anime_text_utils.dart';
import '../../core/widgets/anime_poster_card.dart';
import '../../core/widgets/episode_list_tile.dart';
import '../../core/widgets/poster_image.dart';
import '../../core/widgets/state_views.dart';
import '../../data/models/anime_models.dart';
import '../../data/providers/app_providers.dart';
import '../../data/providers/download_provider.dart';

/// Fetches anime detail metadata, synopsis, episodes, and recommendations.
final animeDetailProvider =
    FutureProvider.autoDispose.family<AnimeDetail, String>((ref, animeId) {
  return ref.watch(animeRepositoryProvider).getAnimeDetail(animeId);
});

const List<String> _kDownloadResolutions = <String>[
  '360p',
  '480p',
  '720p',
  '1080p',
];

/// Dark cinema detail screen for an anime (`/anime/:animeId`).
class AnimeDetailScreen extends ConsumerStatefulWidget {
  const AnimeDetailScreen({
    super.key,
    required this.animeId,
  });

  final String animeId;

  @override
  ConsumerState<AnimeDetailScreen> createState() => _AnimeDetailScreenState();
}

class _AnimeDetailScreenState extends ConsumerState<AnimeDetailScreen> {
  final TextEditingController _episodeSearchController =
      TextEditingController();

  String _episodeQuery = '';
  bool _sortNewestFirst = true;
  bool _synopsisExpanded = false;

  // Multi-select episode download state.
  bool _selectionMode = false;
  final Set<String> _selectedEpisodeIds = <String>{};

  @override
  void dispose() {
    _episodeSearchController.dispose();
    super.dispose();
  }

  Future<void> _onRefresh() async {
    try {
      await ref
          .read(animeRepositoryProvider)
          .getAnimeDetail(widget.animeId, forceRefresh: true);
    } catch (_) {}
    ref.invalidate(animeDetailProvider(widget.animeId));
    try {
      await ref.read(animeDetailProvider(widget.animeId).future);
    } catch (_) {}
  }

  void _openEpisode(AnimeDetail detail, String episodeId) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    context.push(
      '/watch/$episodeId',
      extra: <String, String?>{
        'animeId': detail.animeId,
        'animeTitle': detail.title,
        'poster': detail.poster,
      },
    );
  }

  Future<void> _toggleBookmark(AnimeDetail detail) async {
    final added = await ref.read(bookmarksProvider.notifier).toggle(
          SavedBookmark(
            animeId: detail.animeId,
            title: detail.title,
            poster: detail.poster,
            status: detail.status,
            contentType: detail.contentType.key,
            savedAt: DateTime.now(),
          ),
        );
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          added
              ? 'Ditambahkan ke Daftar Tonton'
              : 'Dihapus dari Daftar Tonton',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _openCoverZoom(BuildContext context, AnimeDetail detail) {
    if (detail.poster.trim().isEmpty) return;
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.92),
      builder: (dialogCtx) {
        return Stack(
          children: [
            Center(
              child: InteractiveViewer(
                minScale: 1.0,
                maxScale: 4.0,
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: PosterImage(
                    imageUrl: detail.poster,
                    fit: BoxFit.contain,
                    borderRadius: AppRadii.borderMd,
                    memCacheWidth: 960,
                  ),
                ),
              ),
            ),
            Positioned(
              top: 12,
              right: 12,
              child: SafeArea(
                child: IconButton.filled(
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.black54,
                    foregroundColor: Colors.white,
                  ),
                  tooltip: 'Tutup',
                  onPressed: () => Navigator.pop(dialogCtx),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  void _enterSelectionWith(String episodeId) {
    setState(() {
      _selectionMode = true;
      _selectedEpisodeIds.add(episodeId);
    });
  }

  void _toggleSelected(String episodeId) {
    setState(() {
      if (_selectedEpisodeIds.contains(episodeId)) {
        _selectedEpisodeIds.remove(episodeId);
        if (_selectedEpisodeIds.isEmpty) _selectionMode = false;
      } else {
        _selectedEpisodeIds.add(episodeId);
      }
    });
  }

  void _exitSelection() {
    setState(() {
      _selectionMode = false;
      _selectedEpisodeIds.clear();
    });
  }

  void _toggleSelectAll(List<EpisodeItem> episodes) {
    final allIds = episodes.map((e) => e.episodeId).toSet();
    setState(() {
      if (_selectedEpisodeIds.length == allIds.length) {
        _selectedEpisodeIds.clear();
      } else {
        _selectedEpisodeIds
          ..clear()
          ..addAll(allIds);
      }
    });
  }

  Future<void> _promptDownloadResolution({
    required AnimeDetail detail,
    required List<EpisodeItem> episodes,
  }) async {
    if (episodes.isEmpty) return;
    final defaultReso = ref.read(appSettingsProvider).defaultDownloadResolution;

    final chosenReso = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      backgroundColor: AppColors.surface,
      builder: (sheetCtx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: const BoxDecoration(
                      color: AppColors.borderStrong,
                      borderRadius: AppRadii.borderSm,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Icon(
                      Icons.download_rounded,
                      color: AppColors.accentText,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        episodes.length == 1
                            ? 'Download ${episodes.first.normalizedLabel}'
                            : 'Download ${episodes.length} Episode',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Server tercepat dipilih otomatis. File disimpan di dalam aplikasi.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: _kDownloadResolutions.map((reso) {
                    final isDefault = reso == defaultReso;
                    return FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        backgroundColor:
                            isDefault ? AppColors.accent : AppColors.elevated,
                        foregroundColor: isDefault
                            ? AppColors.onAccent
                            : AppColors.textPrimary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                      ),
                      onPressed: () => Navigator.pop(sheetCtx, reso),
                      child: Text(reso),
                    );
                  }).toList(growable: false),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (chosenReso == null || !mounted) return;

    final requests = episodes
        .map(
          (ep) => DownloadRequest(
            episodeId: ep.episodeId,
            animeId: detail.animeId,
            animeTitle: detail.title,
            animePoster: detail.poster,
            contentType: detail.contentType.key,
            episodeLabel: ep.normalizedLabel,
            episodeNumber: extractEpisodeNumber(ep.title, ep.episodeId),
            resolution: chosenReso,
          ),
        )
        .toList(growable: false);

    final errorMsg =
        await ref.read(downloadsProvider.notifier).enqueueBatch(requests);
    if (!mounted) return;

    if (errorMsg != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(errorMsg)),
      );
      return;
    }

    if (_selectionMode) {
      _exitSelection();
    }

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 3),
          content: Text(
            requests.length == 1
                ? 'Mengunduh ${requests.first.episodeLabel} ($chosenReso)'
                : 'Menambahkan ${requests.length} episode ke antrean ($chosenReso)',
          ),
          action: SnackBarAction(
            label: 'Antrean',
            onPressed: () => context.push('/downloads/queue'),
          ),
        ),
      );
  }

  List<EpisodeItem> _sortedEpisodes(List<EpisodeItem> episodes) {
    if (episodes.isEmpty) return const <EpisodeItem>[];

    final indexed = episodes.asMap().entries.toList();
    final hasNumbers = indexed.any(
      (entry) =>
          extractEpisodeNumber(entry.value.title, entry.value.episodeId) != null,
    );

    if (hasNumbers) {
      indexed.sort((a, b) {
        final numA = extractEpisodeNumber(a.value.title, a.value.episodeId);
        final numB = extractEpisodeNumber(b.value.title, b.value.episodeId);
        if (numA != null && numB != null && numA != numB) {
          return _sortNewestFirst ? numB.compareTo(numA) : numA.compareTo(numB);
        }
        return _sortNewestFirst
            ? a.key.compareTo(b.key)
            : b.key.compareTo(a.key);
      });
      return indexed.map((entry) => entry.value).toList(growable: false);
    }

    return _sortNewestFirst
        ? List<EpisodeItem>.of(episodes)
        : episodes.reversed.toList(growable: false);
  }

  EpisodeItem? _findOldestEpisode(List<EpisodeItem> episodes) {
    if (episodes.isEmpty) return null;
    final firstNum =
        extractEpisodeNumber(episodes.first.title, episodes.first.episodeId);
    final lastNum =
        extractEpisodeNumber(episodes.last.title, episodes.last.episodeId);
    if (firstNum != null && lastNum != null) {
      return firstNum <= lastNum ? episodes.first : episodes.last;
    }
    return episodes.last;
  }

  EpisodeItem? _findNewestEpisode(List<EpisodeItem> episodes) {
    if (episodes.isEmpty) return null;
    final firstNum =
        extractEpisodeNumber(episodes.first.title, episodes.first.episodeId);
    final lastNum =
        extractEpisodeNumber(episodes.last.title, episodes.last.episodeId);
    if (firstNum != null && lastNum != null) {
      return firstNum >= lastNum ? episodes.first : episodes.last;
    }
    return episodes.first;
  }

  String _formatContinueLabel(WatchHistoryItem historyItem) {
    final epNum = extractEpisodeNumber(
      historyItem.episodeTitle,
      historyItem.episodeId,
    );
    if (epNum != null) {
      final numText =
          epNum == epNum.truncateToDouble() ? epNum.toInt().toString() : '$epNum';
      return 'Lanjut Ep. $numText';
    }
    final trimmed = historyItem.episodeTitle.trim();
    if (trimmed.isNotEmpty) {
      return 'Lanjut $trimmed';
    }
    return 'Lanjut Nonton';
  }

  String _friendlyErrorMessage(Object error) {
    if (error is AppApiException) {
      return error.userMessage;
    }
    return 'Gagal memuat detail anime. Silakan coba lagi.';
  }

  @override
  Widget build(BuildContext context) {
    final detailAsync = ref.watch(animeDetailProvider(widget.animeId));
    final bookmarks = ref.watch(bookmarksProvider);
    final history = ref.watch(watchHistoryProvider);

    return PopScope(
      canPop: !_selectionMode,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selectionMode) {
          _exitSelection();
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.canvas,
        body: detailAsync.when(
          loading: () => const _AnimeDetailSkeleton(),
          error: (error, _) => Scaffold(
            backgroundColor: AppColors.canvas,
            appBar: AppBar(title: const Text('Detail Anime')),
            body: AppErrorView(
              title: 'Gagal Memuat Detail',
              message: _friendlyErrorMessage(error),
              onRetry: () => ref.invalidate(animeDetailProvider(widget.animeId)),
            ),
          ),
          data: (detail) {
            final isBookmarked =
                bookmarks.any((item) => item.animeId == detail.animeId);
            WatchHistoryItem? lastWatched;
            for (final item in history) {
              if (item.animeId == detail.animeId) {
                lastWatched = item;
                break;
              }
            }

            return _buildDetailContent(
              context: context,
              detail: detail,
              isBookmarked: isBookmarked,
              lastWatched: lastWatched,
            );
          },
        ),
      ),
    );
  }

  Widget _buildDetailContent({
    required BuildContext context,
    required AnimeDetail detail,
    required bool isBookmarked,
    required WatchHistoryItem? lastWatched,
  }) {
    final oldestEpisode = _findOldestEpisode(detail.episodeList);
    final newestEpisode = _findNewestEpisode(detail.episodeList);

    final sortedEpisodes = _sortedEpisodes(detail.episodeList);
    final query = _episodeQuery.trim().toLowerCase();
    final filteredEpisodes = query.isEmpty
        ? sortedEpisodes
        : sortedEpisodes.where((ep) {
            return ep.normalizedLabel.toLowerCase().contains(query) ||
                ep.title.toLowerCase().contains(query) ||
                ep.episodeId.toLowerCase().contains(query);
          }).toList(growable: false);

    final selectedEpisodes = detail.episodeList
        .where((e) => _selectedEpisodeIds.contains(e.episodeId))
        .toList(growable: false);

    return RefreshIndicator(
      color: AppColors.accentCue,
      backgroundColor: AppColors.surface,
      onRefresh: _onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: AppColors.canvas,
            surfaceTintColor: Colors.transparent,
            leading: _selectionMode
                ? IconButton(
                    tooltip: 'Batal pilih',
                    onPressed: _exitSelection,
                    icon: const Icon(Icons.close_rounded),
                  )
                : null,
            title: Text(
              _selectionMode
                  ? '${_selectedEpisodeIds.length} dipilih'
                  : detail.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: _selectionMode
                ? [
                    IconButton(
                      tooltip: 'Pilih semua',
                      onPressed: () => _toggleSelectAll(filteredEpisodes),
                      icon: Icon(
                        _selectedEpisodeIds.length == filteredEpisodes.length &&
                                filteredEpisodes.isNotEmpty
                            ? Icons.deselect_rounded
                            : Icons.select_all_rounded,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Download episode terpilih',
                      onPressed: selectedEpisodes.isEmpty
                          ? null
                          : () => _promptDownloadResolution(
                                detail: detail,
                                episodes: selectedEpisodes,
                              ),
                      icon: const Icon(
                        Icons.download_rounded,
                        color: AppColors.accentText,
                      ),
                    ),
                    const SizedBox(width: 4),
                  ]
                : [
                    // Single bookmark button in top-right AppBar corner.
                    IconButton(
                      tooltip: isBookmarked
                          ? 'Hapus dari Daftar Tonton'
                          : 'Simpan ke Daftar Tonton',
                      onPressed: () => _toggleBookmark(detail),
                      icon: Icon(
                        isBookmarked
                            ? Icons.bookmark_rounded
                            : Icons.bookmark_border_rounded,
                        color: isBookmarked
                            ? AppColors.accentText
                            : AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
          ),
          SliverToBoxAdapter(
            child: _CinemaHeader(
              detail: detail,
              lastWatched: lastWatched,
              oldestEpisode: oldestEpisode,
              newestEpisode: newestEpisode,
              continueLabel: lastWatched != null
                  ? _formatContinueLabel(lastWatched)
                  : 'Mulai Nonton',
              onCoverTap: () => _openCoverZoom(context, detail),
              onPrimaryTap: () {
                if (lastWatched != null) {
                  _openEpisode(detail, lastWatched.episodeId);
                } else if (oldestEpisode != null) {
                  _openEpisode(detail, oldestEpisode.episodeId);
                }
              },
              onLatestTap: newestEpisode == null
                  ? null
                  : () => _openEpisode(detail, newestEpisode.episodeId),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
              child: _SpecsAndGenresSection(
                detail: detail,
                onGenreTap: (genre) {
                  final id = Uri.encodeComponent(genre.genreId);
                  final title = Uri.encodeComponent(genre.title);
                  context.push('/genre/$id?title=$title');
                },
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
              child: _SynopsisSection(
                synopsisText: detail.synopsisText,
                expanded: _synopsisExpanded,
                onToggle: () {
                  setState(() {
                    _synopsisExpanded = !_synopsisExpanded;
                  });
                },
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 12),
              child: _EpisodeListHeader(
                totalCount: detail.episodeList.length,
                searchController: _episodeSearchController,
                query: _episodeQuery,
                sortNewestFirst: _sortNewestFirst,
                selectionMode: _selectionMode,
                onToggleSelectionMode: () {
                  if (_selectionMode) {
                    _exitSelection();
                  } else {
                    setState(() => _selectionMode = true);
                  }
                },
                onQueryChanged: (value) {
                  setState(() {
                    _episodeQuery = value;
                  });
                },
                onClearQuery: () {
                  _episodeSearchController.clear();
                  setState(() {
                    _episodeQuery = '';
                  });
                },
                onToggleSort: () {
                  setState(() {
                    _sortNewestFirst = !_sortNewestFirst;
                  });
                },
              ),
            ),
          ),
          if (detail.episodeList.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: AppEmptyView(
                  icon: Icons.video_library_outlined,
                  title: 'Belum Ada Episode',
                  message: 'Daftar episode untuk anime ini belum tersedia.',
                ),
              ),
            )
          else if (filteredEpisodes.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: AppEmptyView(
                  icon: Icons.search_off_rounded,
                  title: 'Episode Tidak Ditemukan',
                  message: 'Coba kata kunci atau nomor episode lain.',
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.separated(
                itemCount: filteredEpisodes.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final episode = filteredEpisodes[index];
                  final isLastWatched =
                      lastWatched?.episodeId == episode.episodeId;
                  return EpisodeListTile(
                    episode: episode,
                    isHighlighted: isLastWatched,
                    highlightBadgeLabel:
                        isLastWatched ? 'Terakhir ditonton' : null,
                    selectionMode: _selectionMode,
                    isSelected: _selectedEpisodeIds.contains(episode.episodeId),
                    onTap: _selectionMode
                        ? () => _toggleSelected(episode.episodeId)
                        : () => _openEpisode(detail, episode.episodeId),
                    onLongPress: () => _enterSelectionWith(episode.episodeId),
                    onDownloadTap: () => unawaited(
                      _promptDownloadResolution(
                        detail: detail,
                        episodes: <EpisodeItem>[episode],
                      ),
                    ),
                    onCancelDownloadTap: () => unawaited(
                      ref
                          .read(downloadsProvider.notifier)
                          .cancel(episode.episodeId),
                    ),
                  );
                },
              ),
            ),
          if (detail.recommendedAnimeList.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 28, 0, 0),
                child: _RecommendationsSection(
                  recommendations: detail.recommendedAnimeList,
                  onTapAnime: (animeId) => context.push('/anime/$animeId'),
                ),
              ),
            ),
          const SliverToBoxAdapter(
            child: SizedBox(height: 88),
          ),
        ],
      ),
    );
  }
}

class _CinemaHeader extends StatelessWidget {
  const _CinemaHeader({
    required this.detail,
    required this.lastWatched,
    required this.oldestEpisode,
    required this.newestEpisode,
    required this.continueLabel,
    required this.onCoverTap,
    required this.onPrimaryTap,
    required this.onLatestTap,
  });

  final AnimeDetail detail;
  final WatchHistoryItem? lastWatched;
  final EpisodeItem? oldestEpisode;
  final EpisodeItem? newestEpisode;
  final String continueLabel;
  final VoidCallback onCoverTap;
  final VoidCallback onPrimaryTap;
  final VoidCallback? onLatestTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final hasScore = detail.score != null &&
        detail.score!.trim().isNotEmpty &&
        detail.score!.trim() != '-';
    final hasStatus = detail.status != null && detail.status!.trim().isNotEmpty;
    final canPlayPrimary = lastWatched != null || oldestEpisode != null;

    return Stack(
      children: [
        Positioned.fill(
          child: ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                  child: Opacity(
                    opacity: 0.34,
                    child: PosterImage(
                      imageUrl: detail.poster,
                      borderRadius: BorderRadius.zero,
                      memCacheWidth: 240,
                    ),
                  ),
                ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0x88111113),
                        Color(0xDD111113),
                        AppColors.canvas,
                      ],
                      stops: [0.0, 0.72, 1.0],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Tappable cover image opens fullscreen zoom dialog.
              GestureDetector(
                onTap: onCoverTap,
                child: Stack(
                  children: [
                    Container(
                      width: 122,
                      decoration: BoxDecoration(
                        borderRadius: AppRadii.borderMd,
                        border: Border.all(color: AppColors.borderStrong),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x88000000),
                            blurRadius: 16,
                            offset: Offset(0, 8),
                          ),
                        ],
                      ),
                      child: AspectRatio(
                        aspectRatio: 2 / 3,
                        child: PosterImage(
                          imageUrl: detail.poster,
                          borderRadius: AppRadii.borderMd,
                          memCacheWidth: 360,
                        ),
                      ),
                    ),
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.62),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Icon(
                          Icons.zoom_in_rounded,
                          size: 14,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      detail.title,
                      style: textTheme.headlineSmall?.copyWith(height: 1.2),
                    ),
                    if (detail.japanese != null &&
                        detail.japanese!.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        detail.japanese!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (hasStatus)
                          _BadgePill(
                            label: detail.status!,
                            accent: detail.status!
                                .toLowerCase()
                                .contains('ongoing'),
                          ),
                        if (hasScore)
                          _BadgePill(
                            icon: Icons.star_rounded,
                            iconColor: const Color(0xFFF5B942),
                            label: detail.score!,
                          ),
                        if (detail.type != null &&
                            detail.type!.trim().isNotEmpty)
                          _BadgePill(label: detail.type!),
                      ],
                    ),
                    // Primary action buttons right below Status / Score / Format.
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          minimumSize: const Size(0, 38),
                        ),
                        onPressed: canPlayPrimary ? onPrimaryTap : null,
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: Text(
                          continueLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          minimumSize: const Size(0, 36),
                        ),
                        onPressed: onLatestTap,
                        icon: const Icon(Icons.fast_forward_rounded, size: 16),
                        label: Text(
                          newestEpisode != null
                              ? 'Terbaru (${newestEpisode!.normalizedLabel})'
                              : 'Episode Terbaru',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BadgePill extends StatelessWidget {
  const _BadgePill({
    required this.label,
    this.icon,
    this.iconColor,
    this.accent = false,
  });

  final String label;
  final IconData? icon;
  final Color? iconColor;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: accent
            ? AppColors.accent.withValues(alpha: 0.22)
            : AppColors.elevated,
        borderRadius: AppRadii.borderSm,
        border: Border.all(
          color: accent ? AppColors.accentCue : AppColors.borderStrong,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(
              icon,
              size: 13,
              color: iconColor ?? AppColors.textPrimary,
            ),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: accent ? AppColors.accentText : AppColors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }
}

class _SpecsAndGenresSection extends StatelessWidget {
  const _SpecsAndGenresSection({
    required this.detail,
    required this.onGenreTap,
  });

  final AnimeDetail detail;
  final ValueChanged<GenreItem> onGenreTap;

  @override
  Widget build(BuildContext context) {
    final specs = <({String label, String value})>[
      if (_hasText(detail.status)) (label: 'Status', value: detail.status!),
      if (_hasText(detail.score)) (label: 'Skor', value: detail.score!),
      if (_hasText(detail.type)) (label: 'Tipe', value: detail.type!),
      if (_hasText(detail.episodes))
        (label: 'Total Episode', value: detail.episodes!),
      if (_hasText(detail.duration)) (label: 'Durasi', value: detail.duration!),
      if (_hasText(detail.studios)) (label: 'Studio', value: detail.studios!),
      if (_hasText(detail.aired))
        (label: 'Tanggal Rilis', value: detail.aired!),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (detail.genres.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: detail.genres.map((genre) {
              return ActionChip(
                label: Text(genre.title),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                visualDensity: VisualDensity.compact,
                onPressed: () => onGenreTap(genre),
              );
            }).toList(growable: false),
          ),
          const SizedBox(height: 14),
        ],
        if (specs.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: AppRadii.borderMd,
              border: Border.all(color: AppColors.border),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final itemWidth = (constraints.maxWidth - 12) / 2;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: specs.map((spec) {
                    return SizedBox(
                      width: itemWidth,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            spec.label,
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(
                                  color: AppColors.textMuted,
                                ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            spec.value,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ],
                      ),
                    );
                  }).toList(growable: false),
                );
              },
            ),
          ),
      ],
    );
  }

  static bool _hasText(String? value) =>
      value != null && value.trim().isNotEmpty;
}

class _SynopsisSection extends StatelessWidget {
  const _SynopsisSection({
    required this.synopsisText,
    required this.expanded,
    required this.onToggle,
  });

  final String synopsisText;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final trimmed = synopsisText.trim();
    final isCollapsible = trimmed.length > 180 || trimmed.contains('\n');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Sinopsis', style: textTheme.titleMedium),
        const SizedBox(height: 8),
        if (trimmed.isEmpty)
          Text(
            'Sinopsis belum tersedia untuk anime ini.',
            style: textTheme.bodyMedium?.copyWith(color: AppColors.textMuted),
          )
        else ...[
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            alignment: Alignment.topLeft,
            child: Text(
              trimmed,
              maxLines: expanded || !isCollapsible ? null : 4,
              overflow: expanded || !isCollapsible
                  ? TextOverflow.visible
                  : TextOverflow.ellipsis,
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.textPrimary.withValues(alpha: 0.9),
                height: 1.55,
              ),
            ),
          ),
          if (isCollapsible) ...[
            const SizedBox(height: 4),
            TextButton.icon(
              onPressed: onToggle,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: Icon(
                expanded
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                size: 18,
              ),
              label: Text(expanded ? 'Sembunyikan' : 'Baca selengkapnya'),
            ),
          ],
        ],
      ],
    );
  }
}

class _EpisodeListHeader extends StatelessWidget {
  const _EpisodeListHeader({
    required this.totalCount,
    required this.searchController,
    required this.query,
    required this.sortNewestFirst,
    required this.selectionMode,
    required this.onToggleSelectionMode,
    required this.onQueryChanged,
    required this.onClearQuery,
    required this.onToggleSort,
  });

  final int totalCount;
  final TextEditingController searchController;
  final String query;
  final bool sortNewestFirst;
  final bool selectionMode;
  final VoidCallback onToggleSelectionMode;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onClearQuery;
  final VoidCallback onToggleSort;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Daftar Episode', style: textTheme.titleMedium),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.elevated,
                borderRadius: AppRadii.borderSm,
                border: Border.all(color: AppColors.border),
              ),
              child: Text(
                '$totalCount',
                style: textTheme.labelSmall?.copyWith(
                  color: AppColors.textMuted,
                ),
              ),
            ),
            const Spacer(),
            if (totalCount > 0) ...[
              InkWell(
                onTap: onToggleSelectionMode,
                borderRadius: AppRadii.borderSm,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: selectionMode
                        ? AppColors.accent.withValues(alpha: 0.2)
                        : AppColors.surface,
                    borderRadius: AppRadii.borderSm,
                    border: Border.all(
                      color: selectionMode
                          ? AppColors.accentCue
                          : AppColors.borderStrong,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        selectionMode
                            ? Icons.close_rounded
                            : Icons.checklist_rounded,
                        size: 14,
                        color: AppColors.accentText,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        selectionMode ? 'Batal' : 'Pilih',
                        style: textTheme.labelSmall?.copyWith(
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
            InkWell(
              onTap: onToggleSort,
              borderRadius: AppRadii.borderSm,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: AppRadii.borderSm,
                  border: Border.all(color: AppColors.borderStrong),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      sortNewestFirst
                          ? Icons.arrow_downward_rounded
                          : Icons.arrow_upward_rounded,
                      size: 14,
                      color: AppColors.accentText,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      sortNewestFirst ? 'Terbaru' : 'Terlama',
                      style: textTheme.labelSmall?.copyWith(
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: searchController,
          onChanged: onQueryChanged,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Cari episode...',
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            suffixIcon: query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Hapus pencarian',
                    onPressed: onClearQuery,
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
            isDense: true,
          ),
        ),
      ],
    );
  }
}

class _RecommendationsSection extends StatelessWidget {
  const _RecommendationsSection({
    required this.recommendations,
    required this.onTapAnime,
  });

  final List<RecommendedAnimeItem> recommendations;
  final ValueChanged<String> onTapAnime;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'Rekomendasi Serupa',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 224,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            itemCount: recommendations.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final rec = recommendations[index];
              return SizedBox(
                width: 118,
                child: AnimePosterCard(
                  title: rec.title,
                  posterUrl: rec.poster,
                  onTap: () => onTapAnime(rec.animeId),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _AnimeDetailSkeleton extends StatelessWidget {
  const _AnimeDetailSkeleton();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(title: const Text('Detail Anime')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBox(
                  width: 122,
                  height: 183,
                  borderRadius: AppRadii.borderMd,
                ),
                SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonBox(height: 22, width: double.infinity),
                      SizedBox(height: 8),
                      SkeletonBox(height: 14, width: 120),
                      SizedBox(height: 12),
                      Row(
                        children: [
                          SkeletonBox(height: 24, width: 64),
                          SizedBox(width: 8),
                          SkeletonBox(height: 24, width: 52),
                        ],
                      ),
                      SizedBox(height: 12),
                      SkeletonBox(height: 38, width: double.infinity),
                      SizedBox(height: 8),
                      SkeletonBox(height: 36, width: double.infinity),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            const SkeletonBox(height: 120, width: double.infinity),
            const SizedBox(height: 24),
            ...List.generate(
              5,
              (_) => const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: SkeletonBox(height: 58, width: double.infinity),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
