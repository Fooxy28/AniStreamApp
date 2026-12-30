import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'state_views.dart';

/// Standard headers for poster image requests: explicitly clears Referer
/// to bypass hotlink protection on upstream image hosts.
const Map<String, String> kPosterImageHeaders = {
  'Referer': '',
  'User-Agent':
      'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36',
};

/// Cached network poster image with no-Referer headers, shimmer loading,
/// and dark cinema error fallback.
class PosterImage extends StatelessWidget {
  const PosterImage({
    super.key,
    required this.imageUrl,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius = AppRadii.borderMd,
    this.memCacheWidth,
    this.memCacheHeight,
  });

  final String? imageUrl;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadiusGeometry borderRadius;
  final int? memCacheWidth;
  final int? memCacheHeight;

  @override
  Widget build(BuildContext context) {
    final trimmedUrl = imageUrl?.trim() ?? '';

    Widget content;
    if (trimmedUrl.isEmpty) {
      content = _PosterFallback(width: width, height: height);
    } else {
      content = CachedNetworkImage(
        imageUrl: trimmedUrl,
        httpHeaders: kPosterImageHeaders,
        width: width,
        height: height,
        fit: fit,
        memCacheWidth: memCacheWidth ?? 360,
        memCacheHeight: memCacheHeight,
        maxWidthDiskCache: 540,
        fadeInDuration: const Duration(milliseconds: 160),
        placeholder: (context, url) => SkeletonBox(
          width: width,
          height: height,
          borderRadius: BorderRadius.zero,
        ),
        errorWidget: (context, url, error) => _PosterFallback(
          width: width,
          height: height,
        ),
      );
    }

    return ClipRRect(
      borderRadius: borderRadius,
      child: content,
    );
  }
}

class _PosterFallback extends StatelessWidget {
  const _PosterFallback({
    this.width,
    this.height,
  });

  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: const BoxDecoration(
        color: AppColors.elevated,
      ),
      alignment: Alignment.center,
      child: const Icon(
        Icons.movie_outlined,
        color: AppColors.textMuted,
        size: 28,
      ),
    );
  }
}
