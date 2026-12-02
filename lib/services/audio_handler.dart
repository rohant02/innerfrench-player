import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../models/episode.dart';
import 'download_service.dart';
import 'progress_service.dart';

class PodcastAudioHandler extends BaseAudioHandler with SeekHandler {
  final AudioPlayer _player = AudioPlayer();
  final DownloadService downloads;
  final ProgressService progress;

  final ValueNotifier<Episode?> currentEpisodeNotifier = ValueNotifier(null);
  final ValueNotifier<bool> isOfflinePlaybackNotifier = ValueNotifier(false);

  Timer? _saveTimer;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  PodcastAudioHandler({
    required this.downloads,
    required this.progress,
  }) {
    // Broadcast PlaybackState on ALL state changes (playbackEventStream alone
    // does not always emit when playing toggles in just_audio, which can prevent
    // AudioService from entering foreground / posting the Android notification).
    _subscriptions.addAll([
      _player.playbackEventStream.listen((event) => _broadcastState(event)),
      _player.playingStream.listen((_) => _broadcastState()),
      _player.processingStateStream.listen((_) => _broadcastState()),
      _player.speedStream.listen((_) => _broadcastState()),
      _player.durationStream.listen((dur) {
        final current = mediaItem.value;
        if (current != null && dur != null && dur > Duration.zero && current.duration != dur) {
          mediaItem.add(current.copyWith(duration: dur));
        }
      }),
    ]);

    _saveTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (_player.playing) {
        _persistCurrentPosition();
      }
    });
  }

  Episode? get currentEpisode => currentEpisodeNotifier.value;
  String? get currentTitle => currentEpisode?.title;
  Duration get currentPosition => _player.position;
  Duration? get currentDuration => _player.duration;

  Future<void> playEpisode(Episode episode) async {
    // Save previous episode position before switching
    await _persistCurrentPosition();

    // If tapping the currently loaded episode, just toggle play/pause
    if (currentEpisode?.id == episode.id &&
        _player.processingState != ProcessingState.idle) {
      if (_player.playing) {
        await pause();
      } else {
        unawaited(play());
      }
      return;
    }

    currentEpisodeNotifier.value = episode;
    await progress.setLastPlayedEpisodeId(episode.id, source: episode.source);

    final localPath = downloads.getLocalFilePath(episode.id);
    final isLocal = localPath != null;
    isOfflinePlaybackNotifier.value = isLocal;

    mediaItem.add(
      MediaItem(
        id: episode.audioUrl,
        title: episode.title,
        artist: episode.source.artist,
        album: episode.source.album,
        duration: episode.duration > Duration.zero ? episode.duration : null,
        artUri: Uri.tryParse(episode.artworkUrl),
      ),
    );

    final saved = progress.getProgress(episode.id);
    final initialPos = (!saved.completed && saved.positionMs > 2000)
        ? Duration(milliseconds: saved.positionMs)
        : Duration.zero;

    if (isLocal) {
      await _player.setFilePath(localPath, initialPosition: initialPos);
    } else {
      await _player.setUrl(episode.audioUrl, initialPosition: initialPos);
    }
    unawaited(_player.play());
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() async {
    await _player.pause();
    await _persistCurrentPosition();
  }

  @override
  Future<void> stop() async {
    await _persistCurrentPosition();
    await _player.stop();
  }

  @override
  Future<void> seek(Duration position) async {
    await _player.seek(position);
    await _persistCurrentPosition();
  }

  @override
  Future<void> rewind() => rewind5s();

  @override
  Future<void> fastForward() => skipBy(const Duration(seconds: 10));

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  Future<void> rewind5s() => skipBy(const Duration(seconds: -5));

  Future<void> skipBy(Duration delta) async {
    final total = _player.duration;
    var target = _player.position + delta;
    if (target < Duration.zero) {
      target = Duration.zero;
    } else if (total != null && target > total) {
      target = total;
    }
    await _player.seek(target);
    await _persistCurrentPosition();
  }

  Future<void> _persistCurrentPosition() async {
    final ep = currentEpisode;
    if (ep == null) return;
    await progress.saveProgress(ep.id, _player.position, _player.duration);
  }

  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<double> get speedStream => _player.speedStream;

  void _broadcastState([PlaybackEvent? event]) {
    playbackState.add(_transformEvent(event));
  }

  PlaybackState _transformEvent([PlaybackEvent? event]) {
    return PlaybackState(
      controls: [
        MediaControl.rewind,
        _player.playing ? MediaControl.pause : MediaControl.play,
        MediaControl.fastForward,
        MediaControl.stop,
      ],
      systemActions: const {
        MediaAction.play,
        MediaAction.pause,
        MediaAction.playPause,
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
        MediaAction.rewind,
        MediaAction.fastForward,
        MediaAction.stop,
      },
      androidCompactActionIndices: const [0, 1, 2],
      processingState: const {
        ProcessingState.idle: AudioProcessingState.idle,
        ProcessingState.loading: AudioProcessingState.loading,
        ProcessingState.buffering: AudioProcessingState.buffering,
        ProcessingState.ready: AudioProcessingState.ready,
        ProcessingState.completed: AudioProcessingState.completed,
      }[_player.processingState]!,
      playing: _player.playing,
      updatePosition: _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: event?.currentIndex ?? _player.currentIndex,
    );
  }

  void disposeTimers() {
    _saveTimer?.cancel();
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();
  }
}
