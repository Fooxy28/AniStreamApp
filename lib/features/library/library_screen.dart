import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/storage/local_library_store.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/poster_image.dart';
import '../../core/widgets/state_views.dart';
import '../../data/providers/app_providers.dart';

/// Offline-first Library tab containing local bookmarks ("Daftar Tonton")
/// and watch history ("Riwayat").
class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bookmarks = ref.watch(bookmarksProvider);
    final history = ref.watch(watchHistoryProvider);

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Pustaka'),
          bottom: TabBar(
            tabs: [
              Tab(text: 'Daftar Tonton (${bookmarks.length})'),
              Tab(text: 'Riwayat (${history.length})'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _BookmarksTab(bookmarks: bookmarks),
            _HistoryTab(history: history),
          ],
        ),
      ),
    );
  }
}

class _BookmarksTab extends ConsumerWidget {
  const _BookmarksTab({required this.bookmarks});

  final List<SavedBookmark> bookmarks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (bookmarks.isEmpty) {
      return const AppEmptyView(
        title: 'Daftar Tonton Masih Kosong',
        message:
            'Simpan anime favoritmu dari halaman detail agar mudah ditemukan kembali, bahkan saat offline.',
        icon: Icons.bookmark_border_rounded,
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      itemCount: bookmarks.length,
      separatorBuilder: (context, index) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final item = bookmarks[index];
        return _BookmarkTile(
          item: item,
          onTap: () => context.push('/anime/${item.animeId}'),
          onRemove: () async {
            await ref.read(bookmarksProvider.notifier).remove(item.animeId);
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('"${item.title}" dihapus dari Daftar Tonton.'),
              ),
            );
          },
        );
      },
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
                            color: AppColors.textPrimary,
                            fontSize: 10.5,
                          ),
                        ),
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

class _HistoryTab extends ConsumerWidget {
  const _HistoryTab({required this.history});

  final List<WatchHistoryItem> history;

  Future<void> _confirmClearAll(BuildContext context, WidgetRef ref) async {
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
  Widget build(BuildContext context, WidgetRef ref) {
    if (history.isEmpty) {
      return const AppEmptyView(
        title: 'Belum Ada Riwayat Tontonan',
        message:
            'Episode yang kamu tonton akan muncul di sini agar bisa dilanjutkan kapan saja.',
        icon: Icons.history_rounded,
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Menampilkan ${history.length} tontonan terakhir',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              TextButton.icon(
                onPressed: () => _confirmClearAll(context, ref),
                icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                label: const Text('Hapus Semua'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            itemCount: history.length,
            separatorBuilder: (context, index) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final item = history[index];
              return _HistoryTile(
                item: item,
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
    required this.onTap,
    required this.onRemove,
  });

  final WatchHistoryItem item;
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
                      _formatRelativeTime(item.watchedAt),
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
