import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/episode.dart';

enum DownloadStatus { notDownloaded, downloading, downloaded }

class DownloadService extends ChangeNotifier {
  final Dio _dio = Dio();
  final Set<String> _downloadedIds = {};
  final Map<String, double> _progress = {};
  final Map<String, CancelToken> _cancelTokens = {};
  final Map<String, int> _fileSizes = {};

  late Directory _episodesDir;
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    final docs = await getApplicationDocumentsDirectory();
    _episodesDir = Directory('${docs.path}${Platform.pathSeparator}episodes');
    if (!await _episodesDir.exists()) {
      await _episodesDir.create(recursive: true);
    }
    await _scanExistingFiles();
    _initialized = true;
    notifyListeners();
  }

  Future<void> _scanExistingFiles() async {
    _downloadedIds.clear();
    _fileSizes.clear();
    if (!await _episodesDir.exists()) return;
    await for (final entity in _episodesDir.list()) {
      if (entity is File && entity.path.endsWith('.mp3')) {
        final name = entity.uri.pathSegments.last;
        final id = name.substring(0, name.length - 4);
        final size = await entity.length();
        if (size > 0) {
          _downloadedIds.add(id);
          _fileSizes[id] = size;
        }
      }
    }
  }

  String _filePathFor(String episodeId) =>
      '${_episodesDir.path}${Platform.pathSeparator}$episodeId.mp3';

  String? getLocalFilePath(String episodeId) {
    if (!_initialized || !_downloadedIds.contains(episodeId)) return null;
    final file = File(_filePathFor(episodeId));
    return file.existsSync() ? file.path : null;
  }

  DownloadStatus statusOf(String episodeId) {
    if (_progress.containsKey(episodeId)) return DownloadStatus.downloading;
    if (_downloadedIds.contains(episodeId)) return DownloadStatus.downloaded;
    return DownloadStatus.notDownloaded;
  }

  double progressOf(String episodeId) => _progress[episodeId] ?? 0.0;

  bool isDownloaded(String episodeId) => _downloadedIds.contains(episodeId);

  int get downloadedCount => _downloadedIds.length;

  int get totalDownloadedBytes =>
      _fileSizes.values.fold<int>(0, (sum, s) => sum + s);

  String get formattedStorageUsed {
    final bytes = totalDownloadedBytes;
    if (bytes <= 0) return '0 MB';
    final mb = bytes / (1024 * 1024);
    if (mb >= 1024) {
      return '${(mb / 1024).toStringAsFixed(2)} GB';
    }
    return '${mb.toStringAsFixed(1)} MB';
  }

  Future<void> downloadEpisode(Episode episode) async {
    await init();
    if (_progress.containsKey(episode.id) || _downloadedIds.contains(episode.id)) {
      return;
    }

    final finalPath = _filePathFor(episode.id);
    final tempPath = '$finalPath.part';
    final cancelToken = CancelToken();

    _cancelTokens[episode.id] = cancelToken;
    _progress[episode.id] = 0.01;
    notifyListeners();

    try {
      await _dio.download(
        episode.audioUrl,
        tempPath,
        cancelToken: cancelToken,
        deleteOnError: true,
        onReceiveProgress: (received, total) {
          final denominator = total > 0 ? total : episode.fileSizeBytes;
          if (denominator > 0) {
            final pct = (received / denominator).clamp(0.01, 0.99);
            if ((pct - (_progress[episode.id] ?? 0)).abs() >= 0.01) {
              _progress[episode.id] = pct;
              notifyListeners();
            }
          }
        },
      );

      final tempFile = File(tempPath);
      if (await tempFile.exists()) {
        final targetFile = File(finalPath);
        if (await targetFile.exists()) {
          await targetFile.delete();
        }
        await tempFile.rename(finalPath);
        _downloadedIds.add(episode.id);
        _fileSizes[episode.id] = await File(finalPath).length();
      }
    } on DioException catch (e) {
      await _cleanupTemp(tempPath);
      if (!CancelToken.isCancel(e)) {
        rethrow;
      }
    } catch (_) {
      await _cleanupTemp(tempPath);
      rethrow;
    } finally {
      _progress.remove(episode.id);
      _cancelTokens.remove(episode.id);
      notifyListeners();
    }
  }

  void cancelDownload(String episodeId) {
    _cancelTokens[episodeId]?.cancel('User cancelled download');
  }

  Future<void> deleteDownload(String episodeId) async {
    await init();
    final file = File(_filePathFor(episodeId));
    if (await file.exists()) {
      await file.delete();
    }
    _downloadedIds.remove(episodeId);
    _fileSizes.remove(episodeId);
    notifyListeners();
  }

  Future<void> clearAllDownloads() async {
    await init();
    for (final token in _cancelTokens.values) {
      token.cancel('Clearing all downloads');
    }
    if (await _episodesDir.exists()) {
      await for (final entity in _episodesDir.list()) {
        if (entity is File) {
          await entity.delete();
        }
      }
    }
    _downloadedIds.clear();
    _fileSizes.clear();
    _progress.clear();
    _cancelTokens.clear();
    notifyListeners();
  }

  Future<void> _cleanupTemp(String tempPath) async {
    final f = File(tempPath);
    if (await f.exists()) {
      await f.delete();
    }
  }
}
