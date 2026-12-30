/// Text utilities for filtering batch entries, normalizing episode labels,
/// detecting Anime vs Donghua content, and parsing Indonesian release dates.
library;

final RegExp _episodeNumberPattern = RegExp(
  r'(?:episode|eps?)\s*([0-9]+(?:\.[0-9]+)?)',
  caseSensitive: false,
);

final RegExp _subIndoSuffixPattern = RegExp(
  r'\s*(?:subtitle\s+indonesia|sub\s+indo)\s*$',
  caseSensitive: false,
);

/// High-level media origin category used to separate Anime and Donghua in Library/Explore.
enum AnimeContentType { anime, donghua }

extension AnimeContentTypeX on AnimeContentType {
  String get key => name;
  String get label => this == AnimeContentType.donghua ? 'Donghua' : 'Anime';
}

/// Detects whether a series is `donghua` or `anime` from API metadata.
AnimeContentType detectContentType({
  String? type,
  Iterable<String> genres = const <String>[],
  String? title,
  String? animeId,
}) {
  final t = (type ?? '').toLowerCase();
  if (t.contains('donghua') || t.contains('chinese')) {
    return AnimeContentType.donghua;
  }
  for (final g in genres) {
    final gl = g.toLowerCase();
    if (gl.contains('donghua') || gl.contains('chinese')) {
      return AnimeContentType.donghua;
    }
  }
  final combined = '${title ?? ''} ${animeId ?? ''}'.toLowerCase();
  if (combined.contains('donghua')) {
    return AnimeContentType.donghua;
  }
  return AnimeContentType.anime;
}

/// Normalizes a stored contentType string (`'anime'` / `'donghua'`).
String normalizeContentTypeKey(String? raw) {
  if (raw != null && raw.toLowerCase().contains('donghua')) {
    return AnimeContentType.donghua.key;
  }
  return AnimeContentType.anime.key;
}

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

const Map<String, int> _monthLookup = <String, int>{
  'jan': 1,
  'januari': 1,
  'january': 1,
  'feb': 2,
  'februari': 2,
  'february': 2,
  'mar': 3,
  'maret': 3,
  'march': 3,
  'apr': 4,
  'april': 4,
  'may': 5,
  'mei': 5,
  'jun': 6,
  'juni': 6,
  'june': 6,
  'jul': 7,
  'juli': 7,
  'july': 7,
  'agu': 8,
  'ags': 8,
  'agustus': 8,
  'aug': 8,
  'august': 8,
  'sep': 9,
  'sept': 9,
  'september': 9,
  'okt': 10,
  'oktober': 10,
  'oct': 10,
  'october': 10,
  'nov': 11,
  'november': 11,
  'des': 12,
  'desember': 12,
  'dec': 12,
  'december': 12,
};

/// Parses a 4-digit release year from strings like `"03 Oktober 2017"`,
/// `"Apr 19, 2023"`, or `"2026-10-05"`.
int? parseReleaseYear(String? rilis) {
  if (rilis == null || rilis.trim().isEmpty) return null;
  final match = RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch(rilis);
  if (match == null) return null;
  return int.tryParse(match.group(1)!);
}

/// Parses a release month (1..12) from Indonesian/English/ISO date strings.
int? parseReleaseMonth(String? rilis) {
  if (rilis == null || rilis.trim().isEmpty) return null;
  final text = rilis.trim().toLowerCase();
  final iso = RegExp(r'\b(?:19|20)\d{2}-(\d{1,2})(?:-\d{1,2})?\b').firstMatch(text);
  if (iso != null) {
    final m = int.tryParse(iso.group(1)!);
    if (m != null && m >= 1 && m <= 12) return m;
  }
  final words = RegExp(r'[a-z]+').allMatches(text);
  for (final match in words) {
    final month = _monthLookup[match.group(0)!];
    if (month != null) return month;
  }
  return null;
}

/// Parses a comparable [DateTime] from a `rilis` string for sorting newest/oldest.
DateTime? parseReleaseDate(String? rilis) {
  final year = parseReleaseYear(rilis);
  if (year == null) return null;
  final month = parseReleaseMonth(rilis) ?? 1;
  final dayMatch = RegExp(r'\b(\d{1,2})\b').firstMatch(
    (rilis ?? '').replaceAll(RegExp(r'\b(?:19|20)\d{2}\b'), ''),
  );
  final day = (dayMatch != null ? int.tryParse(dayMatch.group(1)!) : null) ?? 1;
  return DateTime(year, month.clamp(1, 12), day.clamp(1, 28));
}

/// Parses anime release season (`Winter`, `Spring`, `Summer`, `Fall`) from `rilis`.
String? parseReleaseSeason(String? rilis) {
  if (rilis == null || rilis.trim().isEmpty) return null;
  final lower = rilis.toLowerCase();
  if (lower.contains('winter')) return 'Winter';
  if (lower.contains('spring')) return 'Spring';
  if (lower.contains('summer')) return 'Summer';
  if (lower.contains('fall') || lower.contains('autumn')) return 'Fall';
  final month = parseReleaseMonth(rilis);
  if (month == null) return null;
  if (month <= 3) return 'Winter';
  if (month <= 6) return 'Spring';
  if (month <= 9) return 'Summer';
  return 'Fall';
}

/// Parses a Unix epoch (seconds or milliseconds) into local [DateTime].
DateTime? parseUnixTimestamp(dynamic value) {
  if (value == null) return null;
  int? raw;
  if (value is int) {
    raw = value;
  } else if (value is num) {
    raw = value.toInt();
  } else {
    raw = int.tryParse(value.toString().trim());
  }
  if (raw == null || raw <= 0) return null;
  final millis = raw < 100000000000 ? raw * 1000 : raw;
  return DateTime.fromMillisecondsSinceEpoch(millis);
}

/// Parses an ongoing item's release/update date from `updated` timestamp or
/// Indonesian relative strings in `last_up` (e.g. `"2 hari lalu"`, `"Kemarin"`).
DateTime? parseOngoingReleaseDate(
  String? lastUp,
  dynamic updated, {
  DateTime? now,
}) {
  final ts = parseUnixTimestamp(updated);
  if (ts != null) return ts;

  if (lastUp == null || lastUp.trim().isEmpty) return null;
  final refNow = now ?? DateTime.now();
  final lower = lastUp.trim().toLowerCase();

  final iso = DateTime.tryParse(lastUp.trim());
  if (iso != null) return iso;

  if (lower.contains('baru') ||
      lower.contains('hari ini') ||
      lower.contains('menit') ||
      lower.contains('jam') ||
      lower.contains('detik')) {
    return refNow;
  }
  if (lower.contains('kemarin')) {
    return refNow.subtract(const Duration(days: 1));
  }
  final daysAgo = RegExp(r'(\d+)\s*hari').firstMatch(lower);
  if (daysAgo != null) {
    final d = int.tryParse(daysAgo.group(1)!);
    if (d != null) return refNow.subtract(Duration(days: d));
  }
  final weeksAgo = RegExp(r'(\d+)\s*minggu').firstMatch(lower);
  if (weeksAgo != null) {
    final w = int.tryParse(weeksAgo.group(1)!);
    if (w != null) return refNow.subtract(Duration(days: w * 7));
  }
  return parseReleaseDate(lastUp);
}

const List<String> _indonesianWeekdays = <String>[
  'Senin',
  'Selasa',
  'Rabu',
  'Kamis',
  'Jumat',
  'Sabtu',
  'Minggu',
];

const List<String> _indonesianMonthsShort = <String>[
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

/// Returns an Indonesian weekday header label such as `"Hari Ini (Selasa)"`,
/// `"Kemarin (Senin)"`, or `"Sabtu, 26 Des"`.
String indonesianDayLabel(DateTime date, {DateTime? now}) {
  final ref = now ?? DateTime.now();
  final today = DateTime(ref.year, ref.month, ref.day);
  final target = DateTime(date.year, date.month, date.day);
  final diffDays = today.difference(target).inDays;
  final dayName = _indonesianWeekdays[(target.weekday - 1).clamp(0, 6)];

  if (diffDays == 0) return 'Hari Ini ($dayName)';
  if (diffDays == 1) return 'Kemarin ($dayName)';
  final monthName = _indonesianMonthsShort[(target.month - 1).clamp(0, 11)];
  return '$dayName, ${target.day} $monthName';
}

/// Formats bytes into a human-readable size label (`B`, `KB`, `MB`, `GB`).
String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}
