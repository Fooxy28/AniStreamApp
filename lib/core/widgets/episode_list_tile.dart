import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/models/anime_models.dart';
import '../../data/providers/app_providers.dart';
import '../../data/providers/download_provider.dart';
import '../storage/download_store.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../utils/anime_text_utils.dart';

/// Shared episode row displaying:
/// - watch progress bar (0..100%)
/// - greyed watched visual state (when finished or reached outro)
/// - active download progress bar + percentage
/// - green checkmark icon when downloaded
/// - single download button or multi-select checkbox
class EpisodeListTile extends ConsumerWidget {
  const EpisodeListTile({
    super.key,
    required this.episode,
    required this.onTap,
    this.isHighlighted = false,
    this.highlightBadgeLabel,
    this.subtitleOverride,
    this.selectionMode = false,
    this.isSelected = false,
    this.onLongPress,
    this.onDownloadTap,
    this.onCancelDownloadTap,
    this.onDeleteDownloadTap,
    this.showDownloadControl = true,
  });

  final EpisodeItem episode;
  final VoidCallback? onTap;
  final bool isHighlighted;
  final String? highlightBadgeLabel;
  final String? subtitleOverride;
  final bool selectionMode;
  final bool isSelected;
  final VoidCallback? onLongPress;
  final VoidCallback? onDownloadTap;
  final VoidCallback? onCancelDownloadTap;
  final VoidCallback? onDeleteDownloadTap;
  final bool showDownloadControl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(
      episodeProgressProvider.select((m) => m[episode.episodeId]),
    );
    final download = ref.watch(
      downloadsProvider.select((s) => s.byEpisodeId[episode.episodeId]),
    );

    final isWatched = progress?.isWatched ?? false;
    final watchFraction = progress?.progressFraction ?? 0.0;
    final showWatchBar = watchFraction > 0.01;
    final isDownloading = download?.isActive ?? false;
    final isDownloaded = download?.isCompleted ?? false;
    final isDownloadFailed = download?.status == DownloadStatus.failed;
    final textTheme = Theme.of(context).textTheme;

    final Color surfaceColor;
    final Color borderColor;
    if (isSelected) {
      surfaceColor = AppColors.accent.withValues(alpha: 0.2);
      borderColor = AppColors.accentCue;
    } else if (isHighlighted) {
      surfaceColor = AppColors.accent.withValues(alpha: 0.14);
      borderColor = AppColors.accentCue;
    } else if (isWatched) {
      surfaceColor = AppColors.surface.withValues(alpha: 0.55);
      borderColor = AppColors.border.withValues(alpha: 0.65);
    } else {
      surfaceColor = AppColors.surface;
      borderColor = AppColors.border;
    }

    final titleColor = isHighlighted
        ? AppColors.accentText
        : (isWatched ? AppColors.textMuted : AppColors.textPrimary);

    final subtitleText = subtitleOverride ??
        (episode.title.trim().isNotEmpty &&
                episode.title.trim().toLowerCase() !=
                    episode.normalizedLabel.toLowerCase()
            ? episode.title
            : null);

    return Material(
      color: surfaceColor,
      borderRadius: AppRadii.borderMd,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: AppRadii.borderMd,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: AppRadii.borderMd,
            border: Border.all(color: borderColor),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 11, 8, 11),
                child: Row(
                  children: [
                    if (selectionMode)
                      Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: Icon(
                          isSelected
                              ? Icons.check_box_rounded
                              : Icons.check_box_outline_blank_rounded,
                          color: isSelected
                              ? AppColors.accentCue
                              : AppColors.textMuted,
                          size: 22,
                        ),
                      )
                    else
                      Container(
                        width: 34,
                        height: 34,
                        margin: const EdgeInsets.only(right: 12),
                        decoration: BoxDecoration(
                          color: isHighlighted
                              ? AppColors.accent
                              : (isWatched
                                  ? AppColors.canvas
                                  : AppColors.elevated),
                          borderRadius: AppRadii.borderSm,
                        ),
                        child: Icon(
                          isHighlighted
                              ? Icons.graphic_eq_rounded
                              : Icons.play_arrow_rounded,
                          size: 20,
                          color: isHighlighted
                              ? AppColors.onAccent
                              : (isWatched
                                  ? AppColors.textMuted
                                  : AppColors.textPrimary),
                        ),
                      ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  episode.normalizedLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.titleSmall?.copyWith(
                                    color: titleColor,
                                  ),
                                ),
                              ),
                              if (highlightBadgeLabel != null) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: const BoxDecoration(
                                    color: AppColors.accent,
                                    borderRadius: AppRadii.borderSm,
                                  ),
                                  child: Text(
                                    highlightBadgeLabel!,
                                    style: textTheme.labelSmall?.copyWith(
                                      color: AppColors.onAccent,
                                      fontSize: 9.5,
                                    ),
                                  ),
                                ),
                              ] else if (isWatched) ...[
                                const SizedBox(width: 6),
                                Text(
                                  'Ditonton',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: AppColors.textMuted,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (isDownloading) ...[
                            const SizedBox(height: 3),
                            Text(
                              download!.status == DownloadStatus.queued
                                  ? 'Menunggu antrean (${download.resolution})...'
                                  : 'Mengunduh ${(download.progress * 100).round()}% • ${formatBytes(download.receivedBytes)}'
                                      '${download.totalBytes > 0 ? ' / ${formatBytes(download.totalBytes)}' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.labelSmall?.copyWith(
                                color: const Color(0xFF64B5F6),
                                fontSize: 10.5,
                              ),
                            ),
                          ] else if (subtitleText != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              subtitleText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall?.copyWith(
                                color: AppColors.textMuted,
                                fontSize: 11.5,
                              ),
                            ),
                          ] else if (isDownloadFailed) ...[
                            const SizedBox(height: 2),
                            Text(
                              'Unduhan gagal — ketuk unduh untuk ulangi',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.labelSmall?.copyWith(
                                color: AppColors.accentText,
                                fontSize: 10.5,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (!selectionMode && showDownloadControl) ...[
                      if (isDownloaded) ...[
                        if (onDeleteDownloadTap != null)
                          IconButton(
                            tooltip: 'Hapus unduhan',
                            visualDensity: VisualDensity.compact,
                            onPressed: onDeleteDownloadTap,
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: AppColors.textMuted,
                            ),
                          ),
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 6),
                          child: Icon(
                            Icons.check_circle_rounded,
                            color: Color(0xFF4CAF50),
                            size: 22,
                          ),
                        ),
                      ] else if (isDownloading)
                        IconButton(
                          tooltip: 'Batalkan unduhan',
                          visualDensity: VisualDensity.compact,
                          onPressed: onCancelDownloadTap,
                          icon: SizedBox(
                            width: 22,
                            height: 22,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                CircularProgressIndicator(
                                  value: download!.progress > 0
                                      ? download.progress
                                      : null,
                                  strokeWidth: 2.2,
                                  color: const Color(0xFF64B5F6),
                                  backgroundColor: AppColors.borderStrong,
                                ),
                                const Icon(
                                  Icons.close_rounded,
                                  size: 12,
                                  color: AppColors.textPrimary,
                                ),
                              ],
                            ),
                          ),
                        )
                      else if (onDownloadTap != null)
                        IconButton(
                          tooltip: isDownloadFailed
                              ? 'Ulangi unduhan'
                              : 'Download episode',
                          visualDensity: VisualDensity.compact,
                          onPressed: onDownloadTap,
                          icon: Icon(
                            isDownloadFailed
                                ? Icons.refresh_rounded
                                : Icons.download_rounded,
                            size: 20,
                            color: isDownloadFailed
                                ? AppColors.accentText
                                : AppColors.textMuted,
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              // Active download progress bar
              if (isDownloading)
                LinearProgressIndicator(
                  value: download!.progress > 0 ? download.progress : null,
                  minHeight: 3,
                  backgroundColor: AppColors.elevated,
                  valueColor: const AlwaysStoppedAnimation<Color>(
                    Color(0xFF64B5F6),
                  ),
                ),
              // Per-episode watch progress bar
              if (showWatchBar && !isDownloading)
                LinearProgressIndicator(
                  value: isWatched ? 1.0 : watchFraction,
                  minHeight: 3,
                  backgroundColor: AppColors.elevated.withValues(alpha: 0.6),
                  valueColor: AlwaysStoppedAnimation<Color>(
                    isWatched
                        ? AppColors.textMuted.withValues(alpha: 0.55)
                        : AppColors.accentCue,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
