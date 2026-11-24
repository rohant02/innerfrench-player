import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../models/episode.dart';
import '../models/transcript.dart';
import 'download_service.dart';
import 'progress_service.dart';

class TranscriptService extends ChangeNotifier {
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(minutes: 5),
    ),
  );

  final Map<String, EpisodeTranscript> _cache = {};
  final Set<String> _availableIds = {};
  final Set<String> _transcribingIds = {};

  late Directory _transcriptsDir;
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    final docs = await getApplicationDocumentsDirectory();
    _transcriptsDir =
        Directory('${docs.path}${Platform.pathSeparator}transcripts');
    if (!await _transcriptsDir.exists()) {
      await _transcriptsDir.create(recursive: true);
    }
    await _scanSavedTranscripts();
    _initialized = true;
    notifyListeners();
  }

  Future<void> _scanSavedTranscripts() async {
    _availableIds.clear();
    if (!await _transcriptsDir.exists()) return;
    await for (final entity in _transcriptsDir.list()) {
      if (entity is File && entity.path.endsWith('.json')) {
        final name = entity.uri.pathSegments.last;
        _availableIds.add(name.substring(0, name.length - 5));
      }
    }
  }

  String _filePathFor(String episodeId) =>
      '${_transcriptsDir.path}${Platform.pathSeparator}$episodeId.json';

  bool hasTranscript(String episodeId) => _availableIds.contains(episodeId);

  bool isTranscribing(String episodeId) => _transcribingIds.contains(episodeId);

  EpisodeTranscript? getLoadedTranscript(String episodeId) => _cache[episodeId];

  Future<EpisodeTranscript?> loadTranscript(String episodeId) async {
    await init();
    if (_cache.containsKey(episodeId)) return _cache[episodeId];

    // 1. Check local app storage (user imported, pasted, or adb-pushed JSON)
    final file = File(_filePathFor(episodeId));
    if (await file.exists()) {
      try {
        final raw = await file.readAsString();
        final parsed = EpisodeTranscript.fromWhisperJson(episodeId, raw);
        if (!parsed.isEmpty) {
          _cache[episodeId] = parsed;
          _availableIds.add(episodeId);
          notifyListeners();
          return parsed;
        }
      } catch (_) {}
    }

    // 2. Check optional bundled asset (assets/transcripts/<episodeId>.json)
    try {
      final raw = await rootBundle.loadString('assets/transcripts/$episodeId.json');
      final parsed = EpisodeTranscript.fromWhisperJson(episodeId, raw);
      if (!parsed.isEmpty) {
        _cache[episodeId] = parsed;
        _availableIds.add(episodeId);
        notifyListeners();
        return parsed;
      }
    } catch (_) {
      // No bundled asset for this episode
    }

    return null;
  }

  Future<void> saveTranscript(EpisodeTranscript transcript) async {
    await init();
    final file = File(_filePathFor(transcript.episodeId));
    await file.writeAsString(transcript.toJsonString());
    _cache[transcript.episodeId] = transcript;
    _availableIds.add(transcript.episodeId);
    notifyListeners();
  }

  Future<void> deleteTranscript(String episodeId) async {
    await init();
    final file = File(_filePathFor(episodeId));
    if (await file.exists()) {
      await file.delete();
    }
    _cache.remove(episodeId);
    _availableIds.remove(episodeId);
    notifyListeners();
  }

  Future<void> nudgeOffset(String episodeId, int deltaMs) async {
    final current = await loadTranscript(episodeId);
    if (current == null) return;
    final updated = current.copyWith(offsetMs: current.offsetMs + deltaMs);
    await saveTranscript(updated);
  }

  /// Imports a .json (Whisper), .srt, or .vtt transcript file from device storage.
  Future<EpisodeTranscript?> importFromFile(String episodeId) async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json', 'srt', 'vtt', 'txt'],
    );
    if (files.isEmpty) return null;

    final picked = files.first;
    final ext = (picked.extension ?? '').toLowerCase();
    final bytes = await picked.readAsBytes();
    final content = utf8.decode(bytes, allowMalformed: true);

    EpisodeTranscript parsed;
    if (ext == 'json') {
      parsed = EpisodeTranscript.fromWhisperJson(episodeId, content);
    } else if (ext == 'srt' || ext == 'vtt') {
      parsed = EpisodeTranscript.fromSrtOrVtt(episodeId, content, source: ext);
    } else {
      parsed = EpisodeTranscript.fromPlainText(
        episodeId,
        content,
        const Duration(minutes: 30),
      );
    }

    if (parsed.isEmpty) {
      throw const FormatException('No transcript segments found in the selected file.');
    }

    await saveTranscript(parsed);
    return parsed;
  }

  /// Builds a live-synced transcript from pasted plain text (e.g. copied from innerfrench.com).
  Future<EpisodeTranscript> savePastedText(
    Episode episode,
    String plainText,
    Duration? actualDuration,
  ) async {
    final duration = (actualDuration != null && actualDuration.inSeconds > 10)
        ? actualDuration
        : episode.duration;
    final transcript = EpisodeTranscript.fromPlainText(
      episode.id,
      plainText,
      duration,
    );
    if (transcript.isEmpty) {
      throw const FormatException('Please paste some transcript text first.');
    }
    await saveTranscript(transcript);
    return transcript;
  }

  /// Auto-transcribes an episode using an OpenAI/Groq-compatible Whisper endpoint
  /// (or a local faster-whisper HTTP server) and stores exact word-level timestamps.
  Future<EpisodeTranscript> transcribeViaWhisperApi({
    required Episode episode,
    required DownloadService downloads,
    required ProgressService progress,
  }) async {
    await init();
    final endpoint = progress.whisperApiUrl;
    final apiKey = progress.whisperApiKey;
    final model = progress.whisperModel;

    if (endpoint.isEmpty) {
      throw Exception('Configure a Whisper endpoint in Settings first.');
    }
    final isLocal = endpoint.contains('127.0.0.1') ||
        endpoint.contains('localhost') ||
        endpoint.contains('10.0.2.2');
    if (!isLocal && apiKey.isEmpty) {
      throw Exception(
        'Add your Groq / OpenAI API key in Settings (or point to a local faster-whisper server).',
      );
    }

    _transcribingIds.add(episode.id);
    notifyListeners();

    try {
      // Ensure the audio file is downloaded locally first
      if (!downloads.isDownloaded(episode.id)) {
        await downloads.downloadEpisode(episode);
      }
      final localPath = downloads.getLocalFilePath(episode.id);
      if (localPath == null) {
        throw Exception('Could not access downloaded audio file.');
      }

      final formData = FormData.fromMap({
        'file': await MultipartFile.fromFile(
          localPath,
          filename: '${episode.id}.mp3',
        ),
        'model': model,
        'language': 'fr',
        'response_format': 'verbose_json',
        'timestamp_granularities[]': ['segment', 'word'],
      });

      final headers = <String, dynamic>{};
      if (apiKey.isNotEmpty) {
        headers['Authorization'] = 'Bearer $apiKey';
      }

      final response = await _dio.post<dynamic>(
        endpoint,
        data: formData,
        options: Options(headers: headers, responseType: ResponseType.plain),
      );

      final rawJson = response.data is String
          ? response.data as String
          : jsonEncode(response.data);

      final parsed = EpisodeTranscript.fromWhisperJson(episode.id, rawJson);
      if (parsed.isEmpty) {
        throw Exception('Whisper returned an empty transcript.');
      }
      await saveTranscript(parsed);
      return parsed;
    } finally {
      _transcribingIds.remove(episode.id);
      notifyListeners();
    }
  }
}
