/// Defensive JSON parsing helpers for inconsistent third-party API payloads.
///
/// Handles mixed value types (e.g. `episodes` as `int`, `String`, or `null`)
/// and known field aliases (`paragraphs`/`paragraphList`, `qualities`/`qualityList`,
/// `urls`/`urlList`, `url`/`details.url`).
library;

/// Safely converts [value] into a `Map<String, dynamic>`, returning an empty
/// map if [value] is `null` or not a [Map].
Map<String, dynamic> asJsonMap(dynamic value) {
  if (value is Map<String, dynamic>) {
    return value;
  }
  if (value is Map) {
    return value.map((key, val) => MapEntry(key.toString(), val));
  }
  return <String, dynamic>{};
}

/// Safely converts [value] into a `List<dynamic>`, returning an empty list
/// if [value] is `null` or not a [List].
List<dynamic> asJsonList(dynamic value) {
  if (value is List) {
    return value;
  }
  return const <dynamic>[];
}

/// Looks up [key] in [map], falling back to each key in [aliases] in order.
/// Returns the first non-null value found, or `null`.
dynamic readRawValue(
  Map<String, dynamic> map,
  String key, {
  List<String> aliases = const <String>[],
}) {
  if (map.containsKey(key) && map[key] != null) {
    return map[key];
  }
  for (final alias in aliases) {
    if (map.containsKey(alias) && map[alias] != null) {
      return map[alias];
    }
  }
  return null;
}

/// Parses an episode count field that may arrive as `int`, `num`, `String`, or
/// `null` into a trimmed non-empty `String?`.
String? parseEpisodesCount(dynamic value) {
  if (value == null) return null;
  if (value is int) return value.toString();
  if (value is num) {
    return value == value.toInt() ? value.toInt().toString() : value.toString();
  }
  final text = value.toString().trim();
  if (text.isEmpty || text.toLowerCase() == 'null') {
    return null;
  }
  return text;
}

/// Reads a trimmed non-null [String] from [map] using [key] and [aliases].
/// Returns [fallback] when missing, `null`, or blank.
String readString(
  Map<String, dynamic> map,
  String key, {
  List<String> aliases = const <String>[],
  String fallback = '',
}) {
  final value = readNullableString(map, key, aliases: aliases);
  return value ?? fallback;
}

/// Reads a trimmed `String?` from [map] using [key] and [aliases].
/// Returns `null` when missing, `null`, or whitespace-only.
String? readNullableString(
  Map<String, dynamic> map,
  String key, {
  List<String> aliases = const <String>[],
}) {
  final raw = readRawValue(map, key, aliases: aliases);
  if (raw == null) return null;
  final text = raw.toString().trim();
  return text.isEmpty ? null : text;
}

/// Reads an `int` from [map], parsing numeric strings safely.
int readInt(
  Map<String, dynamic> map,
  String key, {
  List<String> aliases = const <String>[],
  int fallback = 0,
}) {
  return readNullableInt(map, key, aliases: aliases) ?? fallback;
}

/// Reads a nullable `int?` from [map], parsing numeric strings safely.
int? readNullableInt(
  Map<String, dynamic> map,
  String key, {
  List<String> aliases = const <String>[],
}) {
  final raw = readRawValue(map, key, aliases: aliases);
  if (raw == null) return null;
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    return int.tryParse(trimmed) ?? double.tryParse(trimmed)?.toInt();
  }
  return null;
}

/// Reads a `bool` from [map], supporting boolean and string representations.
bool readBool(
  Map<String, dynamic> map,
  String key, {
  List<String> aliases = const <String>[],
  bool fallback = false,
}) {
  final raw = readRawValue(map, key, aliases: aliases);
  if (raw == null) return fallback;
  if (raw is bool) return raw;
  if (raw is num) return raw != 0;
  if (raw is String) {
    final lower = raw.trim().toLowerCase();
    if (lower == 'true' || lower == '1') return true;
    if (lower == 'false' || lower == '0') return false;
  }
  return fallback;
}

/// Reads a nested JSON object as `Map<String, dynamic>`.
Map<String, dynamic> readMap(
  Map<String, dynamic> map,
  String key, {
  List<String> aliases = const <String>[],
}) {
  final raw = readRawValue(map, key, aliases: aliases);
  return asJsonMap(raw);
}

/// Reads a nullable nested JSON object as `Map<String, dynamic>?`.
Map<String, dynamic>? readNullableMap(
  Map<String, dynamic> map,
  String key, {
  List<String> aliases = const <String>[],
}) {
  final raw = readRawValue(map, key, aliases: aliases);
  if (raw is Map) {
    return asJsonMap(raw);
  }
  return null;
}

/// Reads a nested JSON list as `List<dynamic>`.
List<dynamic> readList(
  Map<String, dynamic> map,
  String key, {
  List<String> aliases = const <String>[],
}) {
  final raw = readRawValue(map, key, aliases: aliases);
  return asJsonList(raw);
}

/// Reads a list of non-empty trimmed strings from [map].
List<String> readStringList(
  Map<String, dynamic> map,
  String key, {
  List<String> aliases = const <String>[],
}) {
  final rawList = readList(map, key, aliases: aliases);
  return rawList
      .map((item) => item?.toString().trim() ?? '')
      .where((text) => text.isNotEmpty)
      .toList(growable: false);
}

/// Reads synopsis paragraphs supporting `paragraphs` and `paragraphList`.
List<String> readParagraphs(Map<String, dynamic> synopsisMap) {
  return readStringList(
    synopsisMap,
    'paragraphs',
    aliases: const <String>['paragraphList'],
  );
}

/// Reads quality groups supporting `qualities` and `qualityList`.
List<dynamic> readQualities(Map<String, dynamic> containerMap) {
  return readList(
    containerMap,
    'qualities',
    aliases: const <String>['qualityList'],
  );
}

/// Reads download mirror URLs supporting `urls` and `urlList`.
List<dynamic> readUrls(Map<String, dynamic> qualityMap) {
  return readList(
    qualityMap,
    'urls',
    aliases: const <String>['urlList'],
  );
}

/// Extracts a server/embed URL supporting both top-level `url` and `details.url`.
String? extractNestedUrl(Map<String, dynamic> map) {
  final direct = readNullableString(map, 'url');
  if (direct != null) {
    return direct;
  }
  final details = readNullableMap(map, 'details');
  if (details != null) {
    return readNullableString(details, 'url');
  }
  return null;
}
