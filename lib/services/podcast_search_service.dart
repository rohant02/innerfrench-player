import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:xml/xml.dart';

import '../models/episode.dart';

class PodcastSearchResult {
  final String title;
  final String artist;
  final String feedUrl;
  final String artworkUrl;
  final String? genre;
  final int? episodeCount;
  final String? websiteUrl;

  const PodcastSearchResult({
    required this.title,
    required this.artist,
    required this.feedUrl,
    required this.artworkUrl,
    this.genre,
    this.episodeCount,
    this.websiteUrl,
  });

  PodcastSource toPodcastSource() => PodcastSource.custom(
        name: title,
        feedUrl: feedUrl,
        subtitle: artist,
        artist: artist,
        artworkUrl: artworkUrl,
        websiteUrl: websiteUrl ?? '',
      );
}

class RssFeedPreview {
  final PodcastSource source;
  final int episodeCount;

  const RssFeedPreview({
    required this.source,
    required this.episodeCount,
  });
}

class PodcastSearchService {
  static const String appleSearchEndpoint = 'https://itunes.apple.com/search';

  final Dio _dio;

  PodcastSearchService({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 25),
              ),
            );

  /// Queries the public Apple Podcasts Search API and returns shows with valid RSS feed URLs.
  Future<List<PodcastSearchResult>> searchApplePodcasts(
    String query, {
    int limit = 20,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    final response = await _dio.get<dynamic>(
      appleSearchEndpoint,
      queryParameters: {
        'media': 'podcast',
        'entity': 'podcast',
        'term': trimmed,
        'limit': limit,
      },
      options: Options(responseType: ResponseType.plain),
    );

    return parseAppleSearchResponse(response.data);
  }

  /// Parses raw JSON (String or decoded Map) from the Apple Podcasts Search API.
  static List<PodcastSearchResult> parseAppleSearchResponse(dynamic raw) {
    final dynamic decoded = raw is String ? jsonDecode(raw) : raw;
    if (decoded is! Map<String, dynamic>) return const [];
    final results = decoded['results'];
    if (results is! List) return const [];

    final out = <PodcastSearchResult>[];
    final seenFeeds = <String>{};

    for (final entry in results) {
      if (entry is! Map) continue;
      final feedUrl = (entry['feedUrl'] as String? ?? '').trim();
      final uri = Uri.tryParse(feedUrl);
      if (uri == null ||
          (uri.scheme != 'http' && uri.scheme != 'https') ||
          uri.host.isEmpty) {
        continue;
      }
      final norm = normalizeFeedUrl(feedUrl);
      if (!seenFeeds.add(norm)) continue;

      final title = (entry['collectionName'] as String? ??
              entry['trackName'] as String? ??
              '')
          .trim();
      if (title.isEmpty) continue;

      final artist = (entry['artistName'] as String? ?? '').trim();
      final artwork = (entry['artworkUrl600'] as String? ??
              entry['artworkUrl100'] as String? ??
              entry['artworkUrl60'] as String? ??
              '')
          .trim();
      final genre = (entry['primaryGenreName'] as String?)?.trim();
      final trackCount = entry['trackCount'];
      final episodeCount = trackCount is int
          ? trackCount
          : int.tryParse(trackCount?.toString() ?? '');
      final collectionViewUrl = (entry['collectionViewUrl'] as String?)?.trim();

      out.add(
        PodcastSearchResult(
          title: title,
          artist: artist.isNotEmpty ? artist : title,
          feedUrl: feedUrl,
          artworkUrl: artwork,
          genre: (genre != null && genre.isNotEmpty) ? genre : null,
          episodeCount: episodeCount,
          websiteUrl: collectionViewUrl,
        ),
      );
    }

    return out;
  }

  /// Fetches and validates a direct RSS 2.0 feed URL, returning channel metadata & episode count.
  Future<RssFeedPreview> inspectRssFeed(String rawUrl) async {
    final normalized = _normalizeInputUrl(rawUrl);
    final response = await _dio.get<String>(
      normalized,
      options: Options(responseType: ResponseType.plain),
    );
    final xml = response.data ?? '';
    if (xml.trim().isEmpty) {
      throw const FormatException('Feed returned an empty response.');
    }
    return parseRssChannelMetadata(xml, normalized);
  }

  static String _normalizeInputUrl(String rawUrl) {
    var url = rawUrl.trim();
    if (url.isEmpty) {
      throw const FormatException('Please enter an RSS feed URL.');
    }
    if (!url.contains('://')) {
      url = 'https://$url';
    }
    final uri = Uri.tryParse(url);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw const FormatException('Please enter a valid http(s) RSS feed URL.');
    }
    return uri.toString();
  }

  /// Parses RSS channel metadata and verifies that at least one playable audio episode exists.
  static RssFeedPreview parseRssChannelMetadata(
    String xmlContent,
    String feedUrl,
  ) {
    final XmlDocument document;
    try {
      document = XmlDocument.parse(xmlContent);
    } on XmlException catch (e) {
      throw FormatException('Not a valid RSS XML feed: ${e.message}');
    }

    final channel = document.findAllElements('channel').firstOrNull;
    if (channel == null) {
      throw const FormatException('XML does not contain an RSS <channel> element.');
    }

    final title = _firstChildText(channel, 'title') ??
        Uri.tryParse(feedUrl)?.host ??
        'Custom Podcast';
    final author = _findElementByLocalName(channel, 'author')?.innerText.trim();
    final subtitleRaw =
        _findElementByLocalName(channel, 'subtitle')?.innerText.trim() ??
            _firstChildText(channel, 'description') ??
            '';
    final cleanSubtitle = _stripHtml(subtitleRaw);
    final websiteUrl = _firstChildText(channel, 'link') ?? '';

    final artworkUrl = _findElementByLocalName(channel, 'image')
            ?.getAttribute('href')
            ?.trim() ??
        channel
            .findElements('image')
            .firstOrNull
            ?.findElements('url')
            .firstOrNull
            ?.innerText
            .trim() ??
        '';

    final source = PodcastSource.custom(
      name: title,
      feedUrl: feedUrl,
      subtitle: cleanSubtitle.isNotEmpty
          ? (cleanSubtitle.length > 90
              ? '${cleanSubtitle.substring(0, 87)}...'
              : cleanSubtitle)
          : (author ?? title),
      artist: (author != null && author.isNotEmpty) ? author : title,
      artworkUrl: artworkUrl,
      websiteUrl: websiteUrl,
    );

    final episodes = parseEpisodesXml(xmlContent, source: source);
    if (episodes.isEmpty) {
      throw const FormatException(
        'This RSS feed does not contain any playable audio episodes.',
      );
    }

    return RssFeedPreview(source: source, episodeCount: episodes.length);
  }

  static String? _firstChildText(XmlElement parent, String name) {
    final text = parent.findElements(name).firstOrNull?.innerText.trim();
    return (text != null && text.isNotEmpty) ? text : null;
  }

  static XmlElement? _findElementByLocalName(XmlElement parent, String localName) {
    for (final child in parent.childElements) {
      if (child.name.local == localName) {
        return child;
      }
    }
    return null;
  }

  static String _stripHtml(String raw) {
    return raw
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
