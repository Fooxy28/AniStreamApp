import 'dart:convert';
import 'dart:typed_data';

import 'package:anistream_app/core/network/api_exception.dart';
import 'package:anistream_app/core/network/dio_client.dart';
import 'package:anistream_app/core/network/memory_ttl_cache.dart';
import 'package:anistream_app/core/storage/local_library_store.dart';
import 'package:anistream_app/data/providers/app_providers.dart';
import 'package:anistream_app/data/repositories/anime_repository.dart';
import 'package:anistream_app/data/repositories/season_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef _MockHandler = ResponseBody Function(RequestOptions options);

class _FakeHttpClientAdapter implements HttpClientAdapter {
  _FakeHttpClientAdapter(this.handler);

  final _MockHandler handler;
  int requestCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestCount++;
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(Object body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: const <String, List<String>>{
      Headers.contentTypeHeader: <String>[Headers.jsonContentType],
    },
  );
}

void main() {
  group('AnimeRepository', () {
    late Dio otakudesuDio;
    late _FakeHttpClientAdapter adapter;
    late MemoryTtlCache cache;
    late AnimeRepository repository;

    void setupMock(_MockHandler handler) {
      otakudesuDio = Dio(BaseOptions(baseUrl: kOtakudesuBaseUrl));
      adapter = _FakeHttpClientAdapter(handler);
      otakudesuDio.httpClientAdapter = adapter;
      cache = MemoryTtlCache();
      repository = AnimeRepository(
        dioClient: DioClient(otakudesuDio: otakudesuDio),
        cache: cache,
      );
    }

    test('getHome parses mixed episodes types and caches for 5 minutes', () async {
      setupMock((options) {
        expect(options.path, '/home');
        return _jsonResponse(<String, dynamic>{
          'status': 'success',
          'ok': true,
          'data': <String, dynamic>{
            'ongoing': <String, dynamic>{
              'animeList': <Map<String, dynamic>>[
                <String, dynamic>{
                  'title': 'Ongoing A',
                  'poster': 'https://img.test/a.jpg',
                  'episodes': 10,
                  'releaseDay': 'Jumat',
                  'latestReleaseDate': '11 Des',
                  'animeId': 'ongoing-a',
                },
              ],
            },
            'completed': <String, dynamic>{
              'animeList': <Map<String, dynamic>>[
                <String, dynamic>{
                  'title': 'Completed B',
                  'poster': 'https://img.test/b.jpg',
                  'episodes': '24',
                  'score': '8.10',
                  'lastReleaseDate': '04 Des',
                  'animeId': 'completed-b',
                },
              ],
            },
          },
        });
      });

      final first = await repository.getHome();
      final second = await repository.getHome();
      expect(adapter.requestCount, 1);
      expect(first.ongoing.single.episodes, '10');
      expect(second.completed.single.episodes, '24');
      expect(second.completed.single.score, '8.10');

      await repository.getHome(forceRefresh: true);
      expect(adapter.requestCount, 2);
    });

    test('searchAnime filters out [batch] and -batch entries', () async {
      setupMock((options) {
        return _jsonResponse(<String, dynamic>{
          'status': 'success',
          'data': <String, dynamic>{
            'animeList': <Map<String, dynamic>>[
              <String, dynamic>{
                'title': 'One Piece Subtitle Indonesia',
                'poster': 'https://img.test/op.jpg',
                'status': 'Ongoing',
                'score': '8.54',
                'animeId': '1piece-sub-indo',
                'genreList': <Map<String, dynamic>>[
                  <String, dynamic>{'title': 'Action', 'genreId': 'action'},
                ],
              },
              <String, dynamic>{
                'title': 'One Piece [Batch] Sub Indo',
                'poster': 'https://img.test/op-b.jpg',
                'animeId': '1piece-sub-indo-2',
              },
              <String, dynamic>{
                'title': 'One Piece Movie',
                'poster': 'https://img.test/op-m.jpg',
                'animeId': '1piece-movie-batch',
              },
            ],
          },
        });
      });

      final results = await repository.searchAnime('one piece');
      expect(results, hasLength(1));
      expect(results.single.animeId, '1piece-sub-indo');
      expect(results.single.genres.single.genreId, 'action');
    });

    test('getAnimeDetail and getEpisodeDetail handle alias keys defensively', () async {
      setupMock((options) {
        if (options.path.startsWith('/anime/')) {
          return _jsonResponse(<String, dynamic>{
            'status': 'success',
            'data': <String, dynamic>{
              'title': 'Frieren',
              'poster': 'https://img.test/frieren.jpg',
              'episodes': null,
              'synopsis': <String, dynamic>{
                'paragraphList': <String>['Para 1', 'Para 2'],
              },
              'episodeList': <Map<String, dynamic>>[
                <String, dynamic>{
                  'title': 'Frieren Episode 28 Subtitle Indonesia',
                  'episodeId': 'frieren-episode-28-sub-indo',
                },
              ],
            },
          });
        }
        return _jsonResponse(<String, dynamic>{
          'status': 'success',
          'data': <String, dynamic>{
            'title': 'Frieren Episode 28 Subtitle Indonesia',
            'animeId': 'frieren-sub-indo',
            'defaultStreamingUrl': 'https://embed.test/default',
            'hasPrevEpisode': true,
            'prevEpisode': <String, dynamic>{
              'title': 'Prev',
              'episodeId': 'frieren-episode-27-sub-indo',
            },
            'hasNextEpisode': false,
            'nextEpisode': null,
            'server': <String, dynamic>{
              'qualityList': <Map<String, dynamic>>[
                <String, dynamic>{
                  'title': '720p',
                  'serverList': <Map<String, dynamic>>[
                    <String, dynamic>{'title': 'filedon', 'serverId': 'srv-1'},
                  ],
                },
              ],
            },
            'downloadUrl': <String, dynamic>{
              'qualityList': <Map<String, dynamic>>[
                <String, dynamic>{
                  'title': 'Mp4_720p',
                  'size': '120 MB',
                  'urlList': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'title': 'GoFile',
                      'url': 'https://gofile.test/1',
                    },
                  ],
                },
              ],
            },
          },
        });
      });

      final detail = await repository.getAnimeDetail('frieren-sub-indo');
      expect(detail.episodes, isNull);
      expect(detail.synopsisParagraphs, <String>['Para 1', 'Para 2']);
      expect(detail.episodeList.single.normalizedLabel, 'Episode 28');

      final episode = await repository.getEpisodeDetail('frieren-episode-28-sub-indo');
      expect(episode.serverQualities.single.title, '720p');
      expect(episode.downloadQualities.single.urls.single.title, 'GoFile');
      expect(episode.hasPrevEpisode, isTrue);
      expect(episode.prevEpisode?.episodeId, 'frieren-episode-27-sub-indo');
    });

    test('getServerUrl supports details.url and is NEVER cached', () async {
      var call = 0;
      setupMock((options) {
        call++;
        if (call == 1) {
          return _jsonResponse(<String, dynamic>{
            'status': 'success',
            'data': <String, dynamic>{
              'details': <String, dynamic>{'url': 'https://mirror.test/token-1'},
            },
          });
        }
        return _jsonResponse(<String, dynamic>{
          'status': 'success',
          'data': <String, dynamic>{'url': 'https://mirror.test/token-2'},
        });
      });

      final first = await repository.getServerUrl('srv-1');
      final second = await repository.getServerUrl('srv-1');
      expect(first, 'https://mirror.test/token-1');
      expect(second, 'https://mirror.test/token-2');
      expect(adapter.requestCount, 2);
    });

    test('maps HTTP 429 to AppApiException with isRateLimited=true', () async {
      setupMock((options) => _jsonResponse(<String, dynamic>{'error': 'limit'}, statusCode: 429));

      expect(
        () => repository.getSchedule(),
        throwsA(
          isA<AppApiException>()
              .having((e) => e.isRateLimited, 'isRateLimited', isTrue)
              .having((e) => e.statusCode, 'statusCode', 429),
        ),
      );
    });
  });

  group('SeasonRepository', () {
    test('parses AniList response, converts score, and caches for 10 minutes', () async {
      final anilistDio = Dio(BaseOptions(baseUrl: kAnilistBaseUrl));
      final adapter = _FakeHttpClientAdapter((options) {
        return _jsonResponse(<String, dynamic>{
          'data': <String, dynamic>{
            'Page': <String, dynamic>{
              'pageInfo': <String, dynamic>{
                'currentPage': 1,
                'lastPage': 4,
                'hasNextPage': true,
              },
              'media': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 195539,
                  'title': <String, dynamic>{
                    'romaji': 'Cyberpunk: Edgerunners 2',
                    'english': null,
                  },
                  'coverImage': <String, dynamic>{
                    'large': 'https://anilist.test/cover.png',
                  },
                  'averageScore': 82,
                  'episodes': 10,
                  'format': 'ONA',
                },
              ],
            },
          },
        });
      });
      anilistDio.httpClientAdapter = adapter;

      final repo = SeasonRepository(
        dioClient: DioClient(anilistDio: anilistDio),
        cache: MemoryTtlCache(),
      );

      final page1 = await repo.getSeasonAnime(season: 'FALL', year: 2026);
      final cachedPage1 = await repo.getSeasonAnime(season: 'fall', year: 2026);
      expect(adapter.requestCount, 1);
      expect(page1.hasNextPage, isTrue);
      expect(cachedPage1.items.single.formattedScore, '8.2');
      expect(cachedPage1.items.single.displayTitle, 'Cyberpunk: Edgerunners 2');
    });
  });

  group('Riverpod library providers', () {
    test('bookmarksProvider and watchHistoryProvider update reactively', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();

      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(bookmarksProvider), isEmpty);
      expect(container.read(watchHistoryProvider), isEmpty);

      final added = await container.read(bookmarksProvider.notifier).toggle(
            SavedBookmark(
              animeId: 'frieren',
              title: 'Frieren',
              poster: 'https://img.test/f.jpg',
              savedAt: DateTime(2026, 12, 11),
            ),
          );
      expect(added, isTrue);
      expect(container.read(bookmarksProvider), hasLength(1));

      await container.read(watchHistoryProvider.notifier).record(
            WatchHistoryItem(
              episodeId: 'frieren-ep-1',
              episodeTitle: 'Episode 1',
              animeId: 'frieren',
              animeTitle: 'Frieren',
              poster: 'https://img.test/f.jpg',
              watchedAt: DateTime(2026, 12, 11),
            ),
          );
      expect(container.read(watchHistoryProvider), hasLength(1));

      await container.read(watchHistoryProvider.notifier).clearAll();
      expect(container.read(watchHistoryProvider), isEmpty);
    });
  });
}
