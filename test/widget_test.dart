import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:innerfrench_player/main.dart';
import 'package:innerfrench_player/models/book.dart';
import 'package:innerfrench_player/models/vocab_item.dart';
import 'package:innerfrench_player/services/dictionary_service.dart';
import 'package:innerfrench_player/services/epub_parser.dart';
import 'package:innerfrench_player/services/mp3_chunker.dart';
import 'package:innerfrench_player/services/podcast_search_service.dart';
import 'package:innerfrench_player/services/progress_service.dart';
import 'package:innerfrench_player/services/transcript_service.dart';
import 'package:innerfrench_player/services/update_service.dart';
import 'package:innerfrench_player/services/vocab_service.dart';
import 'package:innerfrench_player/ui/tappable_french_text.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('parseEpisodesXml orders episodes chronologically and extracts metadata', () {
    const sampleFeed = '''
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
  <channel>
    <itunes:image href="https://example.com/channel.jpg" />
    <item>
      <title>E02 Second Episode</title>
      <pubDate>Mon, 14 Sep 2026 17:09:25 +0200</pubDate>
      <description><![CDATA[<p>Bonjour!</p><p><a href="https://innerfrench.com/https://innerfrench.com/02-test//?utm_source=podcast">Transcription</a></p>]]></description>
      <enclosure url="https://example.com/ep02.mp3" length="31457280" type="audio/mpeg" />
      <itunes:duration>1800</itunes:duration>
    </item>
    <item>
      <title>No Audio Item</title>
    </item>
    <item>
      <title>E01 First Episode</title>
      <pubDate>Fri, 28 Apr 2017 14:08:08 +0200</pubDate>
      <description><![CDATA[<p>Learn French naturally.</p>]]></description>
      <enclosure url="https://example.com/ep01.mp3" length="20971520" type="audio/mpeg" />
      <itunes:duration>1694</itunes:duration>
    </item>
  </channel>
</rss>
''';

    final episodes = parseEpisodesXml(sampleFeed);

    expect(episodes, hasLength(2));
    expect(episodes.first.id, 'e01');
    expect(episodes.first.badgeLabel, 'E01');
    expect(episodes.first.cleanTitle, 'First Episode');
    expect(episodes.first.duration, const Duration(seconds: 1694));
    expect(episodes.first.artworkUrl, 'https://example.com/channel.jpg');
    expect(episodes.first.pubDateLabel, '28 Apr 2017');

    expect(episodes.last.id, 'e02');
    expect(
      episodes.last.transcriptPageUrl,
      'https://innerfrench.com/02-test/?utm_source=podcast',
    );
  });

  test('parseEpisodesXml parses Liminal French Acast feed with namespaced IDs', () {
    const acastFeed = '''
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
  <channel>
    <title>French with Félix</title>
    <itunes:image href="https://assets.pippa.io/shows/6596d8903a2c300016c9c8f5/cover.jpeg"/>
    <item>
      <title>The thing that will take you from A1 to C2 - French comprehensible input #102</title>
      <pubDate>Wed, 02 Dec 2026 07:24:14 GMT</pubDate>
      <itunes:duration>22:32</itunes:duration>
      <enclosure url="https://sphinx.acast.com/p/open/s/6596d8903a2c300016c9c8f5/e/6b0fc79f054da0919076b859/media.mp3" length="21636075" type="audio/mpeg"/>
      <guid isPermaLink="false">6b0fc79f054da0919076b859</guid>
      <description><![CDATA[<p>Welcome in this new Intermediate French podcast</p><hr><p>Hébergé par Acast. Visitez acast.com/privacy pour plus d'informations.</p>]]></description>
    </item>
    <item>
      <title>L'apéro, the French way</title>
      <pubDate>Thu, 04 Jan 2024 16:13:17 GMT</pubDate>
      <itunes:duration>15:10</itunes:duration>
      <enclosure url="https://sphinx.acast.com/p/open/s/6596d8903a2c300016c9c8f5/e/6596d91ccea03e00162885f8/media.mp3" length="14000000" type="audio/mpeg"/>
      <guid isPermaLink="false">6596d91ccea03e00162885f8</guid>
      <description><![CDATA[<p>First episode!</p>]]></description>
    </item>
  </channel>
</rss>
''';

    final episodes = parseEpisodesXml(
      acastFeed,
      source: PodcastSource.liminalFrench,
    );

    expect(episodes, hasLength(2));

    expect(episodes.first.source, PodcastSource.liminalFrench);
    expect(episodes.first.id, 'lf_6596d91ccea03e00162885f8');
    expect(episodes.first.number, 1);
    expect(episodes.first.badgeLabel, 'E01');
    expect(episodes.first.cleanTitle, "L'apéro, the French way");
    expect(episodes.first.duration, const Duration(minutes: 15, seconds: 10));
    expect(
      episodes.first.transcriptPageUrl,
      'https://liminalfrench.com/podcast/',
    );

    expect(episodes.last.id, 'lf_6b0fc79f054da0919076b859');
    expect(episodes.last.number, 102);
    expect(episodes.last.badgeLabel, 'E102');
    expect(
      episodes.last.cleanTitle,
      'The thing that will take you from A1 to C2',
    );
    expect(episodes.last.description, 'Welcome in this new Intermediate French podcast');
    expect(episodes.last.description, isNot(contains('Hébergé par Acast')));
  });

  test('EpisodeTranscript parses SRT and finds active segment & word', () {
    const srt = '''
1
00:00:01,000 --> 00:00:04,000
Bonjour à tous

2
00:00:05,000 --> 00:00:08,000
Bienvenue sur innerFrench
''';

    final transcript = EpisodeTranscript.fromSrtOrVtt('e01', srt);

    expect(transcript.segments, hasLength(2));
    expect(transcript.activeSegmentIndex(const Duration(milliseconds: 2000)), 0);
    expect(transcript.activeWordIndex(0, const Duration(milliseconds: 2500)),
        greaterThanOrEqualTo(0));
    expect(transcript.activeSegmentIndex(const Duration(milliseconds: 6000)), 1);
  });

  test('EpisodeTranscript parses Whisper JSON with word timestamps and offset', () {
    final jsonStr = jsonEncode({
      'segments': [
        {
          'start': 10.0,
          'end': 12.0,
          'text': 'Salut Hugo',
          'words': [
            {'word': 'Salut', 'start': 10.0, 'end': 10.8},
            {'word': 'Hugo', 'start': 10.9, 'end': 12.0},
          ],
        }
      ],
    });

    final t = EpisodeTranscript.fromWhisperJson('e01', jsonStr)
        .copyWith(offsetMs: 1000);

    expect(t.segments.first.words, hasLength(2));
    expect(t.activeSegmentIndex(const Duration(milliseconds: 11200)), 0);
    expect(t.activeWordIndex(0, const Duration(milliseconds: 11200)), 0);
    expect(t.activeWordIndex(0, const Duration(milliseconds: 12100)), 1);
  });

  test('EpisodeTranscript auto-syncs pasted plain text across episode duration', () {
    final t = EpisodeTranscript.fromPlainText(
      'e01',
      'Bonjour à tous. Aujourd’hui on parle de la France ! Merci d’écouter.',
      const Duration(minutes: 20),
    );

    expect(t.segments.length, 3);
    expect(t.segments.first.startMs, greaterThan(0));
    expect(t.segments.last.endMs, lessThanOrEqualTo(20 * 60 * 1000));
  });

  test('Mp3Chunker splits MPEG-1 Layer III frames cleanly with exact ms offsets', () {
    // Build a synthetic MP3: 10-byte ID3v2 header (20 bytes payload) +
    // 1 Xing VBR metadata frame + 100 valid MPEG-1 Layer III 128kbps 44.1kHz frames.
    // Each frame is (1152 * 128000) ~/ (8 * 44100) = 417 bytes, duration = 1152/44.1 = 26.12245 ms.
    const frameSize = 417;
    const frameCount = 100;
    final builder = BytesBuilder();

    // ID3v2.3 header with 20-byte payload
    builder.add([0x49, 0x44, 0x33, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x14]);
    builder.add(Uint8List(20));

    // Xing metadata frame (should be skipped when splitting)
    final xingFrame = Uint8List(frameSize);
    xingFrame[0] = 0xFF;
    xingFrame[1] = 0xFB; // MPEG-1, Layer III, no CRC
    xingFrame[2] = 0x90; // 128 kbps, 44100 Hz, padding=0
    xingFrame[3] = 0x00;
    xingFrame.setRange(36, 40, [0x58, 0x69, 0x6E, 0x67]); // "Xing"
    builder.add(xingFrame);

    // 100 audio frames
    for (var i = 0; i < frameCount; i++) {
      final frame = Uint8List(frameSize);
      frame[0] = 0xFF;
      frame[1] = 0xFB;
      frame[2] = 0x90;
      frame[3] = 0x00;
      builder.add(frame);
    }

    final mp3Bytes = builder.toBytes();
    // Cap at 16,000 bytes -> floor(16000 / 417) = 38 frames per chunk -> 3 chunks (38, 38, 24)
    final slices = Mp3Chunker.computeFrameAlignedSlices(
      mp3Bytes,
      maxChunkBytes: 16000,
    );

    expect(slices, hasLength(3));
    expect(slices[0].byteLength, 38 * frameSize);
    expect(slices[1].byteLength, 38 * frameSize);
    expect(slices[2].byteLength, 24 * frameSize);
    expect(slices[0].startOffsetMs, 0);
    // 38 frames * 26.12245 ms = 992.65 ms -> 993 ms
    expect(slices[1].startOffsetMs, closeTo(993, 1));
    // 76 frames * 26.12245 ms = 1985.3 ms -> 1985 ms
    expect(slices[2].startOffsetMs, closeTo(1985, 1));
    // Every chunk starts on a valid MPEG frame sync word
    for (final s in slices) {
      expect(mp3Bytes[s.startByte], 0xFF);
      expect(mp3Bytes[s.startByte + 1] & 0xE0, 0xE0);
    }
  });

  test('EpisodeTranscript.mergeChunks shifts timestamps and preserves word sync', () {
    final chunk1 = EpisodeTranscript.fromWhisperJson(
      'e01',
      jsonEncode({
        'segments': [
          {
            'start': 1.0,
            'end': 3.0,
            'text': 'Bonjour à tous',
            'words': [
              {'word': 'Bonjour', 'start': 1.0, 'end': 1.8},
              {'word': 'à', 'start': 1.8, 'end': 2.0},
              {'word': 'tous', 'start': 2.0, 'end': 3.0},
            ],
          }
        ],
      }),
    );

    final chunk2 = EpisodeTranscript.fromWhisperJson(
      'e01',
      jsonEncode({
        'segments': [
          {
            'start': 2.0,
            'end': 4.5,
            'text': 'On continue !',
            'words': [
              {'word': 'On', 'start': 2.0, 'end': 2.5},
              {'word': 'continue !', 'start': 2.6, 'end': 4.5},
            ],
          }
        ],
      }),
    ).shiftedBy(600000); // +10 minutes

    final merged = EpisodeTranscript.mergeChunks('e01', [chunk1, chunk2]);

    expect(merged.segments, hasLength(2));
    expect(merged.segments.last.startMs, 602000);
    expect(merged.segments.last.words.first.startMs, 602000);
    expect(
      merged.activeSegmentIndex(const Duration(milliseconds: 603000)),
      1,
    );
    expect(merged.tailPrompt, contains('On continue'));
  });

  test('TranscriptService.formatWhisperError surfaces HTTP status & JSON message', () {
    final req = RequestOptions(
      path: 'https://api.groq.com/openai/v1/audio/transcriptions',
    );
    final err401 = DioException(
      requestOptions: req,
      type: DioExceptionType.badResponse,
      response: Response(
        requestOptions: req,
        statusCode: 401,
        data: jsonEncode({
          'error': {'message': 'Invalid API Key'}
        }),
      ),
    );
    final err413 = DioException(
      requestOptions: req,
      type: DioExceptionType.badResponse,
      response: Response(
        requestOptions: req,
        statusCode: 413,
        data: 'Request Entity Too Large',
      ),
    );

    final f401 = TranscriptService.formatWhisperError(
      err401,
      endpoint: req.path,
    );
    expect(f401.message, contains('401'));
    expect(f401.details, contains('Invalid API Key'));

    final f413 = TranscriptService.formatWhisperError(
      err413,
      endpoint: req.path,
      fileSizeBytes: 30 * 1024 * 1024,
    );
    expect(f413.message, contains('413'));
    expect(f413.details, contains('30.0 MB'));
  });

  test('PodcastSearchService parses Apple Podcasts Search API JSON and filters invalid feeds', () {
    final payload = jsonEncode({
      'resultCount': 4,
      'results': [
        {
          'collectionName': 'Coffee Break French',
          'artistName': 'Coffee Break Languages',
          'feedUrl': 'https://feeds.acast.com/public/shows/coffee-break-french',
          'artworkUrl600': 'https://example.com/cbf-600.jpg',
          'primaryGenreName': 'Language Learning',
          'trackCount': 120,
          'collectionViewUrl': 'https://podcasts.apple.com/podcast/id123',
        },
        {
          // Duplicate feed URL with trailing slash & uppercase -> should be deduplicated
          'collectionName': 'Coffee Break French Duplicate',
          'artistName': 'Coffee Break Languages',
          'feedUrl': 'HTTPS://FEEDS.ACAST.COM/PUBLIC/SHOWS/COFFEE-BREAK-FRENCH/',
          'artworkUrl100': 'https://example.com/cbf-100.jpg',
        },
        {
          // Missing feedUrl -> should be skipped
          'collectionName': 'No Feed Podcast',
          'artistName': 'Unknown',
        },
        {
          'collectionName': 'Transfert',
          'artistName': 'Slate.fr',
          'feedUrl': 'https://feeds.megaphone.fm/transfert',
          'artworkUrl100': 'https://example.com/transfert.jpg',
          'trackCount': 350,
        },
      ],
    });

    final results = PodcastSearchService.parseAppleSearchResponse(payload);
    expect(results, hasLength(2));
    expect(results.first.title, 'Coffee Break French');
    expect(results.first.artist, 'Coffee Break Languages');
    expect(results.first.artworkUrl, 'https://example.com/cbf-600.jpg');
    expect(results.first.episodeCount, 120);
    expect(results.first.genre, 'Language Learning');

    final source = results.first.toPodcastSource();
    expect(source.isBuiltIn, isFalse);
    expect(source.id, startsWith('custom_'));
    expect(source.name, 'Coffee Break French');
    expect(source.websiteDomain, 'podcasts.apple.com');
  });

  test('PodcastSearchService inspects RSS XML and namespaces custom episode IDs', () {
    const customXml = '''
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
  <channel>
    <title>Transfert</title>
    <link>https://www.slate.fr/audio/transfert/</link>
    <itunes:author>Slate.fr</itunes:author>
    <itunes:subtitle>Des histoires vraies et étonnantes.</itunes:subtitle>
    <itunes:image href="https://example.com/transfert-cover.jpg" />
    <item>
      <title>Episode 2 - Second Story</title>
      <guid>story-2</guid>
      <enclosure url="https://example.com/2.mp3" length="15000000" type="audio/mpeg" />
      <itunes:duration>25:00</itunes:duration>
    </item>
    <item>
      <title>Episode 1 - First Story</title>
      <guid>story-1</guid>
      <enclosure url="https://example.com/1.mp3" length="12000000" type="audio/mpeg" />
      <itunes:duration>20:00</itunes:duration>
    </item>
  </channel>
</rss>
''';

    final preview = PodcastSearchService.parseRssChannelMetadata(
      customXml,
      'https://feeds.megaphone.fm/transfert',
    );
    expect(preview.episodeCount, 2);
    expect(preview.source.name, 'Transfert');
    expect(preview.source.artist, 'Slate.fr');
    expect(preview.source.defaultArtworkUrl, 'https://example.com/transfert-cover.jpg');
    expect(preview.source.websiteDomain, 'www.slate.fr');

    final episodes = parseEpisodesXml(customXml, source: preview.source);
    expect(episodes, hasLength(2));
    expect(episodes.first.id, startsWith('${preview.source.id}_'));
    expect(episodes.first.cleanTitle, 'First Story');
    expect(episodes.last.cleanTitle, 'Second Story');
    expect(episodes.first.id, isNot(episodes.last.id));

    expect(
      () => PodcastSearchService.parseRssChannelMetadata(
        '<rss><channel><title>Empty</title></channel></rss>',
        'https://example.com/empty.xml',
      ),
      throwsFormatException,
    );
  });

  test('ProgressService persists custom podcasts and resets selection on removal', () async {
    SharedPreferences.setMockInitialValues({});
    final service = ProgressService();
    await service.init();

    expect(service.allPodcasts, hasLength(2));

    final custom = PodcastSource.custom(
      name: 'Transfert',
      feedUrl: 'https://feeds.megaphone.fm/transfert',
      artist: 'Slate.fr',
      artworkUrl: 'https://example.com/transfert.jpg',
    );

    await service.addCustomPodcast(custom);
    expect(service.customPodcasts, hasLength(1));
    expect(
      service.isSubscribedFeedUrl('HTTPS://FEEDS.MEGAPHONE.FM/TRANSFERT/'),
      isTrue,
    );

    await service.setSelectedPodcast(custom);
    expect(service.selectedPodcast, custom);

    // Reload a fresh ProgressService instance from SharedPreferences
    final reloaded = ProgressService();
    await reloaded.init();
    expect(reloaded.customPodcasts, hasLength(1));
    expect(reloaded.selectedPodcast.id, custom.id);
    expect(reloaded.selectedPodcast.name, 'Transfert');

    // Removing the selected custom podcast falls back cleanly to innerFrench
    await reloaded.removeCustomPodcast(custom.id);
    expect(reloaded.customPodcasts, isEmpty);
    expect(reloaded.selectedPodcast, PodcastSource.innerFrench);
  });

  test('EpisodeTranscript.fromWhisperJson assigns top-level words without duplication and tightens bounds', () {
    final rawJson = jsonEncode({
      'segments': [
        {'start': 0.0, 'end': 15.0, 'text': 'Bonjour tout le monde'},
        {'start': 15.0, 'end': 22.0, 'text': 'Bienvenue ici'},
      ],
      'words': [
        // 12 seconds of intro music before first word!
        {'word': 'Bonjour', 'start': 12.0, 'end': 12.6},
        {'word': 'tout', 'start': 12.6, 'end': 13.0},
        {'word': 'le', 'start': 13.0, 'end': 13.2},
        {'word': 'monde', 'start': 13.2, 'end': 14.95},
        {'word': 'Bienvenue', 'start': 15.05, 'end': 16.0},
        {'word': 'ici', 'start': 16.1, 'end': 17.0},
      ],
    });

    final transcript = EpisodeTranscript.fromWhisperJson('ep_cbf_1', rawJson);

    expect(transcript.hasWordTimestamps, isTrue);
    expect(transcript.segments, hasLength(2));
    // Segment 0 tightened to actual speech start (12000ms) instead of 0ms intro music
    expect(transcript.segments[0].startMs, 12000);
    expect(transcript.segments[0].endMs, 14950);
    expect(transcript.segments[0].words.map((w) => w.word).toList(),
        ['Bonjour', 'tout', 'le', 'monde']);
    // Segment 1 receives only its own words (no boundary duplication of 'monde')
    expect(transcript.segments[1].startMs, 15050);
    expect(transcript.segments[1].endMs, 17000);
    expect(transcript.segments[1].words.map((w) => w.word).toList(),
        ['Bienvenue', 'ici']);
  });

  test('ProgressService persists autoTranscribeDownloads and detects Whisper config', () async {
    SharedPreferences.setMockInitialValues({});
    final service = ProgressService();
    await service.init();

    expect(service.autoTranscribeDownloads, isTrue);
    expect(service.isWhisperConfigured, isFalse);

    await service.saveWhisperConfig(
      url: 'https://api.groq.com/openai/v1/audio/transcriptions',
      apiKey: 'gsk_test_123',
      model: 'whisper-large-v3-turbo',
    );
    expect(service.isWhisperConfigured, isTrue);

    await service.setAutoTranscribeDownloads(false);
    final reloaded = ProgressService();
    await reloaded.init();
    expect(reloaded.autoTranscribeDownloads, isFalse);
  });

  test('UpdateService compares semver tags and parses GitHub release APK assets', () {
    expect(UpdateService.compareVersions('v1.2.0', '1.0.0+1'), greaterThan(0));
    expect(UpdateService.compareVersions('1.0.0', 'v1.0.0'), 0);
    expect(UpdateService.compareVersions('v1.0.9', '1.0.10'), lessThan(0));

    final releaseJson = jsonEncode({
      'tag_name': 'v1.2.0',
      'name': 'innerFrench Player v1.2.0',
      'body': 'Added Whisper auto-transcribe & in-app updater.',
      'draft': false,
      'prerelease': false,
      'html_url': 'https://github.com/rohant02/innerfrench-player/releases/tag/v1.2.0',
      'assets': [
        {
          'name': 'checksums.txt',
          'size': 256,
          'browser_download_url': 'https://example.com/checksums.txt',
        },
        {
          'name': 'app-release.apk',
          'size': 56000000,
          'browser_download_url': 'https://example.com/app-release.apk',
        },
      ],
    });

    final info = UpdateService.parseLatestReleaseJson(releaseJson);
    expect(info, isNotNull);
    expect(info!.tagName, 'v1.2.0');
    expect(info.version, '1.2.0');
    expect(info.apkFileName, 'app-release.apk');
    expect(info.apkDownloadUrl, 'https://example.com/app-release.apk');
    expect(info.sizeLabel, '53.4 MB');
  });

  test('VocabService formats Anki TSV cards cleanly with context and source tags', () {
    const item = VocabItem(
      id: 'v1',
      term: 'avoir le trac',
      lemma: 'avoir',
      translation: 'to have stage fright',
      contextSentence: "J'ai toujours le trac avant de parler.",
      sourceType: VocabSourceType.podcast,
      sourceTitle: 'innerFrench E01',
      sourceLocation: 'E01 • 04:12',
      notes: 'Idiomatic expression',
      createdAtMs: 1700000000000,
    );

    final tsv = VocabService.formatTsvContent([item]);
    final cols = tsv.split('\t');
    expect(cols, hasLength(3));
    expect(cols[0], contains('<b>avoir le trac</b>'));
    expect(cols[0], contains("<i>J'ai toujours le trac avant de parler.</i>"));
    expect(cols[1], contains('to have stage fright'));
    expect(cols[1], contains('Base: avoir'));
    expect(cols[1], contains('innerFrench E01 • E01 • 04:12'));
    expect(cols[2], 'nhook_francais podcast');
  });

  test('DictionaryService normalizes French elisions and TappableFrenchText extracts sentences', () {
    expect(DictionaryService.normalizeFrenchToken("l'homme"), 'homme');
    expect(DictionaryService.normalizeFrenchToken('«d’être»,'), 'être');
    expect(DictionaryService.normalizeFrenchToken("j'eussions."), 'eussions');
    expect(DictionaryService.normalizeFrenchToken("qu'il"), 'il');
    expect(DictionaryService.normalizeFrenchToken("aujourd'hui!"), "aujourd'hui");

    const para =
        'Il faisait froid. Soudain, nous eussions voulu partir ! Puis le soleil revint.';
    final idx = para.indexOf('eussions');
    expect(
      TappableFrenchText.extractSentenceAt(para, idx),
      'Soudain, nous eussions voulu partir !',
    );
  });

  test('EpubParser parses synthetic French EPUB metadata, TOC, and HTML entities', () {
    const containerXml = '''
<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>
''';
    const opfXml = '''
<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="2.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>Le Petit Prince</dc:title>
    <dc:creator>Antoine de Saint-Exupéry</dc:creator>
  </metadata>
  <manifest>
    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
    <item id="ch1" href="chap1.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine toc="ncx">
    <itemref idref="ch1"/>
  </spine>
</package>
''';
    const ncxXml = '''
<?xml version="1.0" encoding="UTF-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/">
  <navMap>
    <navPoint id="p1">
      <navLabel><text>Chapitre I</text></navLabel>
      <content src="chap1.xhtml"/>
    </navPoint>
  </navMap>
</ncx>
''';
    const chap1Html = '''
<html><body>
  <h1>Chapitre Premier</h1>
  <p>&laquo; On ne voit bien qu&rsquo;avec le c&oelig;ur. &raquo;</p>
</body></html>
''';

    ArchiveFile utf8File(String name, String content) {
      final data = utf8.encode(content);
      return ArchiveFile(name, data.length, data);
    }

    final archive = Archive()
      ..addFile(utf8File('META-INF/container.xml', containerXml))
      ..addFile(utf8File('OEBPS/content.opf', opfXml))
      ..addFile(utf8File('OEBPS/toc.ncx', ncxXml))
      ..addFile(utf8File('OEBPS/chap1.xhtml', chap1Html));

    final epubBytes = Uint8List.fromList(ZipEncoder().encode(archive));
    final parsed = EpubParser.parseBytes(epubBytes);

    expect(parsed.title, 'Le Petit Prince');
    expect(parsed.author, 'Antoine de Saint-Exupéry');
    expect(parsed.chapters, hasLength(1));
    expect(parsed.chapters.first.title, 'Chapitre I');
    expect(parsed.chapters.first.blocks, hasLength(2));
    expect(parsed.chapters.first.blocks[0].isHeading, isTrue);
    expect(
      parsed.chapters.first.blocks[1].text,
      '« On ne voit bien qu’avec le cœur. »',
    );

    const book = BookItem(
      id: 'b1',
      title: 'Le Petit Prince',
      author: 'Antoine de Saint-Exupéry',
      format: BookFormat.epub,
      filePath: '/books/b1.epub',
      lastChapterIndex: 2,
      totalPages: 10,
      addedAtMs: 1700000000000,
    );
    expect(book.progressLabel, 'Ch. 3 / 10');
    expect(book.progressFraction, closeTo(0.3, 0.001));
    expect(BookItem.fromMap(book.toMap()).title, 'Le Petit Prince');
  });
}
