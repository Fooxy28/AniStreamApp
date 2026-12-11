/// Text utilities for filtering batch entries and normalizing episode labels.
library;

final RegExp _episodeNumberPattern = RegExp(
  r'(?:episode|eps?)\s*([0-9]+(?:\.[0-9]+)?)',
  caseSensitive: false,
);

final RegExp _subIndoSuffixPattern = RegExp(
  r'\s*(?:subtitle\s+indonesia|sub\s+indo)\s*$',
  caseSensitive: false,
);

/// Returns `true` if the anime represents a `[batch]` or `-batch` entry
/// (case-insensitive) that should be excluded from streaming search results.
bool isBatchAnime(String? title, String? animeId) {
  final normalizedTitle = (title ?? '').toLowerCase();
  final normalizedId = (animeId ?? '').toLowerCase();
  return normalizedTitle.contains('[batch]') || normalizedId.contains('-batch');
}

/// Extracts the numeric episode number as a [double] if present, or `null`.
double? extractEpisodeNumber(String? title, [String? episodeId]) {
  final match = _matchEpisodeNumber(title, episodeId);
  if (match == null) return null;
  return double.tryParse(match);
}

/// Formats an episode title/ID into a compact `"Episode N"` label using
/// `RegExp(r'(?:episode|eps?)\s*([0-9]+(?:\.[0-9]+)?)', caseSensitive: false)`.
///
/// Falls back gracefully to a cleaned [title] (or [episodeId]) when no episode
/// number pattern is present.
String normalizeEpisodeLabel(String? title, [String? episodeId]) {
  final extracted = _matchEpisodeNumber(title, episodeId);
  if (extracted != null) {
    return 'Episode $extracted';
  }

  final cleanedTitle = _cleanFallbackText(title);
  if (cleanedTitle.isNotEmpty) {
    return cleanedTitle;
  }

  final cleanedId = _cleanFallbackText(
    episodeId?.replaceAll(RegExp(r'[-_]+'), ' '),
  );
  if (cleanedId.isNotEmpty) {
    return cleanedId;
  }

  return 'Episode';
}

String? _matchEpisodeNumber(String? title, String? episodeId) {
  if (title != null && title.isNotEmpty) {
    final titleMatch = _episodeNumberPattern.firstMatch(title);
    if (titleMatch != null && titleMatch.group(1) != null) {
      return titleMatch.group(1);
    }
  }

  if (episodeId != null && episodeId.isNotEmpty) {
    final spacedId = episodeId.replaceAll(RegExp(r'[-_]+'), ' ');
    final idMatch = _episodeNumberPattern.firstMatch(spacedId);
    if (idMatch != null && idMatch.group(1) != null) {
      return idMatch.group(1);
    }
  }

  return null;
}

String _cleanFallbackText(String? raw) {
  if (raw == null) return '';
  return raw
      .replaceAll(_subIndoSuffixPattern, '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}
