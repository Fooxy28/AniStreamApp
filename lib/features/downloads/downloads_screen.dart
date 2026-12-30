import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/anime_text_utils.dart';
import '../../core/widgets/poster_image.dart';
import '../../core/widgets/state_views.dart';
import '../../data/providers/app_providers.dart';
import '../../data/providers/download_provider.dart';
import '../library/library_screen.dart';

/// Standalone offline-first Downloads route (`/downloads`), used when launching
/// the app without internet or clicking "Download" from the offline banner.
class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOnline = ref.watch(connectivityProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Download Offline'),
        actions: [
          IconButton(
            tooltip: 'Antrean unduhan',
            onPressed: () => context.push('/downloads/queue'),
            icon: const Icon(Icons.downloading_rounded),
          ),
          if (!isOnline)
            TextButton.icon(
              onPressed: () async {
                final online =
                    await ref.read(connectivityProvider.notifier).refresh();
                if (!context.mounted) return;
                if (online) {
                  context.go('/');
                } else {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Masih offline. Periksa koneksi internetmu.'),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.wifi_rounded, size: 18),
              label: const Text('Online'),
            ),
        ],
      ),
      body: const DownloadsTabBody(),
    );
  }
}

/// Reusable downloads body embedded in Pustaka's `Download` tab and `/downloads`.
class DownloadsTabBody extends ConsumerStatefulWidget {
  const DownloadsTabBody({super.key});

  @override
  ConsumerState<DownloadsTabBody> createState() => _DownloadsTabBodyState();
}

class _DownloadsTabBodyState extends ConsumerState<DownloadsTabBody> {
  String? _contentFilter;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(downloadsProvider);
    final groups =
        state.completedAnimeGroups(contentTypeFilter: _contentFilter);
    final queueCount = state.activeOrFailedItems.length;
    final activeCount = state.activeCount;
    final totalBytes = state.totalCompletedBytes;

    return Column(
      children: [
        ContentTypeFilterBar(
          selected: _contentFilter,
          onChanged: (v) => setState(() => _contentFilter = v),
        ),
        // Active queue banner / shortcut to progress page
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Material(
            color: activeCount > 0
                ? const Color(0xFF1A2938)
                : AppColors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: AppRadii.borderMd,
              side: BorderSide(
                color: activeCount > 0
                    ? const Color(0xFF64B5F6)
                    : AppColors.border,
              ),
            ),
            child: InkWell(
              borderRadius: AppRadii.borderMd,
              onTap: () => context.push('/downloads/queue'),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(
                      activeCount > 0
                          ? Icons.downloading_rounded
                          : Icons.storage_rounded,
                      size: 20,
                      color: activeCount > 0
                          ? const Color(0xFF64B5F6)
                          : AppColors.accentText,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            activeCount > 0
                                ? '$activeCount unduhan sedang berjalan'
                                : (queueCount > 0
                                    ? '$queueCount unduhan tertunda/gagal'
                                    : 'Lihat Progres Unduhan'),
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          Text(
                            'Penyimpanan terpakai: ${formatBytes(totalBytes)}',
                            style:
                                Theme.of(context).textTheme.labelSmall?.copyWith(
                                      color: AppColors.textMuted,
                                    ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.textMuted,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: groups.isEmpty
              ? const AppEmptyView(
                  title: 'Belum Ada Video Diunduh',
                  message:
                      'Download episode dari halaman detail anime agar bisa ditonton offline langsung di aplikasi.',
                  icon: Icons.download_for_offline_outlined,
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                  itemCount: groups.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final group = groups[index];
                    return Material(
                      color: AppColors.surface,
                      shape: const RoundedRectangleBorder(
                        borderRadius: AppRadii.borderMd,
                        side: BorderSide(color: AppColors.border),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => context.push('/downloads/${group.animeId}'),
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Row(
                            children: [
                              PosterImage(
                                imageUrl: group.animePoster,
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
                                      group.animeTitle,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall
                                          ?.copyWith(height: 1.3),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      '${group.episodes.length} episode • ${formatBytes(group.totalBytes)}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                            color: const Color(0xFF4CAF50),
                                          ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      group.isDonghua ? 'Donghua' : 'Anime',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                            color: AppColors.textMuted,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Hapus semua episode anime ini',
                                onPressed: () =>
                                    _confirmDeleteAnime(context, group.animeId, group.animeTitle),
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  color: AppColors.textMuted,
                                  size: 20,
                                ),
                              ),
                              const Icon(
                                Icons.chevron_right_rounded,
                                color: AppColors.textMuted,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _confirmDeleteAnime(
    BuildContext context,
    String animeId,
    String title,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Hapus Unduhan?'),
        content: Text('Semua episode offline "$title" akan dihapus.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogCtx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(downloadsProvider.notifier).deleteAnime(animeId);
    }
  }
}
