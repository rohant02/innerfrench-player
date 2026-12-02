const String kInnerFrenchArtwork =
    'https://pbcdn1.podbean.com/imglogo/image-logo/1733647/220119_podcast_Cover_copie_aieuzu.jpg';

const String kLiminalFrenchArtwork =
    'https://assets.pippa.io/shows/6596d8903a2c300016c9c8f5/1764259079239-e96c4f0d-f999-4105-bf01-bce1bc3ff465.jpeg';

enum PodcastSource {
  innerFrench(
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
  ),
  liminalFrench(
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
  );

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
  });

  static PodcastSource fromId(String? id) {
    for (final source in PodcastSource.values) {
      if (source.id == id) return source;
    }
    return PodcastSource.innerFrench;
  }
}
