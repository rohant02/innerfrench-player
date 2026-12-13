import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

class AppReleaseInfo {
  final String tagName;
  final String version;
  final String title;
  final String releaseNotes;
  final String apkDownloadUrl;
  final String apkFileName;
  final int apkSizeBytes;
  final String htmlUrl;

  const AppReleaseInfo({
    required this.tagName,
    required this.version,
    required this.title,
    required this.releaseNotes,
    required this.apkDownloadUrl,
    required this.apkFileName,
    required this.apkSizeBytes,
    required this.htmlUrl,
  });

  String get sizeLabel {
    if (apkSizeBytes <= 0) return '';
    final mb = apkSizeBytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }
}

enum UpdateStatus {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  readyToInstall,
  needsPermission,
  error,
}

class UpdateService extends ChangeNotifier {
  static const String latestReleaseApi =
      'https://api.github.com/repos/rohant02/innerfrench-player/releases/latest';
  static const MethodChannel _channel =
      MethodChannel('com.example.innerfrench_player/updater');

  final Dio _dio;

  UpdateService({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(minutes: 3),
                headers: const {
                  'Accept': 'application/vnd.github+json',
                },
              ),
            );

  String _currentVersion = '1.0.0';
  int _currentBuildNumber = 1;
  UpdateStatus _status = UpdateStatus.idle;
  AppReleaseInfo? _availableRelease;
  double _downloadProgress = 0.0;
  String? _downloadedApkPath;
  String? _statusMessage;

  String get currentVersion => _currentVersion;
  int get currentBuildNumber => _currentBuildNumber;
  UpdateStatus get status => _status;
  AppReleaseInfo? get availableRelease => _availableRelease;
  double get downloadProgress => _downloadProgress;
  String? get downloadedApkPath => _downloadedApkPath;
  String? get statusMessage => _statusMessage;

  bool get hasUpdate =>
      _availableRelease != null &&
      (_status == UpdateStatus.available ||
          _status == UpdateStatus.downloading ||
          _status == UpdateStatus.readyToInstall ||
          _status == UpdateStatus.needsPermission);

  Future<void> init() async {
    try {
      final info =
          await _channel.invokeMapMethod<String, dynamic>('getAppVersion');
      if (info != null) {
        final name = (info['versionName'] as String? ?? '').trim();
        final code = info['versionCode'];
        if (name.isNotEmpty) _currentVersion = name;
        if (code is int) _currentBuildNumber = code;
      }
    } catch (_) {
      // Non-Android or test environment
    }
  }

  /// Compares two semantic version strings (e.g. "v1.2.0" vs "1.1.3+5").
  /// Returns > 0 if [a] > [b], < 0 if [a] < [b], 0 if equal.
  static int compareVersions(String a, String b) {
    List<int> parseParts(String raw) {
      var clean = raw.trim();
      if (clean.startsWith('v') || clean.startsWith('V')) {
        clean = clean.substring(1);
      }
      final plusIdx = clean.indexOf('+');
      if (plusIdx != -1) clean = clean.substring(0, plusIdx);
      final dashIdx = clean.indexOf('-');
      if (dashIdx != -1) clean = clean.substring(0, dashIdx);
      return clean
          .split('.')
          .map((p) => int.tryParse(p.trim()) ?? 0)
          .toList();
    }

    final pa = parseParts(a);
    final pb = parseParts(b);
    final len = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < len; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }

  /// Parses GitHub's `/releases/latest` JSON payload into [AppReleaseInfo].
  static AppReleaseInfo? parseLatestReleaseJson(dynamic raw) {
    final dynamic decoded = raw is String ? jsonDecode(raw) : raw;
    if (decoded is! Map<String, dynamic>) return null;
    if (decoded['draft'] == true || decoded['prerelease'] == true) {
      return null;
    }

    final tagName = (decoded['tag_name'] as String? ?? '').trim();
    if (tagName.isEmpty) return null;
    final version = tagName.startsWith('v') || tagName.startsWith('V')
        ? tagName.substring(1)
        : tagName;

    final assets = decoded['assets'];
    if (assets is! List) return null;

    Map<String, dynamic>? apkAsset;
    for (final item in assets) {
      if (item is Map<String, dynamic>) {
        final name = (item['name'] as String? ?? '').toLowerCase();
        if (name.endsWith('.apk')) {
          apkAsset = item;
          break;
        }
      }
    }
    if (apkAsset == null) return null;

    final downloadUrl =
        (apkAsset['browser_download_url'] as String? ?? '').trim();
    if (downloadUrl.isEmpty) return null;

    return AppReleaseInfo(
      tagName: tagName,
      version: version,
      title: (decoded['name'] as String? ?? tagName).trim(),
      releaseNotes: (decoded['body'] as String? ?? '').trim(),
      apkDownloadUrl: downloadUrl,
      apkFileName: (apkAsset['name'] as String? ?? 'app-release.apk').trim(),
      apkSizeBytes: (apkAsset['size'] as num?)?.toInt() ?? 0,
      htmlUrl: (decoded['html_url'] as String? ?? '').trim(),
    );
  }

  Future<void> checkForUpdate({bool silent = false}) async {
    await init();
    if (!silent) {
      _status = UpdateStatus.checking;
      _statusMessage = null;
      notifyListeners();
    }

    try {
      final response = await _dio.get<dynamic>(
        latestReleaseApi,
        options: Options(responseType: ResponseType.plain),
      );
      final release = parseLatestReleaseJson(response.data);
      if (release == null) {
        if (!silent) {
          _status = UpdateStatus.upToDate;
          _statusMessage = 'You are on the latest version (v$_currentVersion).';
          notifyListeners();
        }
        return;
      }

      if (compareVersions(release.version, _currentVersion) > 0) {
        _availableRelease = release;
        _status = UpdateStatus.available;
        _statusMessage = 'Version ${release.version} is available.';
        notifyListeners();
      } else if (!silent) {
        _availableRelease = null;
        _status = UpdateStatus.upToDate;
        _statusMessage = 'You are on the latest version (v$_currentVersion).';
        notifyListeners();
      }
    } on DioException catch (e) {
      if (!silent) {
        _status = UpdateStatus.error;
        if (e.response?.statusCode == 404) {
          _statusMessage = 'No GitHub Releases published yet.';
        } else {
          _statusMessage = 'Could not check for updates: ${e.message ?? e.type.name}';
        }
        notifyListeners();
      }
    } catch (e) {
      if (!silent) {
        _status = UpdateStatus.error;
        _statusMessage = 'Update check failed: $e';
        notifyListeners();
      }
    }
  }

  Future<void> downloadAndInstall() async {
    final release = _availableRelease;
    if (release == null) return;

    // If already downloaded, just trigger install again
    if (_downloadedApkPath != null && await File(_downloadedApkPath!).exists()) {
      await _triggerInstall(_downloadedApkPath!);
      return;
    }

    _status = UpdateStatus.downloading;
    _downloadProgress = 0.0;
    _statusMessage = 'Downloading ${release.apkFileName}...';
    notifyListeners();

    try {
      final tempDir = await getTemporaryDirectory();
      final updatesDir =
          Directory('${tempDir.path}${Platform.pathSeparator}updates');
      if (!await updatesDir.exists()) {
        await updatesDir.create(recursive: true);
      }

      final destPath =
          '${updatesDir.path}${Platform.pathSeparator}${release.apkFileName}';
      final partPath = '$destPath.part';

      await _dio.download(
        release.apkDownloadUrl,
        partPath,
        deleteOnError: true,
        onReceiveProgress: (received, total) {
          final denom = total > 0 ? total : release.apkSizeBytes;
          if (denom > 0) {
            final pct = (received / denom).clamp(0.0, 1.0);
            if ((pct - _downloadProgress).abs() >= 0.02 || pct >= 0.99) {
              _downloadProgress = pct;
              notifyListeners();
            }
          }
        },
      );

      final partFile = File(partPath);
      if (await partFile.exists()) {
        final destFile = File(destPath);
        if (await destFile.exists()) await destFile.delete();
        await partFile.rename(destPath);
      }

      _downloadedApkPath = destPath;
      await _triggerInstall(destPath);
    } catch (e) {
      _status = UpdateStatus.error;
      _statusMessage = 'Download failed: $e';
      notifyListeners();
    }
  }

  Future<void> _triggerInstall(String apkPath) async {
    try {
      final result = await _channel.invokeMethod<String>(
        'installApk',
        {'path': apkPath},
      );
      if (result == 'needs_permission') {
        _status = UpdateStatus.needsPermission;
        _statusMessage =
            'Allow "Install unknown apps" in Android Settings, then tap Install Update again.';
      } else {
        _status = UpdateStatus.readyToInstall;
        _statusMessage = 'Installer opened. Tap Install to finish updating.';
      }
    } catch (e) {
      _status = UpdateStatus.error;
      _statusMessage = 'Could not launch installer: $e';
    }
    notifyListeners();
  }
}
