import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

import '../models/episode.dart';

class FeedService {
  static String get feedUrl => PodcastSource.innerFrench.feedUrl;

  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );

  Future<File> _cacheFile(PodcastSource source) async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}${Platform.pathSeparator}${source.cacheFileName}');
  }

  /// Loads episodes for [source] from network and caches XML locally; falls back to cached XML when offline.
  Future<({List<Episode> episodes, bool fromCache})> loadEpisodes({
    PodcastSource source = PodcastSource.innerFrench,
    bool preferNetwork = true,
  }) async {
    final cache = await _cacheFile(source);

    if (preferNetwork) {
      try {
        final response = await _dio.get<String>(
          source.feedUrl,
          options: Options(responseType: ResponseType.plain),
        );
        final xml = response.data ?? '';
        if (xml.isNotEmpty) {
          await cache.writeAsString(xml);
          return (
            episodes: parseEpisodesXml(xml, source: source),
            fromCache: false,
          );
        }
      } catch (_) {
        // Fall back to local cache when offline or unreachable
      }
    }

    if (await cache.exists()) {
      final cachedXml = await cache.readAsString();
      if (cachedXml.isNotEmpty) {
        return (
          episodes: parseEpisodesXml(cachedXml, source: source),
          fromCache: true,
        );
      }
    }

    // Last attempt if preferNetwork was false and cache didn't exist
    final response = await _dio.get<String>(
      source.feedUrl,
      options: Options(responseType: ResponseType.plain),
    );
    final xml = response.data ?? '';
    await cache.writeAsString(xml);
    return (
      episodes: parseEpisodesXml(xml, source: source),
      fromCache: false,
    );
  }
}
