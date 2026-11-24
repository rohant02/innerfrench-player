import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

import '../models/episode.dart';

class FeedService {
  static const String feedUrl = 'https://podcast.innerfrench.com/feed.xml';

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );

  Future<File> _cacheFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}${Platform.pathSeparator}innerfrench_feed_cache.xml');
  }

  /// Loads episodes from network and caches XML locally; falls back to cached XML when offline.
  Future<({List<Episode> episodes, bool fromCache})> loadEpisodes({
    bool preferNetwork = true,
  }) async {
    final cache = await _cacheFile();

    if (preferNetwork) {
      try {
        final response = await _dio.get<String>(
          feedUrl,
          options: Options(responseType: ResponseType.plain),
        );
        final xml = response.data ?? '';
        if (xml.isNotEmpty) {
          await cache.writeAsString(xml);
          return (episodes: parseEpisodesXml(xml), fromCache: false);
        }
      } catch (_) {
        // Fall back to local cache when offline or unreachable
      }
    }

    if (await cache.exists()) {
      final cachedXml = await cache.readAsString();
      if (cachedXml.isNotEmpty) {
        return (episodes: parseEpisodesXml(cachedXml), fromCache: true);
      }
    }

    // Last attempt if preferNetwork was false and cache didn't exist
    final response = await _dio.get<String>(
      feedUrl,
      options: Options(responseType: ResponseType.plain),
    );
    final xml = response.data ?? '';
    await cache.writeAsString(xml);
    return (episodes: parseEpisodesXml(xml), fromCache: false);
  }
}
