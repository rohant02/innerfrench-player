import 'package:xml/xml.dart';

import 'podcast_source.dart';

export 'podcast_source.dart';

const String kDefaultChannelArtwork = kInnerFrenchArtwork;

class Episode {
  final String id;
  final PodcastSource source;
  final int number;
  final String title;
  final String cleanTitle;
  final String description;
  final String audioUrl;
  final String artworkUrl;
  final String? transcriptPageUrl;
  final String pubDateLabel;
  final Duration duration;
  final int fileSizeBytes;

  const Episode({
    required this.id,
    this.source = PodcastSource.innerFrench,
    required this.number,
    required this.title,
    required this.cleanTitle,
    required this.description,
    required this.audioUrl,
    required this.artworkUrl,
    this.transcriptPageUrl,
    required this.pubDateLabel,
    required this.duration,
    required this.fileSizeBytes,
  });

  String get badgeLabel => 'E${number.toString().padLeft(2, '0')}';

  String get fileSizeLabel {
    if (fileSizeBytes <= 0) return '';
    final mb = fileSizeBytes / (1024 * 1024);
    return '${mb.toStringAsFixed(0)} MB';
  }

  String get durationLabel {
    if (duration == Duration.zero) return '';
    final hours = duration.inHours;
    final mins = duration.inMinutes.remainder(60);
    if (hours > 0) {
      return '${hours}h ${mins}m';
    }
    return '${duration.inMinutes} min';
  }
}

/// Parses a podcast RSS feed and orders episodes chronologically (oldest first).
List<Episode> parseEpisodesXml(
  String xmlContent, {
  PodcastSource source = PodcastSource.innerFrench,
}) {
  final document = XmlDocument.parse(xmlContent);
  final channel = document.findAllElements('channel').firstOrNull;

  final channelArt = _findElementByLocalName(channel, 'image')
          ?.getAttribute('href')
          ?.trim() ??
      channel
          ?.findElements('image')
          .firstOrNull
          ?.findElements('url')
          .firstOrNull
          ?.innerText
          .trim() ??
      source.defaultArtworkUrl;

  final rawItems = document.findAllElements('item').toList();
  // Reverse so oldest (E01) comes first
  final chronological = rawItems.reversed.toList();

  final episodes = <Episode>[];
  for (var i = 0; i < chronological.length; i++) {
    final item = chronological[i];
    final enclosure = item.findElements('enclosure').firstOrNull;
    final audioUrl = enclosure?.getAttribute('url')?.trim() ?? '';
    if (audioUrl.isEmpty) continue;

    final rawTitle =
        item.findElements('title').firstOrNull?.innerText.trim() ?? 'Untitled';
    final guid = item.findElements('guid').firstOrNull?.innerText.trim() ?? '';

    final int epNumber;
    final String cleanTitle;
    final String stableId;

    if (source == PodcastSource.liminalFrench) {
      final hashMatch = RegExp(
        r'(?:\s*[-–—]\s*(?:slow\s+)?french\s+comprehensible\s+input)?\s*#(\d+)\s*$',
        caseSensitive: false,
      ).firstMatch(rawTitle);
      epNumber = hashMatch != null
          ? int.tryParse(hashMatch.group(1)!) ?? (i + 1)
          : (i + 1);
      cleanTitle = hashMatch != null
          ? rawTitle.substring(0, hashMatch.start).trim()
          : rawTitle;
      final cleanGuid = guid.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '');
      stableId = cleanGuid.isNotEmpty
          ? 'lf_$cleanGuid'
          : 'lf_ep_${stableHashHex(audioUrl)}';
    } else if (source == PodcastSource.innerFrench) {
      final numberMatch = RegExp(r'^E(\d+)\b[\s:\-–]*', caseSensitive: false)
          .firstMatch(rawTitle);
      epNumber = numberMatch != null
          ? int.tryParse(numberMatch.group(1)!) ?? (i + 1)
          : (i + 1);
      cleanTitle = numberMatch != null
          ? rawTitle.substring(numberMatch.end).trim()
          : rawTitle;
      stableId = numberMatch != null
          ? 'e${epNumber.toString().padLeft(2, '0')}'
          : 'ep_${stableHashHex(guid.isNotEmpty ? guid : audioUrl)}';
    } else {
      final numberMatch = RegExp(
        r'^(?:E|Ep\.?|Episode\s+|#)(\d+)\b[\s:\-–—]*',
        caseSensitive: false,
      ).firstMatch(rawTitle);
      epNumber = numberMatch != null
          ? int.tryParse(numberMatch.group(1)!) ?? (i + 1)
          : (i + 1);
      final stripped = numberMatch != null
          ? rawTitle.substring(numberMatch.end).trim()
          : rawTitle;
      cleanTitle = stripped.isNotEmpty ? stripped : rawTitle;
      final seed = guid.isNotEmpty ? guid : audioUrl;
      stableId = '${source.id}_${stableHashHex(seed)}';
    }

    final rawDesc =
        item.findElements('description').firstOrNull?.innerText ?? '';
    final itunesSummary =
        _findElementByLocalName(item, 'summary')?.innerText.trim() ?? '';
    final cleanDesc = _cleanDescription(
      itunesSummary.isNotEmpty ? itunesSummary : rawDesc,
    );

    final transcriptUrl = _extractTranscriptUrl(rawDesc, source: source);

    final itemArt = _findElementByLocalName(item, 'image')
        ?.getAttribute('href')
        ?.trim();
    final artworkUrl =
        (itemArt != null && itemArt.isNotEmpty) ? itemArt : channelArt;

    final rawDuration =
        _findElementByLocalName(item, 'duration')?.innerText.trim() ?? '';
    final duration = _parseDuration(rawDuration);

    final rawPubDate =
        item.findElements('pubDate').firstOrNull?.innerText.trim() ?? '';
    final pubDateLabel = _formatPubDate(rawPubDate);

    final fileSizeBytes =
        int.tryParse(enclosure?.getAttribute('length') ?? '') ?? 0;

    episodes.add(
      Episode(
        id: stableId,
        source: source,
        number: epNumber,
        title: rawTitle,
        cleanTitle: cleanTitle.isNotEmpty ? cleanTitle : rawTitle,
        description: cleanDesc,
        audioUrl: audioUrl,
        artworkUrl: artworkUrl,
        transcriptPageUrl: transcriptUrl,
        pubDateLabel: pubDateLabel,
        duration: duration,
        fileSizeBytes: fileSizeBytes,
      ),
    );
  }

  return episodes;
}

XmlElement? _findElementByLocalName(XmlElement? parent, String localName) {
  if (parent == null) return null;
  for (final child in parent.childElements) {
    if (child.name.local == localName) {
      return child;
    }
  }
  return null;
}

String _cleanDescription(String raw) {
  var text = raw.replaceAll(RegExp(r'<[^>]*>'), ' ');
  text = text
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&rsquo;', '’')
      .replaceAll('&lsquo;', '‘');
  // Remove trailing "Transcription de l'épisode" or transcript URL boilerplate for cleaner cards
  text = text.replaceAll(
    RegExp(r"Transcription de l'épisode.*", caseSensitive: false),
    '',
  );
  text = text.replaceAll(
    RegExp(r'You can find the transcript.*', caseSensitive: false),
    '',
  );
  // Remove Acast hosting footer boilerplate
  text = text.replaceAll(
    RegExp(r'Hébergé par Acast\..*', caseSensitive: false),
    '',
  );
  return text.replaceAll(RegExp(r'\s+'), ' ').trim();
}

String? _extractTranscriptUrl(
  String html, {
  PodcastSource source = PodcastSource.innerFrench,
}) {
  if (source.websiteDomain.isEmpty) {
    return source.websiteUrl.isNotEmpty ? source.websiteUrl : null;
  }
  final escapedDomain = RegExp.escape(source.websiteDomain);
  final match = RegExp(
    '''href=['"](https?://[^'"]*$escapedDomain[^'"]*)['"]''',
    caseSensitive: false,
  ).firstMatch(html);
  if (match == null) {
    return source.websiteUrl.isNotEmpty ? source.websiteUrl : null;
  }
  var url = match.group(1)!.replaceAll('&amp;', '&');
  // Fix occasional duplicate host in feed (e.g. https://innerfrench.com/https://innerfrench.com/...)
  final secondHttp = url.indexOf('https://', 8);
  if (secondHttp != -1) {
    url = url.substring(secondHttp);
  }
  url = url.replaceAll('//?', '/?');
  return url;
}

Duration _parseDuration(String raw) {
  if (raw.isEmpty) return Duration.zero;
  final asSeconds = int.tryParse(raw);
  if (asSeconds != null) {
    return Duration(seconds: asSeconds);
  }
  final parts = raw.split(':').map((p) => int.tryParse(p.trim()) ?? 0).toList();
  if (parts.length == 3) {
    return Duration(hours: parts[0], minutes: parts[1], seconds: parts[2]);
  }
  if (parts.length == 2) {
    return Duration(minutes: parts[0], seconds: parts[1]);
  }
  return Duration.zero;
}

String _formatPubDate(String raw) {
  // e.g. "Mon, 14 Sep 2026 17:09:25 +0200" -> "14 Sep 2026"
  final match = RegExp(r'(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})').firstMatch(raw);
  if (match != null) {
    return '${match.group(1)} ${match.group(2)} ${match.group(3)}';
  }
  return '';
}
