const String kInnerFrenchArtwork =
    'https://pbcdn1.podbean.com/imglogo/image-logo/1733647/220119_podcast_Cover_copie_aieuzu.jpg';

const String kLiminalFrenchArtwork =
    'https://assets.pippa.io/shows/6596d8903a2c300016c9c8f5/1764259079239-e96c4f0d-f999-4105-bf01-bce1bc3ff465.jpeg';

/// Deterministic 32-bit FNV-1a hash encoded as unsigned hex so custom podcast
/// and episode IDs stay stable across Dart VM restarts.
String stableHashHex(String input) {
  var hash = 0x811c9dc5;
  for (final unit in input.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}

String normalizeFeedUrl(String url) {
  final trimmed = url.trim().toLowerCase();
  if (trimmed.endsWith('/')) {
    return trimmed.substring(0, trimmed.length - 1);
  }
  return trimmed;
}

class PodcastSource {
  final String id;
  final String name;
  final String subtitle;
  final String artist;
  final String album;
  final String feedUrl;
  final String cacheFileName;
  final String defaultArtworkUrl;
  final String websiteUrl;
  final String websiteDomain;
  final bool isBuiltIn;

  const PodcastSource({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.artist,
    required this.album,
    required this.feedUrl,
    required this.cacheFileName,
    required this.defaultArtworkUrl,
    required this.websiteUrl,
    required this.websiteDomain,
    this.isBuiltIn = false,
  });

  static const PodcastSource innerFrench = PodcastSource(
    id: 'innerfrench',
    name: 'innerFrench',
    subtitle: 'French that speaks to you.',
    artist: 'innerFrench',
    album: 'Intermediate French Podcast',
    feedUrl: 'https://podcast.innerfrench.com/feed.xml',
    cacheFileName: 'innerfrench_feed_cache.xml',
    defaultArtworkUrl: kInnerFrenchArtwork,
    websiteUrl: 'https://innerfrench.com/podcast/',
    websiteDomain: 'innerfrench.com',
    isBuiltIn: true,
  );

  static const PodcastSource liminalFrench = PodcastSource(
    id: 'liminal_french',
    name: 'Liminal French',
    subtitle: 'Slow, clear French with Félix.',
    artist: 'French with Félix',
    album: 'Liminal French Podcast',
    feedUrl: 'https://feeds.acast.com/public/shows/6596d8903a2c300016c9c8f5',
    cacheFileName: 'liminal_french_feed_cache.xml',
    defaultArtworkUrl: kLiminalFrenchArtwork,
    websiteUrl: 'https://liminalfrench.com/podcast/',
    websiteDomain: 'liminalfrench.com',
    isBuiltIn: true,
  );

  static const List<PodcastSource> builtIn = [
    innerFrench,
    liminalFrench,
  ];

  /// Alias kept for convenience where built-in defaults are referenced.
  static const List<PodcastSource> values = builtIn;

  static String makeCustomId(String feedUrl) =>
      'custom_${stableHashHex(normalizeFeedUrl(feedUrl))}';

  factory PodcastSource.custom({
    required String name,
    required String feedUrl,
    String subtitle = '',
    String artist = '',
    String artworkUrl = '',
    String websiteUrl = '',
  }) {
    final trimmedName = name.trim().isNotEmpty ? name.trim() : 'Custom Podcast';
    final trimmedFeed = feedUrl.trim();
    final trimmedArtist =
        artist.trim().isNotEmpty ? artist.trim() : trimmedName;
    final trimmedSubtitle = subtitle.trim().isNotEmpty
        ? subtitle.trim()
        : trimmedArtist;
    final trimmedWebsite = websiteUrl.trim();
    final domain = Uri.tryParse(trimmedWebsite)?.host.toLowerCase() ?? '';
    final id = makeCustomId(trimmedFeed);

    return PodcastSource(
      id: id,
      name: trimmedName,
      subtitle: trimmedSubtitle,
      artist: trimmedArtist,
      album: trimmedName,
      feedUrl: trimmedFeed,
      cacheFileName: '${id}_feed_cache.xml',
      defaultArtworkUrl: artworkUrl.trim(),
      websiteUrl: trimmedWebsite,
      websiteDomain: domain,
      isBuiltIn: false,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'subtitle': subtitle,
        'artist': artist,
        'album': album,
        'feedUrl': feedUrl,
        'cacheFileName': cacheFileName,
        'defaultArtworkUrl': defaultArtworkUrl,
        'websiteUrl': websiteUrl,
        'websiteDomain': websiteDomain,
        'isBuiltIn': isBuiltIn,
      };

  factory PodcastSource.fromJson(Map<String, dynamic> json) {
    final feedUrl = (json['feedUrl'] as String? ?? '').trim();
    final id = (json['id'] as String? ?? '').trim();
    final resolvedId = id.isNotEmpty ? id : makeCustomId(feedUrl);
    final name = (json['name'] as String? ?? '').trim();
    final resolvedName = name.isNotEmpty ? name : 'Custom Podcast';
    final artist = (json['artist'] as String? ?? '').trim();
    final subtitle = (json['subtitle'] as String? ?? '').trim();
    final websiteUrl = (json['websiteUrl'] as String? ?? '').trim();
    final websiteDomain = (json['websiteDomain'] as String? ?? '').trim();

    return PodcastSource(
      id: resolvedId,
      name: resolvedName,
      subtitle: subtitle.isNotEmpty ? subtitle : (artist.isNotEmpty ? artist : resolvedName),
      artist: artist.isNotEmpty ? artist : resolvedName,
      album: (json['album'] as String? ?? '').trim().isNotEmpty
          ? (json['album'] as String).trim()
          : resolvedName,
      feedUrl: feedUrl,
      cacheFileName: (json['cacheFileName'] as String? ?? '').trim().isNotEmpty
          ? (json['cacheFileName'] as String).trim()
          : '${resolvedId}_feed_cache.xml',
      defaultArtworkUrl: (json['defaultArtworkUrl'] as String? ?? '').trim(),
      websiteUrl: websiteUrl,
      websiteDomain: websiteDomain.isNotEmpty
          ? websiteDomain
          : (Uri.tryParse(websiteUrl)?.host.toLowerCase() ?? ''),
      isBuiltIn: json['isBuiltIn'] as bool? ?? false,
    );
  }

  static PodcastSource fromId(
    String? id, {
    Iterable<PodcastSource> all = builtIn,
  }) {
    if (id == null || id.isEmpty) return innerFrench;
    for (final source in all) {
      if (source.id == id) return source;
    }
    for (final source in builtIn) {
      if (source.id == id) return source;
    }
    return innerFrench;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is PodcastSource && other.id == id);

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'PodcastSource($id: $name)';
}
