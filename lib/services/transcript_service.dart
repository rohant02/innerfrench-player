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
import 'mp3_chunker.dart';
import 'progress_service.dart';

enum TranscriptionStage {
  downloading,
  preparing,
  uploading,
  transcribing,
  saving,
  completed,
  cancelled,
  error,
}

class TranscriptionJobState {
  final String episodeId;
  final TranscriptionStage stage;
  final String stageLabel;
  final double? progress; // 0.0..1.0 when determinate, null when indeterminate
  final int currentChunk; // 1-based while running
  final int totalChunks;
  final int completedChunks;
  final int fileSizeBytes;
  final List<String> logLines;
  final String? errorMessage;
  final String? errorDetails;

  const TranscriptionJobState({
    required this.episodeId,
    required this.stage,
    required this.stageLabel,
    this.progress,
    this.currentChunk = 0,
    this.totalChunks = 1,
    this.completedChunks = 0,
    this.fileSizeBytes = 0,
    this.logLines = const [],
    this.errorMessage,
    this.errorDetails,
  });

  bool get isActive =>
      stage == TranscriptionStage.downloading ||
      stage == TranscriptionStage.preparing ||
      stage == TranscriptionStage.uploading ||
      stage == TranscriptionStage.transcribing ||
      stage == TranscriptionStage.saving;

  bool get isError => stage == TranscriptionStage.error;

  String get stepSummary {
    if (totalChunks > 1 && currentChunk > 0) {
      return 'Part $currentChunk/$totalChunks • $stageLabel';
    }
    return stageLabel;
  }

  String get copyableDiagnostics {
    final buf = StringBuffer()
      ..writeln('Episode: $episodeId')
      ..writeln('Stage: ${stage.name} ($stageLabel)')
      ..writeln(
        'Chunks: completed $completedChunks / $totalChunks (active: $currentChunk)',
      );
    if (fileSizeBytes > 0) {
      buf.writeln(
        'File size: ${(fileSizeBytes / (1024 * 1024)).toStringAsFixed(2)} MB',
      );
    }
    if (errorMessage != null) {
      buf.writeln('Error: $errorMessage');
    }
    if (errorDetails != null && errorDetails!.isNotEmpty) {
      buf.writeln('Details: $errorDetails');
    }
    if (logLines.isNotEmpty) {
      buf.writeln('\nStep trace:');
      for (final line in logLines) {
        buf.writeln('  $line');
      }
    }
    return buf.toString().trim();
  }

  TranscriptionJobState copyWith({
    TranscriptionStage? stage,
    String? stageLabel,
    double? progress,
    bool clearProgress = false,
    int? currentChunk,
    int? totalChunks,
    int? completedChunks,
    int? fileSizeBytes,
    List<String>? logLines,
    String? errorMessage,
    String? errorDetails,
  }) {
    return TranscriptionJobState(
      episodeId: episodeId,
      stage: stage ?? this.stage,
      stageLabel: stageLabel ?? this.stageLabel,
      progress: clearProgress ? null : (progress ?? this.progress),
      currentChunk: currentChunk ?? this.currentChunk,
      totalChunks: totalChunks ?? this.totalChunks,
      completedChunks: completedChunks ?? this.completedChunks,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      logLines: logLines ?? this.logLines,
      errorMessage: errorMessage ?? this.errorMessage,
      errorDetails: errorDetails ?? this.errorDetails,
    );
  }
}

class FormattedWhisperError {
  final String message;
  final String details;

  const FormattedWhisperError({
    required this.message,
    required this.details,
  });
}

class WhisperConnectionResult {
  final bool ok;
  final String title;
  final String details;
  final int latencyMs;

  const WhisperConnectionResult({
    required this.ok,
    required this.title,
    required this.details,
    required this.latencyMs,
  });
}

class _BackgroundTranscribeTask {
  final Episode episode;
  final DownloadService downloads;
  final ProgressService progress;

  const _BackgroundTranscribeTask({
    required this.episode,
    required this.downloads,
    required this.progress,
  });
}

class TranscriptService extends ChangeNotifier {
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 30),
      sendTimeout: const Duration(minutes: 4),
      receiveTimeout: const Duration(minutes: 6),
    ),
  );

  final Map<String, EpisodeTranscript> _cache = {};
  final Set<String> _availableIds = {};
  final Map<String, TranscriptionJobState> _jobs = {};
  final Map<String, CancelToken> _cancelTokens = {};
  final Set<String> _cancelledEpisodes = {};

  final List<_BackgroundTranscribeTask> _bgQueue = [];
  final Set<String> _bgQueuedIds = {};
  bool _bgWorkerRunning = false;
  String? _bgActiveEpisodeId;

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

  bool isTranscribing(String episodeId) => _jobs[episodeId]?.isActive ?? false;

  bool isQueuedForBackgroundTranscription(String episodeId) =>
      _bgQueuedIds.contains(episodeId) || _bgActiveEpisodeId == episodeId;

  int get backgroundQueueCount =>
      _bgQueue.length + (_bgActiveEpisodeId != null ? 1 : 0);

  String? get activeBackgroundEpisodeId => _bgActiveEpisodeId;

  TranscriptionJobState? jobStateOf(String episodeId) => _jobs[episodeId];

  EpisodeTranscript? getLoadedTranscript(String episodeId) => _cache[episodeId];

  void dismissJobStatus(String episodeId) {
    final job = _jobs[episodeId];
    if (job != null && !job.isActive) {
      _jobs.remove(episodeId);
      notifyListeners();
    }
  }

  void cancelTranscription(String episodeId) {
    _bgQueue.removeWhere((t) => t.episode.id == episodeId);
    _bgQueuedIds.remove(episodeId);
    _cancelledEpisodes.add(episodeId);
    final token = _cancelTokens[episodeId];
    if (token != null && !token.isCancelled) {
      token.cancel('Cancelled by user');
    }
    final current = _jobs[episodeId];
    if (current != null && current.isActive) {
      _updateJob(
        current.copyWith(
          stage: TranscriptionStage.cancelled,
          stageLabel: current.completedChunks > 0
              ? 'Stopped after part ${current.completedChunks}/${current.totalChunks} (saved locally).'
              : 'Transcription cancelled.',
          clearProgress: true,
          logLines: [...current.logLines, 'Cancelled by user.'],
        ),
      );
    }
  }

  void _updateJob(TranscriptionJobState state) {
    _jobs[state.episodeId] = state;
    notifyListeners();
  }

  Future<EpisodeTranscript?> loadTranscript(String episodeId) async {
    await init();
    if (_cache.containsKey(episodeId)) return _cache[episodeId];

    // 1. Check local app storage (user imported, pasted, transcribed, or adb-pushed JSON)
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
      } catch (e) {
        debugPrint('TranscriptService: failed to parse saved $episodeId.json: $e');
      }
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
    _jobs.remove(episodeId);
    notifyListeners();
  }

  Future<void> nudgeOffset(String episodeId, int deltaMs) async {
    final current = await loadTranscript(episodeId);
    if (current == null) return;
    final updated = current.copyWith(offsetMs: current.offsetMs + deltaMs);
    await saveTranscript(updated);
  }

  Future<void> setOffset(String episodeId, int offsetMs) async {
    final current = await loadTranscript(episodeId);
    if (current == null) return;
    final updated = current.copyWith(offsetMs: offsetMs);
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

  /// Tests connectivity and authentication against the configured Whisper API
  /// without consuming transcription tokens (uses GET /models when applicable).
  Future<WhisperConnectionResult> testWhisperEndpoint({
    required String url,
    required String apiKey,
    required String model,
  }) async {
    final trimmedUrl = url.trim();
    final trimmedKey = apiKey.trim();
    final trimmedModel = model.trim();

    if (trimmedUrl.isEmpty) {
      return const WhisperConnectionResult(
        ok: false,
        title: 'Endpoint URL is empty',
        details: 'Choose Groq, OpenAI, or enter your Whisper server URL first.',
        latencyMs: 0,
      );
    }

    final uri = Uri.tryParse(trimmedUrl);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      return WhisperConnectionResult(
        ok: false,
        title: 'Invalid Endpoint URL',
        details: 'Could not parse "$trimmedUrl". Include https:// or http://.',
        latencyMs: 0,
      );
    }

    final isLocal = _isLocalHost(uri.host);
    if (!isLocal && trimmedKey.isEmpty) {
      return WhisperConnectionResult(
        ok: false,
        title: 'API key missing',
        details: 'Enter your API key for ${uri.host} before testing.',
        latencyMs: 0,
      );
    }

    // Derive /v1/models check URL for OpenAI/Groq-compatible transcription endpoints
    String probeUrl = trimmedUrl;
    final audioIdx = trimmedUrl.indexOf('/audio/transcriptions');
    if (audioIdx != -1) {
      probeUrl = '${trimmedUrl.substring(0, audioIdx)}/models';
    }

    final headers = <String, dynamic>{};
    if (trimmedKey.isNotEmpty) {
      headers['Authorization'] = 'Bearer $trimmedKey';
    }

    final sw = Stopwatch()..start();
    try {
      final res = await _dio.get<dynamic>(
        probeUrl,
        options: Options(
          headers: headers,
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 15),
          validateStatus: (code) => code != null && code < 500,
        ),
      );
      sw.stop();
      final status = res.statusCode ?? 0;

      if (status == 200) {
        var modelInfo = 'Auth verified on ${uri.host} (${sw.elapsedMilliseconds} ms).';
        if (res.data is Map && (res.data as Map)['data'] is List && trimmedModel.isNotEmpty) {
          final models = ((res.data as Map)['data'] as List)
              .whereType<Map>()
              .map((m) => m['id']?.toString() ?? '')
              .toSet();
          if (models.isNotEmpty) {
            if (models.contains(trimmedModel)) {
              modelInfo =
                  'Connected to ${uri.host} (${sw.elapsedMilliseconds} ms). Model "$trimmedModel" is available.';
            } else {
              final whisperChoices = models
                  .where((m) => m.toLowerCase().contains('whisper'))
                  .take(4)
                  .join(', ');
              return WhisperConnectionResult(
                ok: false,
                title: 'API key works, but model "$trimmedModel" was not found',
                details: whisperChoices.isNotEmpty
                    ? 'Available Whisper models on ${uri.host}: $whisperChoices'
                    : 'Double-check the model name for ${uri.host}.',
                latencyMs: sw.elapsedMilliseconds,
              );
            }
          }
        }
        return WhisperConnectionResult(
          ok: true,
          title: 'Connection & API key verified',
          details: modelInfo,
          latencyMs: sw.elapsedMilliseconds,
        );
      }

      if (status == 401 || status == 403) {
        return WhisperConnectionResult(
          ok: false,
          title: 'Authentication failed (HTTP $status)',
          details:
              'The server rejected your API key on ${uri.host}. Check for extra spaces or an expired key.\n${_extractServerMessage(res.data)}',
          latencyMs: sw.elapsedMilliseconds,
        );
      }

      if (isLocal && (status == 404 || status == 405)) {
        return WhisperConnectionResult(
          ok: true,
          title: 'Local server reachable (HTTP $status on /models)',
          details:
              '${uri.host}:${uri.port} responded in ${sw.elapsedMilliseconds} ms (some local Whisper servers only expose POST /audio/transcriptions).',
          latencyMs: sw.elapsedMilliseconds,
        );
      }

      return WhisperConnectionResult(
        ok: false,
        title: 'Unexpected response (HTTP $status)',
        details: '${uri.host} returned HTTP $status: ${_extractServerMessage(res.data)}',
        latencyMs: sw.elapsedMilliseconds,
      );
    } catch (e) {
      sw.stop();
      final formatted = formatWhisperError(e, endpoint: probeUrl);
      return WhisperConnectionResult(
        ok: false,
        title: formatted.message,
        details: formatted.details,
        latencyMs: sw.elapsedMilliseconds,
      );
    }
  }

  /// Auto-transcribes an episode using an OpenAI/Groq-compatible Whisper endpoint
  /// (or a local faster-whisper HTTP server), automatically splitting MP3s >18 MB
  /// on exact MPEG frame boundaries and saving each completed chunk progressively
  /// so the user can start reading live after Chunk 1 finishes.
  Future<EpisodeTranscript?> transcribeViaWhisperApi({
    required Episode episode,
    required DownloadService downloads,
    required ProgressService progress,
  }) async {
    await init();
    final endpoint = progress.whisperApiUrl.trim();
    final apiKey = progress.whisperApiKey.trim();
    final model = progress.whisperModel.trim();
    final uri = Uri.tryParse(endpoint);
    final hostLabel = uri?.host.isNotEmpty == true ? uri!.host : endpoint;

    if (endpoint.isEmpty || uri == null || !uri.hasScheme) {
      _updateJob(
        TranscriptionJobState(
          episodeId: episode.id,
          stage: TranscriptionStage.error,
          stageLabel: 'Configuration required',
          errorMessage: 'Configure a valid Whisper endpoint URL in Settings first.',
          errorDetails: 'Current endpoint: "$endpoint"',
          logLines: const ['Failed: Whisper endpoint URL is missing or invalid.'],
        ),
      );
      return null;
    }

    final isLocal = _isLocalHost(uri.host);
    if (!isLocal && apiKey.isEmpty) {
      _updateJob(
        TranscriptionJobState(
          episodeId: episode.id,
          stage: TranscriptionStage.error,
          stageLabel: 'API key missing',
          errorMessage:
              'Add your Groq / OpenAI API key in Settings (or point to a local faster-whisper server).',
          errorDetails: 'Endpoint $hostLabel requires an Authorization Bearer token.',
          logLines: ['Failed: No API key configured for $hostLabel.'],
        ),
      );
      return null;
    }

    _cancelledEpisodes.remove(episode.id);
    final cancelToken = CancelToken();
    _cancelTokens[episode.id] = cancelToken;

    final logs = <String>['Target: $hostLabel • model "$model"'];
    Mp3ChunkPlan? chunkPlan;
    VoidCallback? downloadListener;

    void setStage({
      required TranscriptionStage stage,
      required String label,
      double? prog,
      bool clearProgress = false,
      int? currentChunk,
      int? totalChunks,
      int? completedChunks,
      int? fileSizeBytes,
      String? logEntry,
    }) {
      if (logEntry != null) logs.add(logEntry);
      final prev = _jobs[episode.id];
      _updateJob(
        TranscriptionJobState(
          episodeId: episode.id,
          stage: stage,
          stageLabel: label,
          progress: clearProgress ? null : (prog ?? prev?.progress),
          currentChunk: currentChunk ?? prev?.currentChunk ?? 0,
          totalChunks: totalChunks ?? prev?.totalChunks ?? 1,
          completedChunks: completedChunks ?? prev?.completedChunks ?? 0,
          fileSizeBytes: fileSizeBytes ?? prev?.fileSizeBytes ?? 0,
          logLines: List<String>.unmodifiable(logs),
        ),
      );
    }

    try {
      // Stage 1: Ensure episode MP3 is downloaded locally
      if (!downloads.isDownloaded(episode.id)) {
        setStage(
          stage: TranscriptionStage.downloading,
          label: 'Downloading episode audio...',
          prog: 0.0,
          logEntry: 'Step 1: Downloading ${episode.badgeLabel} MP3 locally...',
        );
        downloadListener = () {
          if (_cancelledEpisodes.contains(episode.id)) return;
          final p = downloads.progressOf(episode.id);
          final pct = (p * 100).round();
          setStage(
            stage: TranscriptionStage.downloading,
            label: 'Downloading audio ($pct%)...',
            prog: p,
          );
        };
        downloads.addListener(downloadListener);
        try {
          await downloads.downloadEpisode(episode);
        } finally {
          downloads.removeListener(downloadListener);
          downloadListener = null;
        }
        logs.add('Step 1 done: Audio downloaded.');
      } else {
        logs.add('Step 1: Using already-downloaded offline MP3.');
      }

      if (_cancelledEpisodes.contains(episode.id)) return null;

      final localPath = downloads.getLocalFilePath(episode.id);
      if (localPath == null || !await File(localPath).exists()) {
        throw Exception('Could not access downloaded audio file on device.');
      }

      // Stage 2: Check size & split into <=18 MB frame-aligned chunks if needed
      final fileSize = await File(localPath).length();
      final sizeMb = (fileSize / (1024 * 1024)).toStringAsFixed(1);
      setStage(
        stage: TranscriptionStage.preparing,
        label: fileSize > kDefaultMaxWhisperChunkBytes
            ? 'Splitting $sizeMb MB MP3 into frame-aligned chunks...'
            : 'Preparing $sizeMb MB audio file...',
        clearProgress: true,
        fileSizeBytes: fileSize,
        logEntry: 'Step 2: Audio size is $sizeMb MB.',
      );

      final tempRoot = await getTemporaryDirectory();
      chunkPlan = await Mp3Chunker.prepareChunks(
        sourceFilePath: localPath,
        episodeId: episode.id,
        tempRootDir: tempRoot,
        maxChunkBytes: kDefaultMaxWhisperChunkBytes,
      );

      final totalChunks = chunkPlan.chunks.length;
      if (chunkPlan.wasSplit) {
        logs.add(
          'Step 2 done: Split into $totalChunks frame-aligned MP3 parts (each ≤18 MB).',
        );
      } else {
        logs.add('Step 2 done: Single upload ($sizeMb MB, under 25 MB API cap).');
      }

      // Stage 3..5: Upload & transcribe chunk by chunk, saving progressively!
      final completedTranscripts = <EpisodeTranscript>[];
      var lastTailPrompt = '';
      EpisodeTranscript? latestMerged;

      for (final chunk in chunkPlan.chunks) {
        if (_cancelledEpisodes.contains(episode.id) || cancelToken.isCancelled) {
          break;
        }

        final partNum = chunk.index + 1;
        final offsetLabel = _formatMs(chunk.startOffsetMs);
        setStage(
          stage: TranscriptionStage.uploading,
          label: 'Uploading ${chunk.sizeMbLabel} to $hostLabel (0%)...',
          prog: 0.0,
          currentChunk: partNum,
          totalChunks: totalChunks,
          completedChunks: completedTranscripts.length,
          logEntry:
              'Part $partNum/$totalChunks: Uploading ${chunk.sizeMbLabel} (starts at $offsetLabel)...',
        );

        final rawJson = await _postWhisperChunk(
          endpoint: endpoint,
          apiKey: apiKey,
          model: model,
          chunk: chunk,
          episodeId: episode.id,
          language: _preferredLanguageFor(episode.source),
          prompt: lastTailPrompt,
          cancelToken: cancelToken,
          onUploadProgress: (sent, total) {
            if (_cancelledEpisodes.contains(episode.id)) return;
            if (total > 0) {
              final frac = (sent / total).clamp(0.0, 1.0);
              final pct = (frac * 100).round();
              if (frac >= 0.999) {
                setStage(
                  stage: TranscriptionStage.transcribing,
                  label: 'Waiting for $hostLabel Whisper...',
                  clearProgress: true,
                  currentChunk: partNum,
                  totalChunks: totalChunks,
                );
              } else {
                setStage(
                  stage: TranscriptionStage.uploading,
                  label: 'Uploading ${chunk.sizeMbLabel} ($pct%)...',
                  prog: frac,
                  currentChunk: partNum,
                  totalChunks: totalChunks,
                );
              }
            }
          },
        );

        if (_cancelledEpisodes.contains(episode.id) || cancelToken.isCancelled) {
          break;
        }

        setStage(
          stage: TranscriptionStage.saving,
          label: 'Parsing & saving timestamps...',
          clearProgress: true,
          currentChunk: partNum,
          totalChunks: totalChunks,
        );

        final parsedChunk = EpisodeTranscript.fromWhisperJson(episode.id, rawJson);
        if (parsedChunk.isEmpty) {
          throw Exception(
            'Whisper returned HTTP 200 but 0 transcript segments for part $partNum/$totalChunks.',
          );
        }

        final shifted = parsedChunk.shiftedBy(chunk.startOffsetMs);
        completedTranscripts.add(shifted);
        lastTailPrompt = shifted.tailPrompt;

        latestMerged = EpisodeTranscript.mergeChunks(
          episode.id,
          completedTranscripts,
          source: 'whisper',
        );
        await saveTranscript(latestMerged);

        logs.add(
          'Part $partNum/$totalChunks saved (${parsedChunk.segments.length} lines, offset +$offsetLabel).',
        );

        if (partNum < totalChunks) {
          setStage(
            stage: TranscriptionStage.uploading,
            label: 'Part $partNum/$totalChunks live! Preparing part ${partNum + 1}/$totalChunks...',
            clearProgress: true,
            currentChunk: partNum + 1,
            totalChunks: totalChunks,
            completedChunks: completedTranscripts.length,
          );
        }
      }

      if (_cancelledEpisodes.contains(episode.id) || cancelToken.isCancelled) {
        _updateJob(
          TranscriptionJobState(
            episodeId: episode.id,
            stage: TranscriptionStage.cancelled,
            stageLabel: completedTranscripts.isNotEmpty
                ? 'Stopped after ${completedTranscripts.length}/$totalChunks parts (saved offline).'
                : 'Transcription cancelled.',
            currentChunk: completedTranscripts.length,
            totalChunks: totalChunks,
            completedChunks: completedTranscripts.length,
            fileSizeBytes: fileSize,
            logLines: List<String>.unmodifiable(logs),
          ),
        );
        return latestMerged;
      }

      if (latestMerged == null || latestMerged.isEmpty) {
        throw Exception('Whisper returned an empty transcript.');
      }

      _updateJob(
        TranscriptionJobState(
          episodeId: episode.id,
          stage: TranscriptionStage.completed,
          stageLabel:
              'Complete! ${latestMerged.segments.length} synced lines saved offline.',
          progress: 1.0,
          currentChunk: totalChunks,
          totalChunks: totalChunks,
          completedChunks: totalChunks,
          fileSizeBytes: fileSize,
          logLines: List<String>.unmodifiable(logs),
        ),
      );
      return latestMerged;
    } catch (e) {
      if (e is DioException && CancelToken.isCancel(e)) {
        return _cache[episode.id];
      }
      if (_cancelledEpisodes.contains(episode.id)) {
        return _cache[episode.id];
      }

      final prev = _jobs[episode.id];
      final formatted = formatWhisperError(
        e,
        endpoint: endpoint,
        fileSizeBytes: prev?.fileSizeBytes,
      );
      logs.add('ERROR at ${prev?.stage.name ?? "start"}: ${formatted.message}');

      _updateJob(
        TranscriptionJobState(
          episodeId: episode.id,
          stage: TranscriptionStage.error,
          stageLabel: 'Failed at ${prev?.stepSummary ?? "transcription"}',
          currentChunk: prev?.currentChunk ?? 0,
          totalChunks: prev?.totalChunks ?? 1,
          completedChunks: prev?.completedChunks ?? 0,
          fileSizeBytes: prev?.fileSizeBytes ?? 0,
          logLines: List<String>.unmodifiable(logs),
          errorMessage: formatted.message,
          errorDetails: formatted.details,
        ),
      );
      return null;
    } finally {
      if (downloadListener != null) {
        downloads.removeListener(downloadListener);
      }
      _cancelTokens.remove(episode.id);
      _cancelledEpisodes.remove(episode.id);
      if (chunkPlan != null) {
        await chunkPlan.cleanup();
      }
    }
  }

  /// Enqueues a downloaded episode for sequential background Whisper transcription
  /// when auto-transcribe is enabled and Whisper is configured.
  bool enqueueBackgroundTranscription({
    required Episode episode,
    required DownloadService downloads,
    required ProgressService progress,
  }) {
    if (!progress.autoTranscribeDownloads || !progress.isWhisperConfigured) {
      return false;
    }
    if (!downloads.isDownloaded(episode.id)) return false;
    if (hasTranscript(episode.id) ||
        isTranscribing(episode.id) ||
        isQueuedForBackgroundTranscription(episode.id)) {
      return false;
    }

    _bgQueuedIds.add(episode.id);
    _bgQueue.add(
      _BackgroundTranscribeTask(
        episode: episode,
        downloads: downloads,
        progress: progress,
      ),
    );
    notifyListeners();
    if (!_bgWorkerRunning) {
      _runBackgroundWorker();
    }
    return true;
  }

  /// Scans [episodes] for downloaded items missing a local transcript and queues
  /// them for sequential background transcription.
  Future<int> syncDownloadedEpisodes({
    required List<Episode> episodes,
    required DownloadService downloads,
    required ProgressService progress,
  }) async {
    await init();
    if (!progress.autoTranscribeDownloads || !progress.isWhisperConfigured) {
      return 0;
    }
    var queued = 0;
    for (final ep in episodes) {
      if (enqueueBackgroundTranscription(
        episode: ep,
        downloads: downloads,
        progress: progress,
      )) {
        queued++;
      }
    }
    return queued;
  }

  Future<void> _runBackgroundWorker() async {
    if (_bgWorkerRunning) return;
    _bgWorkerRunning = true;
    try {
      while (_bgQueue.isNotEmpty) {
        final task = _bgQueue.removeAt(0);
        _bgQueuedIds.remove(task.episode.id);

        if (!task.progress.autoTranscribeDownloads ||
            !task.progress.isWhisperConfigured ||
            !task.downloads.isDownloaded(task.episode.id) ||
            hasTranscript(task.episode.id)) {
          notifyListeners();
          continue;
        }

        _bgActiveEpisodeId = task.episode.id;
        notifyListeners();
        try {
          await transcribeViaWhisperApi(
            episode: task.episode,
            downloads: task.downloads,
            progress: task.progress,
          );
        } catch (e) {
          debugPrint(
            'TranscriptService: background transcription failed for ${task.episode.id}: $e',
          );
        } finally {
          _bgActiveEpisodeId = null;
          notifyListeners();
        }
      }
    } finally {
      _bgWorkerRunning = false;
      _bgActiveEpisodeId = null;
      notifyListeners();
    }
  }

  static String? _preferredLanguageFor(PodcastSource source) {
    // Monolingual French built-in shows benefit from explicit 'fr' hint;
    // other/bilingual shows (e.g. Coffee Break French) use Whisper auto-detect.
    if (source == PodcastSource.innerFrench ||
        source == PodcastSource.liminalFrench) {
      return 'fr';
    }
    return null;
  }

  Future<String> _postWhisperChunk({
    required String endpoint,
    required String apiKey,
    required String model,
    required Mp3Chunk chunk,
    required String episodeId,
    required String? language,
    required String prompt,
    required CancelToken cancelToken,
    required void Function(int sent, int total) onUploadProgress,
  }) async {
    Future<FormData> buildForm({required bool includeGranularities}) async {
      final form = FormData();
      form.files.add(
        MapEntry(
          'file',
          await MultipartFile.fromFile(
            chunk.filePath,
            filename: '${episodeId}_part${chunk.index + 1}.mp3',
          ),
        ),
      );
      form.fields.add(MapEntry('model', model));
      if (language != null && language.isNotEmpty) {
        form.fields.add(MapEntry('language', language));
      }
      form.fields.add(const MapEntry('response_format', 'verbose_json'));
      if (includeGranularities) {
        // Explicitly repeat exact field name expected by Groq & OpenAI Whisper APIs
        form.fields.add(const MapEntry('timestamp_granularities[]', 'segment'));
        form.fields.add(const MapEntry('timestamp_granularities[]', 'word'));
      }
      if (prompt.isNotEmpty) {
        form.fields.add(MapEntry('prompt', prompt));
      }
      return form;
    }

    final headers = <String, dynamic>{};
    if (apiKey.isNotEmpty) {
      headers['Authorization'] = 'Bearer $apiKey';
    }

    try {
      final response = await _dio.post<dynamic>(
        endpoint,
        data: await buildForm(includeGranularities: true),
        cancelToken: cancelToken,
        onSendProgress: onUploadProgress,
        options: Options(headers: headers, responseType: ResponseType.plain),
      );
      return response.data is String
          ? response.data as String
          : jsonEncode(response.data);
    } on DioException catch (e) {
      // Fallback for custom/local servers that return HTTP 400 on timestamp_granularities[]
      final bodyStr = (e.response?.data ?? '').toString().toLowerCase();
      if (e.response?.statusCode == 400 &&
          bodyStr.contains('timestamp_granularities')) {
        final retry = await _dio.post<dynamic>(
          endpoint,
          data: await buildForm(includeGranularities: false),
          cancelToken: cancelToken,
          onSendProgress: onUploadProgress,
          options: Options(headers: headers, responseType: ResponseType.plain),
        );
        return retry.data is String
            ? retry.data as String
            : jsonEncode(retry.data);
      }
      rethrow;
    }
  }

  /// Formats Dio/HTTP/local errors into clear user-facing + diagnostic strings.
  static FormattedWhisperError formatWhisperError(
    Object error, {
    String? endpoint,
    int? fileSizeBytes,
  }) {
    final host = endpoint != null ? (Uri.tryParse(endpoint)?.host ?? endpoint) : 'Whisper API';

    if (error is Mp3ChunkException) {
      return FormattedWhisperError(
        message: error.message,
        details: 'MP3 chunking failed for $host.',
      );
    }

    if (error is DioException) {
      final status = error.response?.statusCode;
      final serverMsg = _extractServerMessage(error.response?.data);
      final rawSnippet = _truncate((error.response?.data ?? '').toString(), 400);

      if (status != null) {
        final summary = switch (status) {
          401 => 'Invalid API key (HTTP 401) on $host. Check your key in Settings.',
          403 => 'Access forbidden (HTTP 403) on $host. Verify API key permissions/billing.',
          404 => 'Endpoint or model not found (HTTP 404) on $host. Check URL & model name.',
          413 =>
            'File rejected as too large (HTTP 413 Payload Too Large) by $host. Try a smaller chunk cap or local faster-whisper.',
          429 =>
            'Rate limit or quota exceeded (HTTP 429) on $host. Wait a moment or check account quota.',
          400 => 'Request rejected (HTTP 400) by $host${serverMsg.isNotEmpty ? ': $serverMsg' : '.'}',
          >= 500 => 'Server error (HTTP $status) on $host. Please retry in a moment.',
          _ => 'HTTP $status from $host${serverMsg.isNotEmpty ? ': $serverMsg' : '.'}',
        };
        final details = [
          'Endpoint: ${endpoint ?? host}',
          'HTTP Status: $status',
          if (fileSizeBytes != null && fileSizeBytes > 0)
            'Episode size: ${(fileSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB',
          if (serverMsg.isNotEmpty) 'Server message: $serverMsg',
          if (rawSnippet.isNotEmpty && rawSnippet != serverMsg) 'Raw response: $rawSnippet',
        ].join('\n');
        return FormattedWhisperError(message: summary, details: details);
      }

      final typeMsg = switch (error.type) {
        DioExceptionType.connectionTimeout =>
          'Connection timed out reaching $host. Check internet or server address.',
        DioExceptionType.sendTimeout =>
          'Upload timed out sending audio to $host. Connection may be slow.',
        DioExceptionType.receiveTimeout =>
          'Timed out waiting for $host to finish transcribing.',
        DioExceptionType.connectionError =>
          'Could not connect to $host. Check internet, Wi-Fi, or local server IP.',
        DioExceptionType.badCertificate =>
          'SSL/TLS certificate error connecting to $host.',
        _ => 'Network error communicating with $host: ${error.message ?? error.type.name}',
      };
      return FormattedWhisperError(
        message: typeMsg,
        details: 'Endpoint: ${endpoint ?? host}\nDioError: ${error.type.name}\n${error.error ?? error.message ?? ''}',
      );
    }

    final clean = error.toString().replaceFirst('Exception: ', '');
    return FormattedWhisperError(
      message: clean,
      details: 'Endpoint: ${endpoint ?? host}\nException: $error',
    );
  }

  static String _extractServerMessage(dynamic data) {
    if (data == null) return '';
    try {
      final decoded = data is String ? jsonDecode(data) : data;
      if (decoded is Map) {
        if (decoded['error'] is Map && decoded['error']['message'] != null) {
          return decoded['error']['message'].toString();
        }
        if (decoded['error'] is String) return decoded['error'] as String;
        if (decoded['detail'] != null) return decoded['detail'].toString();
        if (decoded['message'] != null) return decoded['message'].toString();
      }
    } catch (_) {}
    final raw = data.toString().trim();
    return _truncate(raw, 220);
  }

  static String _truncate(String s, int maxLen) =>
      s.length <= maxLen ? s : '${s.substring(0, maxLen)}…';

  static bool _isLocalHost(String host) {
    final h = host.toLowerCase();
    return h == 'localhost' ||
        h == '127.0.0.1' ||
        h == '10.0.2.2' ||
        h.startsWith('192.168.') ||
        h.startsWith('10.');
  }

  static String _formatMs(int ms) {
    final secs = (ms / 1000).round();
    final mins = secs ~/ 60;
    final rem = secs % 60;
    return '${mins.toString().padLeft(2, '0')}:${rem.toString().padLeft(2, '0')}';
  }
}
