// ignore_for_file: avoid_print
import 'dart:convert';

import 'package:anistream_app/core/network/animeverse_client.dart';

Future<void> main() async {
  final client = AnimeVerseClient();
  final ongoing = await client.getData('/api/v1/series/ongoing');
  final list = (ongoing as List).cast<Map<String, dynamic>>();
  print('ongoing=${list.length} first=${list.first['judul']}');

  final detail = await client.getData('/api/v1/series/black-clover');
  final detailMap = detail as Map<String, dynamic>;
  print('series=${detailMap['judul']} episodes=${(detailMap['episodes'] as List).length}');

  final ep = await client.getData('/api/v1/episodes/148630');
  final epMap = ep as Map<String, dynamic>;
  final stream = (epMap['stream'] as List).cast<Map<String, dynamic>>();
  print('stream groups=${stream.length}');
  for (final group in stream) {
    final videos = (group['video_data'] as List).cast<Map<String, dynamic>>();
    for (final v in videos) {
      print('  ${group['reso']} provide=${v['provide']} ${v['data']}');
    }
  }
  print(jsonEncode({'ok': true}));
}
