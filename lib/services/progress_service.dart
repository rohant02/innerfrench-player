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
  static const _kWhisperUrlKey = 'whisper_api_url';
  static const _kWhisperKeyKey = 'whisper_api_key';
  static const _kWhisperModelKey = 'whisper_api_model';

  late SharedPreferences _prefs;
  bool _initialized = false;

  ThemeMode _themeMode = ThemeMode.dark;
  ThemeMode get themeMode => _themeMode;

  PodcastSource _selectedPodcast = PodcastSource.innerFrench;
  PodcastSource get selectedPodcast => _selectedPodcast;

  Future<void> init() async {
    if (_initialized) return;
    _prefs = await SharedPreferences.getInstance();
    final savedTheme = _prefs.getString(_kThemeModeKey);
    _themeMode = savedTheme == 'light' ? ThemeMode.light : ThemeMode.dark;
    _selectedPodcast = PodcastSource.fromId(
      _prefs.getString(_kSelectedPodcastKey),
    );
    _initialized = true;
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
