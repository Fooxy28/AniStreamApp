import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../utils/anime_text_utils.dart';
import '../utils/defensive_json.dart';

/// SharedPreferences key for in-app downloaded episode metadata.
const String kDownloadsStorageKey = 'anistream_downloads_v1';

enum DownloadStatus { queued, downloading, completed, failed }

/// Metadata for an episode downloaded into private app storage (not Gallery).
class DownloadedEpisode {
  const DownloadedEpisode({
    required this.episodeId,
    required this.animeId,
    required this.animeTitle,
    required this.animePoster,
    this.contentType = 'anime',
    required this.episodeLabel,
    this.episodeNumber,
    required this.resolution,
    required this.localFilePath,
    required this.status,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.errorMessage,
    required this.createdAt,
    this.completedAt,
  });

  final String episodeId;
  final String animeId;
  final String animeTitle;
  final String animePoster;
  final String contentType;
  final String episodeLabel;
  final double? episodeNumber;
  final String resolution;
  final String localFilePath;
  final DownloadStatus status;
  final int receivedBytes;
  final int totalBytes;
  final String? errorMessage;
  final DateTime createdAt;
  final DateTime? completedAt;

  bool get isDonghua => contentType.toLowerCase().contains('donghua');
  bool get isCompleted => status == DownloadStatus.completed;
  bool get isActive =>
      status == DownloadStatus.queued || status == DownloadStatus.downloading;

  double get progress {
    if (status == DownloadStatus.completed) return 1.0;
    if (totalBytes <= 0) return 0.0;
    return (receivedBytes / totalBytes).clamp(0.0, 1.0);
  }

  int get sizeBytes => totalBytes > 0 ? totalBytes : receivedBytes;

  factory DownloadedEpisode.fromJson(
    Map<String, dynamic> json, {
    bool preserveActiveStatus = false,
  }) {
    final statusName = readString(json, 'status', fallback: 'failed');
    var status = DownloadStatus.values.firstWhere(
      (s) => s.name == statusName,
      orElse: () => DownloadStatus.failed,
    );
    // Any download interrupted by app kill becomes failed so user can retry cleanly.
    if (!preserveActiveStatus &&
        (status == DownloadStatus.queued ||
            status == DownloadStatus.downloading)) {
      status = DownloadStatus.failed;
    }

    final rawCreated = readNullableString(json, 'createdAt');
    final rawCompleted = readNullableString(json, 'completedAt');
    final rawEpNum = json['episodeNumber'];
    double? epNum;
    if (rawEpNum is num) {
      epNum = rawEpNum.toDouble();
    } else if (rawEpNum is String) {
      epNum = double.tryParse(rawEpNum);
    }

    return DownloadedEpisode(
      episodeId: readString(json, 'episodeId'),
      animeId: readString(json, 'animeId'),
      animeTitle: readString(json, 'animeTitle'),
      animePoster: readString(json, 'animePoster'),
      contentType: normalizeContentTypeKey(
        readNullableString(json, 'contentType'),
      ),
      episodeLabel: readString(json, 'episodeLabel'),
      episodeNumber: epNum,
      resolution: readString(json, 'resolution', fallback: '720p'),
      localFilePath: readString(json, 'localFilePath'),
      status: status,
      receivedBytes: readInt(json, 'receivedBytes'),
      totalBytes: readInt(json, 'totalBytes'),
      errorMessage: status == DownloadStatus.failed
          ? (readNullableString(json, 'errorMessage') ??
              'Unduhan terhenti. Ketuk coba lagi.')
          : null,
      createdAt: rawCreated != null
          ? (DateTime.tryParse(rawCreated) ??
              DateTime.fromMillisecondsSinceEpoch(0))
          : DateTime.fromMillisecondsSinceEpoch(0),
      completedAt:
          rawCompleted != null ? DateTime.tryParse(rawCompleted) : null,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'episodeId': episodeId,
        'animeId': animeId,
        'animeTitle': animeTitle,
        'animePoster': animePoster,
        'contentType': contentType,
        'episodeLabel': episodeLabel,
        'episodeNumber': episodeNumber,
        'resolution': resolution,
        'localFilePath': localFilePath,
        'status': status.name,
        'receivedBytes': receivedBytes,
        'totalBytes': totalBytes,
        'errorMessage': errorMessage,
        'createdAt': createdAt.toIso8601String(),
        'completedAt': completedAt?.toIso8601String(),
      };

  DownloadedEpisode copyWith({
    String? resolution,
    String? localFilePath,
    DownloadStatus? status,
    int? receivedBytes,
    int? totalBytes,
    String? errorMessage,
    bool clearError = false,
    DateTime? completedAt,
  }) {
    return DownloadedEpisode(
      episodeId: episodeId,
      animeId: animeId,
      animeTitle: animeTitle,
      animePoster: animePoster,
      contentType: contentType,
      episodeLabel: episodeLabel,
      episodeNumber: episodeNumber,
      resolution: resolution ?? this.resolution,
      localFilePath: localFilePath ?? this.localFilePath,
      status: status ?? this.status,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      createdAt: createdAt,
      completedAt: completedAt ?? this.completedAt,
    );
  }
}

/// Summary group for one anime that has at least one completed download.
class DownloadedAnimeGroup {
  const DownloadedAnimeGroup({
    required this.animeId,
    required this.animeTitle,
    required this.animePoster,
    required this.contentType,
    required this.episodes,
    required this.totalBytes,
  });

  final String animeId;
  final String animeTitle;
  final String animePoster;
  final String contentType;
  final List<DownloadedEpisode> episodes;
  final int totalBytes;

  bool get isDonghua => contentType.toLowerCase().contains('donghua');
}

/// `SharedPreferences` persistence layer for [DownloadedEpisode] records.
class DownloadStore {
  DownloadStore(this._prefs);

  final SharedPreferences _prefs;

  List<DownloadedEpisode> loadAll({bool preserveActiveStatus = false}) {
    final raw = _prefs.getString(kDownloadsStorageKey);
    if (raw == null || raw.isEmpty) {
      return const <DownloadedEpisode>[];
    }
    try {
      final decoded = jsonDecode(raw);
      return asJsonList(decoded)
          .map(
            (e) => DownloadedEpisode.fromJson(
              asJsonMap(e),
              preserveActiveStatus: preserveActiveStatus,
            ),
          )
          .where((e) => e.episodeId.isNotEmpty)
          .toList(growable: false);
    } on FormatException {
      return const <DownloadedEpisode>[];
    }
  }

  Future<void> saveAll(List<DownloadedEpisode> items) async {
    final encoded = jsonEncode(items.map((e) => e.toJson()).toList());
    await _prefs.setString(kDownloadsStorageKey, encoded);
  }
}
