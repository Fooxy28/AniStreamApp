import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/storage/download_store.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/anime_text_utils.dart';
import '../../core/widgets/poster_image.dart';
import '../../core/widgets/state_views.dart';
import '../../data/providers/download_provider.dart';

/// Displays live progress of active, queued, and failed downloads (`/downloads/queue`).
class DownloadQueueScreen extends ConsumerWidget {
  const DownloadQueueScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(
      downloadsProvider.select((s) => s.activeOrFailedItems),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text('Antrean Unduhan (${items.length})'),
      ),
      body: items.isEmpty
          ? const AppEmptyView(
              title: 'Tidak Ada Unduhan Aktif',
              message:
                  'Semua unduhan telah selesai. Kamu dapat menontonnya di tab Download pada Pustaka.',
              icon: Icons.check_circle_outline_rounded,
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final item = items[index];
                final pct = (item.progress * 100).round();
                final isFailed = item.status == DownloadStatus.failed;
                final isQueued = item.status == DownloadStatus.queued;

                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: AppRadii.borderMd,
                    border: Border.all(
                      color: isFailed
                          ? AppColors.accentCue
                          : AppColors.border,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          PosterImage(
                            imageUrl: item.animePoster,
                            width: 48,
                            height: 68,
                            borderRadius: AppRadii.borderSm,
                            memCacheWidth: 140,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.animeTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${item.episodeLabel} • ${item.resolution}',
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelSmall
                                      ?.copyWith(color: AppColors.textMuted),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  isFailed
                                      ? (item.errorMessage ?? 'Unduhan gagal')
                                      : (isQueued
                                          ? 'Menunggu antrean...'
                                          : '$pct% • ${formatBytes(item.receivedBytes)}'
                                              '${item.totalBytes > 0 ? ' / ${formatBytes(item.totalBytes)}' : ''}'),
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelSmall
                                      ?.copyWith(
                                        color: isFailed
                                            ? AppColors.accentText
                                            : const Color(0xFF64B5F6),
                                      ),
                                ),
                              ],
                            ),
                          ),
                          if (isFailed)
                            IconButton(
                              tooltip: 'Coba lagi',
                              onPressed: () async {
                                final msg = await ref
                                    .read(downloadsProvider.notifier)
                                    .retry(item.episodeId);
                                if (msg != null && context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(msg)),
                                  );
                                }
                              },
                              icon: const Icon(
                                Icons.refresh_rounded,
                                color: AppColors.accentText,
                              ),
                            ),
                          IconButton(
                            tooltip: isFailed ? 'Hapus' : 'Batalkan',
                            onPressed: () => ref
                                .read(downloadsProvider.notifier)
                                .cancel(item.episodeId),
                            icon: const Icon(
                              Icons.close_rounded,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                      if (!isFailed) ...[
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: (!isQueued && item.progress > 0)
                                ? item.progress
                                : null,
                            minHeight: 4,
                            backgroundColor: AppColors.elevated,
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              Color(0xFF64B5F6),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
    );
  }
}
