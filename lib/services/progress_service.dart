import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/podcast_source.dart';

class EpisodeProgress {
  final int positionMs;
  final int durationMs;
  final bool completed;

  const EpisodeProgress({
    required this.positionMs,
    required this.durationMs,
    required this.completed,
  });

  double get fraction {
    if (completed) return 1.0;
    if (durationMs <= 0) return 0.0;
    return (positionMs / durationMs).clamp(0.0, 1.0);
  }

  bool get inProgress => !completed && positionMs > 5000;
}

class ProgressService extends ChangeNotifier {
  static const _kThemeModeKey = 'app_theme_mode';
  static const _kLastEpisodeKey = 'last_played_episode_id';
  static const _kSelectedPodcastKey = 'selected_podcast_id';
  static const _kCustomPodcastsKey = 'custom_podcast_sources_v1';
  static const _kWhisperUrlKey = 'whisper_api_url';
  static const _kWhisperKeyKey = 'whisper_api_key';
  static const _kWhisperModelKey = 'whisper_api_model';
  static const _kAutoTranscribeDownloadsKey = 'auto_transcribe_downloads';

  late SharedPreferences _prefs;
  bool _initialized = false;

  ThemeMode _themeMode = ThemeMode.dark;
  ThemeMode get themeMode => _themeMode;

  final List<PodcastSource> _customPodcasts = [];
  List<PodcastSource> get customPodcasts => List.unmodifiable(_customPodcasts);
  List<PodcastSource> get allPodcasts => [
        ...PodcastSource.builtIn,
        ..._customPodcasts,
      ];

  PodcastSource _selectedPodcast = PodcastSource.innerFrench;
  PodcastSource get selectedPodcast => _selectedPodcast;

  Future<void> init() async {
    if (_initialized) return;
    _prefs = await SharedPreferences.getInstance();
    final savedTheme = _prefs.getString(_kThemeModeKey);
    _themeMode = savedTheme == 'light' ? ThemeMode.light : ThemeMode.dark;
    _loadCustomPodcastsFromPrefs();
    _selectedPodcast = PodcastSource.fromId(
      _prefs.getString(_kSelectedPodcastKey),
      all: allPodcasts,
    );
    _initialized = true;
    notifyListeners();
  }

  void _loadCustomPodcastsFromPrefs() {
    _customPodcasts.clear();
    final raw = _prefs.getString(_kCustomPodcastsKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final seenUrls = PodcastSource.builtIn
            .map((p) => normalizeFeedUrl(p.feedUrl))
            .toSet();
        for (final item in decoded) {
          if (item is Map<String, dynamic>) {
            final parsed = PodcastSource.fromJson(item);
            final normUrl = normalizeFeedUrl(parsed.feedUrl);
            if (normUrl.isNotEmpty && seenUrls.add(normUrl)) {
              _customPodcasts.add(parsed);
            }
          }
        }
      }
    } catch (_) {
      // Ignore malformed legacy data
    }
  }

  Future<void> _persistCustomPodcasts() async {
    final encoded = jsonEncode(_customPodcasts.map((p) => p.toJson()).toList());
    await _prefs.setString(_kCustomPodcastsKey, encoded);
  }

  bool isSubscribedFeedUrl(String feedUrl) {
    final target = normalizeFeedUrl(feedUrl);
    if (target.isEmpty) return false;
    return allPodcasts.any((p) => normalizeFeedUrl(p.feedUrl) == target);
  }

  PodcastSource? findPodcastByFeedUrl(String feedUrl) {
    final target = normalizeFeedUrl(feedUrl);
    if (target.isEmpty) return null;
    for (final p in allPodcasts) {
      if (normalizeFeedUrl(p.feedUrl) == target) return p;
    }
    return null;
  }

  Future<PodcastSource> addCustomPodcast(PodcastSource source) async {
    await init();
    final existing = findPodcastByFeedUrl(source.feedUrl);
    if (existing != null) return existing;
    _customPodcasts.add(source);
    await _persistCustomPodcasts();
    notifyListeners();
    return source;
  }

  Future<void> removeCustomPodcast(String podcastId) async {
    await init();
    final before = _customPodcasts.length;
    _customPodcasts.removeWhere((p) => p.id == podcastId && !p.isBuiltIn);
    if (_customPodcasts.length == before) return;
    await _persistCustomPodcasts();
    if (_selectedPodcast.id == podcastId) {
      _selectedPodcast = PodcastSource.innerFrench;
      await _prefs.setString(_kSelectedPodcastKey, _selectedPodcast.id);
    }
    notifyListeners();
  }

  Future<void> setSelectedPodcast(PodcastSource source) async {
    await init();
    if (_selectedPodcast == source) return;
    _selectedPodcast = source;
    await _prefs.setString(_kSelectedPodcastKey, source.id);
    notifyListeners();
  }

  Future<void> toggleThemeMode() async {
    await init();
    _themeMode = _themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    await _prefs.setString(
      _kThemeModeKey,
      _themeMode == ThemeMode.light ? 'light' : 'dark',
    );
    notifyListeners();
  }

  String? get lastPlayedEpisodeId =>
      _initialized ? _prefs.getString(_kLastEpisodeKey) : null;

  String? lastPlayedEpisodeIdFor(PodcastSource source) {
    if (!_initialized) return null;
    final perSource = _prefs.getString('${_kLastEpisodeKey}_${source.id}');
    if (perSource != null) return perSource;
    if (source == PodcastSource.innerFrench) {
      return _prefs.getString(_kLastEpisodeKey);
    }
    return null;
  }

  Future<void> setLastPlayedEpisodeId(
    String episodeId, {
    PodcastSource source = PodcastSource.innerFrench,
  }) async {
    await init();
    await _prefs.setString(_kLastEpisodeKey, episodeId);
    await _prefs.setString('${_kLastEpisodeKey}_${source.id}', episodeId);
  }

  EpisodeProgress getProgress(String episodeId) {
    if (!_initialized) {
      return const EpisodeProgress(positionMs: 0, durationMs: 0, completed: false);
    }
    return EpisodeProgress(
      positionMs: _prefs.getInt('pos_$episodeId') ?? 0,
      durationMs: _prefs.getInt('dur_$episodeId') ?? 0,
      completed: _prefs.getBool('done_$episodeId') ?? false,
    );
  }

  Future<void> saveProgress(
    String episodeId,
    Duration position,
    Duration? duration,
  ) async {
    await init();
    final posMs = position.inMilliseconds;
    final durMs = duration?.inMilliseconds ?? _prefs.getInt('dur_$episodeId') ?? 0;
    final isDone = durMs > 10000 && posMs >= (durMs * 0.96);

    await _prefs.setInt('pos_$episodeId', isDone ? 0 : posMs);
    if (durMs > 0) {
      await _prefs.setInt('dur_$episodeId', durMs);
    }
    if (isDone) {
      await _prefs.setBool('done_$episodeId', true);
    }
    notifyListeners();
  }

  Future<void> setCompleted(String episodeId, bool completed) async {
    await init();
    await _prefs.setBool('done_$episodeId', completed);
    if (completed) {
      await _prefs.setInt('pos_$episodeId', 0);
    }
    notifyListeners();
  }

  // Optional Whisper auto-transcription configuration
  String get whisperApiUrl => _initialized
      ? (_prefs.getString(_kWhisperUrlKey) ??
          'https://api.groq.com/openai/v1/audio/transcriptions')
      : 'https://api.groq.com/openai/v1/audio/transcriptions';

  String get whisperApiKey =>
      _initialized ? (_prefs.getString(_kWhisperKeyKey) ?? '') : '';

  String get whisperModel => _initialized
      ? (_prefs.getString(_kWhisperModelKey) ?? 'whisper-large-v3-turbo')
      : 'whisper-large-v3-turbo';

  bool get autoTranscribeDownloads => _initialized
      ? (_prefs.getBool(_kAutoTranscribeDownloadsKey) ?? true)
      : true;

  bool get isWhisperConfigured {
    final url = whisperApiUrl.trim();
    if (url.isEmpty) return false;
    if (whisperApiKey.trim().isNotEmpty) return true;
    final host = (Uri.tryParse(url)?.host ?? '').toLowerCase();
    return host == 'localhost' ||
        host == '127.0.0.1' ||
        host == '10.0.2.2' ||
        host.startsWith('192.168.') ||
        host.startsWith('10.');
  }

  Future<void> setAutoTranscribeDownloads(bool enabled) async {
    await init();
    await _prefs.setBool(_kAutoTranscribeDownloadsKey, enabled);
    notifyListeners();
  }

  Future<void> saveWhisperConfig({
    required String url,
    required String apiKey,
    required String model,
  }) async {
    await init();
    await _prefs.setString(_kWhisperUrlKey, url.trim());
    await _prefs.setString(_kWhisperKeyKey, apiKey.trim());
    await _prefs.setString(_kWhisperModelKey, model.trim());
    notifyListeners();
  }
}
