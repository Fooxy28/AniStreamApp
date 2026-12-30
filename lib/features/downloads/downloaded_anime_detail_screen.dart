import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/anime_text_utils.dart';
import '../../core/widgets/episode_list_tile.dart';
import '../../core/widgets/poster_image.dart';
import '../../core/widgets/state_views.dart';
import '../../data/models/anime_models.dart';
import '../../data/providers/download_provider.dart';

/// Detail view inside Downloads showing ONLY the episodes downloaded for [animeId].
class DownloadedAnimeDetailScreen extends ConsumerWidget {
  const DownloadedAnimeDetailScreen({
    super.key,
    required this.animeId,
  });

  final String animeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final episodes = ref.watch(
      downloadsProvider.select((s) => s.completedEpisodesForAnime(animeId)),
    );

    if (episodes.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Episode Offline')),
        body: const AppEmptyView(
          title: 'Belum Ada Episode Offline',
          message: 'Episode untuk anime ini telah dihapus atau belum selesai diunduh.',
          icon: Icons.download_for_offline_outlined,
        ),
      );
    }

    final first = episodes.first;
    final totalBytes = episodes.fold<int>(0, (s, e) => s + e.sizeBytes);
    final playlist = episodes
        .map(
          (e) => <String, String>{
            'episodeId': e.episodeId,
            'episodeLabel': e.episodeLabel,
            'localFilePath': e.localFilePath,
            'animeId': e.animeId,
            'animeTitle': e.animeTitle,
          },
        )
        .toList(growable: false);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          first.animeTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Lihat halaman detail online',
            onPressed: () => context.push('/anime/$animeId'),
            icon: const Icon(Icons.info_outline_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: AppRadii.borderMd,
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                PosterImage(
                  imageUrl: first.animePoster,
                  width: 72,
                  height: 106,
                  borderRadius: AppRadii.borderSm,
                  memCacheWidth: 200,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        first.animeTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${episodes.length} episode tersedia offline',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: const Color(0xFF4CAF50),
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Total ukuran: ${formatBytes(totalBytes)}',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: AppColors.textMuted,
                            ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'Episode Tersimpan',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 10),
          for (final ep in episodes) ...[
            EpisodeListTile(
              episode: EpisodeItem(
                episodeId: ep.episodeId,
                title: ep.episodeLabel,
              ),
              subtitleOverride: '${ep.resolution} • ${formatBytes(ep.sizeBytes)}',
              onTap: () {
                context.push(
                  '/watch/${ep.episodeId}',
                  extra: <String, Object?>{
                    'animeId': ep.animeId,
                    'animeTitle': ep.animeTitle,
                    'poster': ep.animePoster,
                    'localFilePath': ep.localFilePath,
                    'offlinePlaylist': playlist,
                  },
                );
              },
              onDeleteDownloadTap: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (dialogCtx) => AlertDialog(
                    backgroundColor: AppColors.surface,
                    title: const Text('Hapus Episode?'),
                    content: Text(
                      'Hapus berkas offline "${ep.episodeLabel}"?',
                    ),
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
                  await ref
                      .read(downloadsProvider.notifier)
                      .deleteEpisode(ep.episodeId);
                }
              },
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}
