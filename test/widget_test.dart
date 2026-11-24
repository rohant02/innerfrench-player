import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:innerfrench_player/main.dart';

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
}
