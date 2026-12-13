import 'dart:convert';

class TranscriptWord {
  final String word;
  final int startMs;
  final int endMs;

  const TranscriptWord({
    required this.word,
    required this.startMs,
    required this.endMs,
  });

  TranscriptWord shiftedBy(int deltaMs) => TranscriptWord(
        word: word,
        startMs: startMs + deltaMs,
        endMs: endMs + deltaMs,
      );

  Map<String, dynamic> toJson() => {
        'word': word,
        'startMs': startMs,
        'endMs': endMs,
      };

  factory TranscriptWord.fromJson(Map<String, dynamic> json) {
    final startMs = json['startMs'] is num
        ? (json['startMs'] as num).round()
        : ((json['start'] as num? ?? 0) * 1000).round();
    final endMs = json['endMs'] is num
        ? (json['endMs'] as num).round()
        : ((json['end'] as num? ?? 0) * 1000).round();
    return TranscriptWord(
      word: (json['word'] ?? json['text'] ?? '').toString().trim(),
      startMs: startMs,
      endMs: endMs >= startMs ? endMs : startMs + 200,
    );
  }
}

class TranscriptSegment {
  final int startMs;
  final int endMs;
  final String text;
  final List<TranscriptWord> words;
  final bool hasWordTimestamps;

  const TranscriptSegment({
    required this.startMs,
    required this.endMs,
    required this.text,
    required this.words,
    this.hasWordTimestamps = false,
  });

  TranscriptSegment shiftedBy(int deltaMs) => TranscriptSegment(
        startMs: startMs + deltaMs,
        endMs: endMs + deltaMs,
        text: text,
        words: words.map((w) => w.shiftedBy(deltaMs)).toList(),
        hasWordTimestamps: hasWordTimestamps,
      );

  Map<String, dynamic> toJson() => {
        'startMs': startMs,
        'endMs': endMs,
        'text': text,
        'hasWordTimestamps': hasWordTimestamps,
        'words': words.map((w) => w.toJson()).toList(),
      };

  factory TranscriptSegment.fromJson(Map<String, dynamic> json) {
    final rawStartMs = json['startMs'] is num
        ? (json['startMs'] as num).round()
        : ((json['start'] as num? ?? 0) * 1000).round();
    final rawEndMs = json['endMs'] is num
        ? (json['endMs'] as num).round()
        : ((json['end'] as num? ?? 0) * 1000).round();
    final text = (json['text'] ?? '').toString().trim();

    List<TranscriptWord> words;
    final bool hasTrueWords;
    if (json['words'] is List && (json['words'] as List).isNotEmpty) {
      words = (json['words'] as List)
          .whereType<Map<String, dynamic>>()
          .map(TranscriptWord.fromJson)
          .where((w) => w.word.isNotEmpty)
          .toList();
      hasTrueWords = json['hasWordTimestamps'] is bool
          ? json['hasWordTimestamps'] as bool
          : words.isNotEmpty;
    } else {
      words = const [];
      hasTrueWords = false;
    }

    if (words.isEmpty) {
      final fallbackEnd = rawEndMs > rawStartMs ? rawEndMs : rawStartMs + 500;
      words = synthesizeWords(text, rawStartMs, fallbackEnd);
      return TranscriptSegment(
        startMs: rawStartMs,
        endMs: fallbackEnd,
        text: text,
        words: words,
        hasWordTimestamps: false,
      );
    }

    // Tighten segment bounds to actual spoken words when true word timestamps exist.
    final startMs = hasTrueWords ? words.first.startMs : rawStartMs;
    final minEnd = rawEndMs > startMs ? rawEndMs : startMs + 500;
    final endMs = hasTrueWords
        ? (words.last.endMs > startMs ? words.last.endMs : minEnd)
        : minEnd;

    return TranscriptSegment(
      startMs: startMs,
      endMs: endMs,
      text: text,
      words: words,
      hasWordTimestamps: hasTrueWords,
    );
  }

  /// Distributes word-level timestamps proportionally by character weight across a segment.
  static List<TranscriptWord> synthesizeWords(String text, int startMs, int endMs) {
    final tokens = text.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    if (tokens.isEmpty) return const [];
    final span = (endMs - startMs).clamp(100, 10000000);
    final totalWeight = tokens.fold<int>(0, (sum, w) => sum + w.length + 1);
    var cursor = startMs.toDouble();
    final result = <TranscriptWord>[];

    for (var i = 0; i < tokens.length; i++) {
      final weight = tokens[i].length + 1;
      final duration = (span * weight) / totalWeight;
      final wStart = cursor.round();
      final wEnd = i == tokens.length - 1 ? endMs : (cursor + duration).round();
      result.add(TranscriptWord(word: tokens[i], startMs: wStart, endMs: wEnd));
      cursor += duration;
    }
    return result;
  }
}

class EpisodeTranscript {
  final String episodeId;
  final List<TranscriptSegment> segments;
  final int offsetMs;
  final String source; // 'whisper', 'srt', 'vtt', 'auto-sync'

  const EpisodeTranscript({
    required this.episodeId,
    required this.segments,
    this.offsetMs = 0,
    required this.source,
  });

  bool get isEmpty => segments.isEmpty;

  bool get hasWordTimestamps => segments.any((s) => s.hasWordTimestamps);

  EpisodeTranscript copyWith({
    int? offsetMs,
    List<TranscriptSegment>? segments,
    String? source,
  }) =>
      EpisodeTranscript(
        episodeId: episodeId,
        segments: segments ?? this.segments,
        offsetMs: offsetMs ?? this.offsetMs,
        source: source ?? this.source,
      );

  /// Returns a copy with all segment & word timestamps shifted by [deltaMs].
  EpisodeTranscript shiftedBy(int deltaMs) {
    if (deltaMs == 0) return this;
    return EpisodeTranscript(
      episodeId: episodeId,
      segments: segments.map((s) => s.shiftedBy(deltaMs)).toList(),
      offsetMs: offsetMs,
      source: source,
    );
  }

  /// Concatenates chronologically ordered chunk transcripts into a single transcript.
  static EpisodeTranscript mergeChunks(
    String episodeId,
    List<EpisodeTranscript> chunks, {
    String source = 'whisper',
  }) {
    final merged = <TranscriptSegment>[];
    for (final chunk in chunks) {
      merged.addAll(chunk.segments);
    }
    merged.sort((a, b) => a.startMs.compareTo(b.startMs));
    return EpisodeTranscript(
      episodeId: episodeId,
      segments: merged,
      source: source,
    );
  }

  /// Returns the trailing text (~180 chars) to feed as Whisper's prompt for
  /// smoother punctuation & French proper nouns on the next chunk.
  String get tailPrompt {
    if (segments.isEmpty) return '';
    final buffer = StringBuffer();
    for (var i = segments.length - 1; i >= 0; i--) {
      final text = segments[i].text.trim();
      if (text.isEmpty) continue;
      if (buffer.isEmpty) {
        buffer.write(text);
      } else {
        final candidate = '$text ${buffer.toString()}';
        if (candidate.length > 200) break;
        buffer
          ..clear()
          ..write(candidate);
      }
    }
    final result = buffer.toString().trim();
    return result.length > 200 ? result.substring(result.length - 200) : result;
  }

  Map<String, dynamic> toJson() => {
        'episodeId': episodeId,
        'offsetMs': offsetMs,
        'source': source,
        'segments': segments.map((s) => s.toJson()).toList(),
      };

  String toJsonString() => jsonEncode(toJson());

  factory EpisodeTranscript.fromStoredJson(String raw) {
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return EpisodeTranscript(
      episodeId: (map['episodeId'] ?? '').toString(),
      offsetMs: (map['offsetMs'] as num?)?.round() ?? 0,
      source: (map['source'] ?? 'json').toString(),
      segments: (map['segments'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(TranscriptSegment.fromJson)
          .where((s) => s.text.isNotEmpty)
          .toList(),
    );
  }

  /// Parses faster-whisper / OpenAI Whisper verbose_json or custom segment JSON.
  factory EpisodeTranscript.fromWhisperJson(String episodeId, String raw) {
    final decoded = jsonDecode(raw);
    List<dynamic> rawSegments = const [];
    List<TranscriptWord> topLevelWords = const [];
    var offsetMs = 0;
    var source = 'whisper';

    if (decoded is Map<String, dynamic>) {
      if (decoded['segments'] is List) {
        rawSegments = decoded['segments'] as List;
      }
      if (decoded['words'] is List) {
        topLevelWords = (decoded['words'] as List)
            .whereType<Map<String, dynamic>>()
            .map(TranscriptWord.fromJson)
            .where((w) => w.word.isNotEmpty)
            .toList();
      }
      offsetMs = (decoded['offsetMs'] as num?)?.round() ?? 0;
      if (decoded['source'] is String) {
        source = decoded['source'] as String;
      }
    } else if (decoded is List) {
      rawSegments = decoded;
    }

    var segments = rawSegments
        .whereType<Map<String, dynamic>>()
        .map(TranscriptSegment.fromJson)
        .where((s) => s.text.isNotEmpty)
        .toList();

    // If Whisper API returned top-level words without segments (e.g. Groq word-only mode)
    if (segments.isEmpty && topLevelWords.isNotEmpty) {
      segments = _groupWordsIntoSegments(topLevelWords);
    } else if (segments.isNotEmpty && topLevelWords.isNotEmpty) {
      // Assign each top-level word to at most one segment (avoiding boundary duplicates)
      // and tighten each segment's bounds to its actual spoken words.
      final buckets = List<List<TranscriptWord>>.generate(
        segments.length,
        (_) => <TranscriptWord>[],
      );
      var segIdx = 0;
      for (final w in topLevelWords) {
        final wMid = (w.startMs + w.endMs) ~/ 2;
        while (segIdx < segments.length - 1 &&
            wMid > segments[segIdx].endMs + 120) {
          segIdx++;
        }
        // Check if the next segment is a strictly closer match around a boundary
        if (segIdx < segments.length - 1) {
          final curr = segments[segIdx];
          final next = segments[segIdx + 1];
          if (wMid >= next.startMs &&
              (wMid - curr.endMs).abs() >= (next.startMs - wMid).abs()) {
            segIdx++;
          }
        }
        final target = segments[segIdx];
        if (w.startMs >= target.startMs - 250 &&
            w.startMs <= target.endMs + 250) {
          buckets[segIdx].add(w);
        }
      }

      segments = [
        for (var i = 0; i < segments.length; i++)
          if (buckets[i].isNotEmpty)
            TranscriptSegment(
              startMs: buckets[i].first.startMs,
              endMs: buckets[i].last.endMs > buckets[i].first.startMs
                  ? buckets[i].last.endMs
                  : segments[i].endMs,
              text: segments[i].text,
              words: buckets[i],
              hasWordTimestamps: true,
            )
          else
            segments[i],
      ];
    }

    return EpisodeTranscript(
      episodeId: episodeId,
      segments: segments,
      offsetMs: offsetMs,
      source: source,
    );
  }

  /// Parses standard .srt or .vtt subtitle files with synthesized word-level sync.
  factory EpisodeTranscript.fromSrtOrVtt(
    String episodeId,
    String raw, {
    String source = 'srt',
  }) {
    final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final blocks = normalized.split(RegExp(r'\n\s*\n'));
    final timeRegex = RegExp(
      r'(\d{1,2}:)?(\d{2}):(\d{2})[.,](\d{3})\s*-->\s*(\d{1,2}:)?(\d{2}):(\d{2})[.,](\d{3})',
    );

    final segments = <TranscriptSegment>[];
    for (final block in blocks) {
      final lines = block
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();
      if (lines.isEmpty) continue;

      final timeLineIdx = lines.indexWhere((l) => timeRegex.hasMatch(l));
      if (timeLineIdx == -1) continue;

      final match = timeRegex.firstMatch(lines[timeLineIdx])!;
      final startMs = _parseCueTime(
        match.group(1),
        match.group(2)!,
        match.group(3)!,
        match.group(4)!,
      );
      final endMs = _parseCueTime(
        match.group(5),
        match.group(6)!,
        match.group(7)!,
        match.group(8)!,
      );

      final textLines = lines.sublist(timeLineIdx + 1);
      final text = textLines
          .join(' ')
          .replaceAll(RegExp(r'<[^>]*>'), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (text.isEmpty) continue;

      final safeEnd = endMs > startMs ? endMs : startMs + 1000;
      segments.add(
        TranscriptSegment(
          startMs: startMs,
          endMs: safeEnd,
          text: text,
          words: TranscriptSegment.synthesizeWords(text, startMs, safeEnd),
        ),
      );
    }

    return EpisodeTranscript(
      episodeId: episodeId,
      segments: segments,
      source: source,
    );
  }

  /// Auto-syncs pasted plain-text transcript proportionally across the episode duration.
  factory EpisodeTranscript.fromPlainText(
    String episodeId,
    String plainText,
    Duration totalDuration, {
    int introOffsetMs = 12000,
    int outroPaddingMs = 10000,
  }) {
    final cleaned = plainText
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .trim();
    if (cleaned.isEmpty) {
      return EpisodeTranscript(
        episodeId: episodeId,
        segments: const [],
        source: 'auto-sync',
      );
    }

    // Split on sentence boundaries and paragraph breaks for readable Spotify-style lines
    final rawLines = <String>[];
    for (final paragraph in cleaned.split(RegExp(r'\n+'))) {
      final p = paragraph.trim();
      if (p.isEmpty) continue;
      final sentences = p.split(RegExp(r'(?<=[.!?…»])\s+'));
      for (final sentence in sentences) {
        final s = sentence.trim();
        if (s.isEmpty) continue;
        // Break very long sentences (>120 chars) on commas/semicolons so lines stay snappy
        if (s.length > 130) {
          final clauses = s.split(RegExp(r'(?<=[,;:])\s+'));
          var buffer = '';
          for (final clause in clauses) {
            if (buffer.isEmpty) {
              buffer = clause;
            } else if ((buffer.length + clause.length) < 110) {
              buffer = '$buffer $clause';
            } else {
              rawLines.add(buffer.trim());
              buffer = clause;
            }
          }
          if (buffer.isNotEmpty) rawLines.add(buffer.trim());
        } else {
          rawLines.add(s);
        }
      }
    }

    final totalMs = totalDuration.inMilliseconds > 30000
        ? totalDuration.inMilliseconds
        : rawLines.length * 4200;
    final startAnchor = totalMs > (introOffsetMs + outroPaddingMs + 10000)
        ? introOffsetMs
        : 0;
    final usableSpan = (totalMs - startAnchor - outroPaddingMs).clamp(5000, totalMs);

    final totalChars = rawLines.fold<int>(0, (sum, l) => sum + l.length + 4);
    var cursor = startAnchor.toDouble();
    final segments = <TranscriptSegment>[];

    for (var i = 0; i < rawLines.length; i++) {
      final line = rawLines[i];
      final weight = line.length + 4;
      final segDuration = (usableSpan * weight) / totalChars;
      final segStart = cursor.round();
      final segEnd = i == rawLines.length - 1
          ? (startAnchor + usableSpan)
          : (cursor + segDuration).round();

      segments.add(
        TranscriptSegment(
          startMs: segStart,
          endMs: segEnd > segStart ? segEnd : segStart + 500,
          text: line,
          words: TranscriptSegment.synthesizeWords(
            line,
            segStart,
            segEnd > segStart ? segEnd : segStart + 500,
          ),
        ),
      );
      cursor += segDuration;
    }

    return EpisodeTranscript(
      episodeId: episodeId,
      segments: segments,
      source: 'auto-sync',
    );
  }

  /// Finds the index of the active segment for the given playback position.
  int activeSegmentIndex(Duration position) {
    if (segments.isEmpty) return -1;
    final targetMs = position.inMilliseconds - offsetMs;
    if (targetMs < segments.first.startMs) return -1;

    var low = 0;
    var high = segments.length - 1;
    var best = -1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (segments[mid].startMs <= targetMs) {
        best = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return best;
  }

  /// Finds the index of the active word inside [segmentIndex] for [position].
  int activeWordIndex(int segmentIndex, Duration position) {
    if (segmentIndex < 0 || segmentIndex >= segments.length) return -1;
    final words = segments[segmentIndex].words;
    if (words.isEmpty) return -1;
    final targetMs = position.inMilliseconds - offsetMs;

    var low = 0;
    var high = words.length - 1;
    var best = -1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (words[mid].startMs <= targetMs) {
        best = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return best;
  }

  Duration seekPositionForSegment(TranscriptSegment segment) {
    final ms = (segment.startMs + offsetMs).clamp(0, 1 << 30);
    return Duration(milliseconds: ms);
  }

  static int _parseCueTime(String? hoursPart, String m, String s, String ms) {
    final hours = hoursPart != null
        ? int.tryParse(hoursPart.replaceAll(':', '')) ?? 0
        : 0;
    return ((hours * 3600) + (int.parse(m) * 60) + int.parse(s)) * 1000 +
        int.parse(ms);
  }

  static List<TranscriptSegment> _groupWordsIntoSegments(
    List<TranscriptWord> words,
  ) {
    final segments = <TranscriptSegment>[];
    var current = <TranscriptWord>[];

    for (final w in words) {
      current.add(w);
      final endsSentence = RegExp(r'[.!?…]$').hasMatch(w.word);
      if ((endsSentence && current.length >= 4) || current.length >= 16) {
        segments.add(
          TranscriptSegment(
            startMs: current.first.startMs,
            endMs: current.last.endMs,
            text: current.map((e) => e.word).join(' '),
            words: List<TranscriptWord>.from(current),
            hasWordTimestamps: true,
          ),
        );
        current = <TranscriptWord>[];
      }
    }
    if (current.isNotEmpty) {
      segments.add(
        TranscriptSegment(
          startMs: current.first.startMs,
          endMs: current.last.endMs,
          text: current.map((e) => e.word).join(' '),
          words: current,
          hasWordTimestamps: true,
        ),
      );
    }
    return segments;
  }
}
