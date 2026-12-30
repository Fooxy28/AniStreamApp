import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/storage/local_library_store.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/poster_image.dart';
import '../../core/widgets/state_views.dart';
import '../../data/providers/app_providers.dart';
import '../../data/providers/download_provider.dart';
import '../downloads/downloads_screen.dart';

/// Shared Anime / Donghua filter chip row for Pustaka tabs.
class ContentTypeFilterBar extends StatelessWidget {
  const ContentTypeFilterBar({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final String? selected; // null = Semua | 'anime' | 'donghua'
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            ChoiceChip(
              label: const Text('Semua'),
              selected: selected == null,
              showCheckmark: false,
              onSelected: (_) => onChanged(null),
            ),
            const SizedBox(width: 8),
            ChoiceChip(
              label: const Text('Anime'),
              selected: selected == 'anime',
              showCheckmark: false,
              onSelected: (_) => onChanged('anime'),
            ),
            const SizedBox(width: 8),
            ChoiceChip(
              label: const Text('Donghua'),
              selected: selected == 'donghua',
              showCheckmark: false,
              onSelected: (_) => onChanged('donghua'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Offline-first Library tab containing Daftar Tonton, Riwayat, and Download,
/// each with `Semua` / `Anime` / `Donghua` filter chips.
class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bookmarks = ref.watch(bookmarksProvider);
    final history = ref.watch(watchHistoryProvider);
    final completedDownloads = ref.watch(
      downloadsProvider.select((s) => s.completedAnimeGroups().length),
    );

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Pustaka'),
          actions: [
            IconButton(
              tooltip: 'Pengaturan',
              onPressed: () => context.push('/settings'),
              icon: const Icon(Icons.settings_outlined),
            ),
            const SizedBox(width: 4),
          ],
          bottom: TabBar(
            isScrollable: false,
            tabs: [
              Tab(text: 'Tonton (${bookmarks.length})'),
              Tab(text: 'Riwayat (${history.length})'),
              Tab(text: 'Download ($completedDownloads)'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _BookmarksTab(bookmarks: bookmarks),
            _HistoryTab(history: history),
            const DownloadsTabBody(),
          ],
        ),
      ),
    );
  }
}

class _BookmarksTab extends ConsumerStatefulWidget {
  const _BookmarksTab({required this.bookmarks});

  final List<SavedBookmark> bookmarks;

  @override
  ConsumerState<_BookmarksTab> createState() => _BookmarksTabState();
}

class _BookmarksTabState extends ConsumerState<_BookmarksTab> {
  String? _contentFilter;

  @override
  Widget build(BuildContext context) {
    final filtered = widget.bookmarks.where((item) {
      if (_contentFilter == 'anime') return !item.isDonghua;
      if (_contentFilter == 'donghua') return item.isDonghua;
      return true;
    }).toList(growable: false);

    return Column(
      children: [
        ContentTypeFilterBar(
          selected: _contentFilter,
          onChanged: (v) => setState(() => _contentFilter = v),
        ),
        Expanded(
          child: filtered.isEmpty
              ? AppEmptyView(
                  title: _contentFilter == null
                      ? 'Daftar Tonton Masih Kosong'
                      : 'Belum Ada ${_contentFilter == 'donghua' ? 'Donghua' : 'Anime'} Tersimpan',
                  message:
                      'Simpan favoritmu dari halaman detail agar mudah ditemukan kembali, bahkan saat offline.',
                  icon: Icons.bookmark_border_rounded,
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 88),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final item = filtered[index];
                    return _BookmarkTile(
                      item: item,
                      onTap: () => context.push('/anime/${item.animeId}'),
                      onRemove: () async {
                        await ref
                            .read(bookmarksProvider.notifier)
                            .remove(item.animeId);
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              '"${item.title}" dihapus dari Daftar Tonton.',
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _BookmarkTile extends StatelessWidget {
  const _BookmarkTile({
    required this.item,
    required this.onTap,
    required this.onRemove,
  });

  final SavedBookmark item;
  final VoidCallback onTap;
  final VoidCallback onRemove;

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
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              PosterImage(
                imageUrl: item.poster,
                width: 58,
                height: 84,
                borderRadius: AppRadii.borderSm,
                memCacheWidth: 180,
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
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: item.isDonghua
                                ? const Color(0xFF1F354D)
                                : AppColors.elevated,
                            borderRadius: AppRadii.borderSm,
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Text(
                            item.isDonghua ? 'Donghua' : 'Anime',
                            style: textTheme.labelSmall?.copyWith(
                              color: AppColors.textPrimary,
                              fontSize: 10,
                            ),
                          ),
                        ),
                        if (item.status != null && item.status!.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.elevated,
                              borderRadius: AppRadii.borderSm,
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Text(
                              item.status!,
                              style: textTheme.labelSmall?.copyWith(
                                color: AppColors.textMuted,
                                fontSize: 10,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Disimpan ${_formatRelativeTime(item.savedAt)}',
                      style: textTheme.labelSmall?.copyWith(
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Hapus dari Daftar Tonton',
                onPressed: onRemove,
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: AppColors.textMuted,
                  size: 20,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HistoryTab extends ConsumerStatefulWidget {
  const _HistoryTab({required this.history});

  final List<WatchHistoryItem> history;

  @override
  ConsumerState<_HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends ConsumerState<_HistoryTab> {
  String? _contentFilter;

  Future<void> _confirmClearAll(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppColors.surface,
          shape: const RoundedRectangleBorder(
            borderRadius: AppRadii.borderLg,
            side: BorderSide(color: AppColors.borderStrong),
          ),
          title: const Text('Hapus Semua Riwayat?'),
          content: const Text(
            'Seluruh riwayat tontonan di perangkat ini akan dihapus permanen.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Hapus Semua'),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      await ref.read(watchHistoryProvider.notifier).clearAll();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Semua riwayat tontonan telah dihapus.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = widget.history.where((item) {
      if (_contentFilter == 'anime') return !item.isDonghua;
      if (_contentFilter == 'donghua') return item.isDonghua;
      return true;
    }).toList(growable: false);

    return Column(
      children: [
        ContentTypeFilterBar(
          selected: _contentFilter,
          onChanged: (v) => setState(() => _contentFilter = v),
        ),
        if (filtered.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Menampilkan ${filtered.length} tontonan terakhir',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _confirmClearAll(context),
                  icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                  label: const Text('Hapus Semua'),
                ),
              ],
            ),
          ),
        Expanded(
          child: filtered.isEmpty
              ? const AppEmptyView(
                  title: 'Belum Ada Riwayat Tontonan',
                  message:
                      'Episode yang kamu tonton akan muncul di sini agar bisa dilanjutkan kapan saja.',
                  icon: Icons.history_rounded,
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final item = filtered[index];
                    final progress = ref.watch(
                      episodeProgressProvider.select((m) => m[item.episodeId]),
                    );
                    return _HistoryTile(
                      item: item,
                      progressFraction: progress?.progressFraction ?? 0.0,
                      onTap: () {
                        context.push(
                          '/watch/${item.episodeId}',
                          extra: <String, String?>{
                            'animeId': item.animeId,
                            'animeTitle': item.animeTitle,
                            'poster': item.poster,
                          },
                        );
                      },
                      onRemove: () async {
                        await ref.read(watchHistoryProvider.notifier).remove(
                              item.episodeId,
                              animeId: item.animeId,
                            );
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Riwayat tontonan dihapus.'),
                          ),
                        );
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({
    required this.item,
    required this.progressFraction,
    required this.onTap,
    required this.onRemove,
  });

  final WatchHistoryItem item;
  final double progressFraction;
  final VoidCallback onTap;
  final VoidCallback onRemove;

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
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      PosterImage(
                        imageUrl: item.poster,
                        width: 58,
                        height: 84,
                        borderRadius: AppRadii.borderSm,
                        memCacheWidth: 180,
                      ),
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: AppColors.scrim,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.accentCue),
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          size: 18,
                          color: AppColors.onAccent,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.animeTitle.isNotEmpty
                              ? item.animeTitle
                              : item.episodeTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleSmall?.copyWith(height: 1.3),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          item.episodeTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.labelMedium?.copyWith(
                            color: AppColors.accentText,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          '${item.isDonghua ? 'Donghua' : 'Anime'} • ${_formatRelativeTime(item.watchedAt)}',
                          style: textTheme.labelSmall?.copyWith(
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Hapus dari Riwayat',
                    onPressed: onRemove,
                    icon: const Icon(
                      Icons.close_rounded,
                      color: AppColors.textMuted,
                      size: 20,
                    ),
                  ),
                ],
              ),
            ),
            if (progressFraction > 0.01)
              LinearProgressIndicator(
                value: progressFraction.clamp(0.0, 1.0),
                minHeight: 3,
                backgroundColor: AppColors.elevated,
                valueColor: const AlwaysStoppedAnimation<Color>(
                  AppColors.accentCue,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

const List<String> _kShortMonths = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'Mei',
  'Jun',
  'Jul',
  'Agu',
  'Sep',
  'Okt',
  'Nov',
  'Des',
];

String _formatRelativeTime(DateTime timestamp) {
  if (timestamp.millisecondsSinceEpoch <= 0) {
    return 'Baru saja';
  }
  final now = DateTime.now();
  final diff = now.difference(timestamp);

  if (diff.isNegative || diff.inMinutes < 1) {
    return 'Baru saja';
  }
  if (diff.inMinutes < 60) {
    return '${diff.inMinutes} menit lalu';
  }
  if (diff.inHours < 24) {
    return '${diff.inHours} jam lalu';
  }
  if (diff.inDays == 1) {
    return 'Kemarin';
  }
  if (diff.inDays < 7) {
    return '${diff.inDays} hari lalu';
  }

  final month = _kShortMonths[(timestamp.month - 1).clamp(0, 11)];
  return '${timestamp.day} $month ${timestamp.year}';
}
