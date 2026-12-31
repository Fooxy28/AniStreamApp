import 'dart:io';

import 'package:anistream_app/core/storage/download_store.dart';
import 'package:anistream_app/core/storage/local_library_store.dart';
import 'package:anistream_app/core/utils/anime_text_utils.dart';
import 'package:anistream_app/data/models/anime_models.dart';
import 'package:anistream_app/data/providers/app_providers.dart';
import 'package:anistream_app/data/providers/download_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('anime_text_utils new helpers', () {
    test('detectContentType identifies Donghua vs Anime', () {
      expect(detectContentType(type: 'Donghua'), AnimeContentType.donghua);
      expect(
        detectContentType(type: 'ONA', genres: const ['Action', 'Chinese']),
        AnimeContentType.donghua,
      );
      expect(
        detectContentType(type: 'TV', genres: const ['Action', 'Fantasy']),
        AnimeContentType.anime,
      );
    });

    test('parseReleaseYear and parseReleaseSeason handle Indonesian/English dates', () {
      expect(parseReleaseYear('03 Oktober 2017'), 2017);
      expect(parseReleaseYear('Apr 19, 2023'), 2023);
      expect(parseReleaseSeason('03 Oktober 2017'), 'Fall');
      expect(parseReleaseSeason('05 Februari 2026'), 'Winter');
      expect(parseReleaseSeason('Apr 19, 2023'), 'Spring');
      expect(parseReleaseSeason('15 Juli 2025'), 'Summer');
    });

    test('indonesianDayLabel formats today, yesterday, and earlier days', () {
      final tuesday = DateTime(2026, 12, 29, 10, 0); // Tuesday
      expect(indonesianDayLabel(tuesday, now: tuesday), 'Hari Ini (Selasa)');
      expect(
        indonesianDayLabel(DateTime(2026, 12, 28, 8, 0), now: tuesday),
        'Kemarin (Senin)',
      );
      expect(
        indonesianDayLabel(DateTime(2026, 12, 26, 8, 0), now: tuesday),
        'Sabtu, 26 Des',
      );
    });

    test('formatBytes renders readable sizes', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(512), '512 B');
      expect(formatBytes(2048), '2 KB');
      expect(formatBytes(5 * 1024 * 1024), '5.0 MB');
    });
  });

  group('EpisodeSkipTimes parsing', () {
    test('parses OP and ED windows and rejects invalid ranges', () {
      final parsed = EpisodeSkipTimes.fromJson(<String, dynamic>{
        'op': <String, dynamic>{'start': 10, 'end': 95},
        'ed': <String, dynamic>{'start': 1320, 'end': 1410},
      });
      expect(parsed.hasAny, isTrue);
      expect(parsed.op!.contains(50), isTrue);
      expect(parsed.op!.contains(100), isFalse);
      expect(parsed.ed!.contains(1350), isTrue);

      final empty = EpisodeSkipTimes.fromJson(<String, dynamic>{'op': null});
      expect(empty.hasAny, isFalse);
    });
  });

  group('EpisodeProgress & AppSettings persistence', () {
    test('tracks 50% progress and marks watched at outro or >=85%', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final store = LocalLibraryStore(prefs);

      final half = await store.saveEpisodeProgress(
        EpisodeProgress(
          episodeId: 'ep-1',
          animeId: 'naruto',
          positionMs: 600000,
          durationMs: 1200000,
          updatedAt: DateTime(2026, 12, 29),
        ),
      );
      expect(half['ep-1']!.progressFraction, closeTo(0.5, 0.001));
      expect(half['ep-1']!.isWatched, isFalse);

      final outro = await store.saveEpisodeProgress(
        EpisodeProgress(
          episodeId: 'ep-1',
          animeId: 'naruto',
          positionMs: 1050000,
          durationMs: 1200000,
          watched: true,
          updatedAt: DateTime(2026, 12, 29, 0, 5),
        ),
      );
      expect(outro['ep-1']!.isWatched, isTrue);
    });

    test('persists AppSettings roundtrip', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final store = LocalLibraryStore(prefs);

      const custom = AppSettings(
        autoSkipIntro: true,
        autoSkipOutro: true,
        doubleTapSeekSeconds: 15,
        defaultStreamResolution: '1080p',
        defaultDownloadResolution: '480p',
        downloadWifiOnly: true,
      );
      await store.saveSettings(custom);
      expect(store.getSettings(), custom);
    });
  });

  group('DownloadStore & DownloadsState grouping', () {
    test('groups only completed episodes per anime and filters Anime/Donghua', () {
      final now = DateTime(2026, 12, 29);
      final state = DownloadsState(
        items: [
          DownloadedEpisode(
            episodeId: 'ep-3',
            animeId: 'anime-a',
            animeTitle: 'Anime A',
            animePoster: '',
            contentType: 'anime',
            episodeLabel: 'Episode 3',
            episodeNumber: 3,
            resolution: '720p',
            localFilePath: '/tmp/a/3.mp4',
            status: DownloadStatus.completed,
            receivedBytes: 1000,
            totalBytes: 1000,
            createdAt: now,
            completedAt: now,
          ),
          DownloadedEpisode(
            episodeId: 'ep-4',
            animeId: 'anime-b',
            animeTitle: 'Anime B',
            animePoster: '',
            contentType: 'anime',
            episodeLabel: 'Episode 4',
            resolution: '720p',
            localFilePath: '/tmp/b/4.mp4',
            status: DownloadStatus.downloading,
            receivedBytes: 200,
            totalBytes: 1000,
            createdAt: now,
          ),
          DownloadedEpisode(
            episodeId: 'dg-1',
            animeId: 'donghua-x',
            animeTitle: 'Donghua X',
            animePoster: '',
            contentType: 'donghua',
            episodeLabel: 'Episode 1',
            episodeNumber: 1,
            resolution: '720p',
            localFilePath: '/tmp/x/1.mp4',
            status: DownloadStatus.completed,
            receivedBytes: 2000,
            totalBytes: 2000,
            createdAt: now,
            completedAt: now,
          ),
        ],
      );

      expect(state.completedAnimeGroups().length, 2);
      expect(state.completedAnimeGroups(contentTypeFilter: 'anime').single.animeId, 'anime-a');
      expect(state.completedAnimeGroups(contentTypeFilter: 'donghua').single.animeId, 'donghua-x');
      expect(state.completedEpisodesForAnime('anime-a').single.episodeId, 'ep-3');
      expect(state.activeOrFailedItems.single.episodeId, 'ep-4');
    });

    test('loadAll preserves active status only when preserveActiveStatus is true', () async {
      final now = DateTime(2026, 12, 31);
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final store = DownloadStore(prefs);
      await store.saveAll([
        DownloadedEpisode(
          episodeId: 'ep-q',
          animeId: 'a1',
          animeTitle: 'Anime Q',
          animePoster: '',
          episodeLabel: 'Episode 1',
          resolution: '720p',
          localFilePath: '/nonexistent/ep-q.mp4',
          status: DownloadStatus.queued,
          createdAt: now,
        ),
        DownloadedEpisode(
          episodeId: 'ep-d',
          animeId: 'a1',
          animeTitle: 'Anime D',
          animePoster: '',
          episodeLabel: 'Episode 2',
          resolution: '720p',
          localFilePath: '/nonexistent/ep-d.mp4',
          status: DownloadStatus.downloading,
          receivedBytes: 500,
          totalBytes: 2000,
          createdAt: now,
        ),
      ]);

      final defaultLoaded = store.loadAll();
      expect(
        defaultLoaded.every((e) => e.status == DownloadStatus.failed),
        isTrue,
      );

      final preserved = store.loadAll(preserveActiveStatus: true);
      expect(
        preserved.firstWhere((e) => e.episodeId == 'ep-q').status,
        DownloadStatus.queued,
      );
      expect(
        preserved.firstWhere((e) => e.episodeId == 'ep-d').status,
        DownloadStatus.downloading,
      );
    });

    test('DownloadsNotifier promotes persisted downloading episode when completed file exists', () async {
      final tempDir = await Directory.systemTemp.createTemp('anistream_dl_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
      final completedFile = File('${tempDir.path}${Platform.pathSeparator}ep-1.mp4');
      await completedFile.writeAsBytes(List<int>.filled(2048, 1));

      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final store = DownloadStore(prefs);
      await store.saveAll([
        DownloadedEpisode(
          episodeId: 'ep-1',
          animeId: 'a1',
          animeTitle: 'Anime 1',
          animePoster: '',
          episodeLabel: 'Episode 1',
          resolution: '720p',
          localFilePath: completedFile.path,
          status: DownloadStatus.downloading,
          receivedBytes: 100,
          totalBytes: 2048,
          createdAt: DateTime(2026, 12, 31),
        ),
      ]);

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );
      addTearDown(container.dispose);

      final dlState = container.read(downloadsProvider);
      final ep = dlState.byEpisodeId['ep-1']!;
      expect(ep.status, DownloadStatus.completed);
      expect(ep.receivedBytes, 2048);
      expect(ep.totalBytes, 2048);
    });
  });
}
