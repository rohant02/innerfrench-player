import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';

import '../models/episode.dart';
import '../services/audio_handler.dart';
import '../services/dictionary_service.dart';
import '../services/download_service.dart';
import '../services/progress_service.dart';
import '../services/transcript_service.dart';
import '../services/vocab_service.dart';
import '../theme/innerfrench_theme.dart';
import 'transcript_views.dart';

/// Full-screen Spotify-inspired Now Playing sheet with innerFrench palette & live transcript card.
class NowPlayingSheet extends StatefulWidget {
  final PodcastAudioHandler audioHandler;
  final DownloadService downloadService;
  final ProgressService progressService;
  final TranscriptService transcriptService;
  final VocabService? vocabService;
  final DictionaryService? dictionaryService;
  final VoidCallback onOpenSettings;

  const NowPlayingSheet({
    super.key,
    required this.audioHandler,
    required this.downloadService,
    required this.progressService,
    required this.transcriptService,
    this.vocabService,
    this.dictionaryService,
    required this.onOpenSettings,
  });

  @override
  State<NowPlayingSheet> createState() => _NowPlayingSheetState();
}

class _NowPlayingSheetState extends State<NowPlayingSheet> {
  double? _draggingMs;

  static const _speeds = [0.75, 0.8, 0.9, 1.0, 1.1, 1.2, 1.5];

  String _formatDuration(Duration d) {
    final totalSecs = d.inSeconds.abs();
    final hours = totalSecs ~/ 3600;
    final mins = (totalSecs % 3600) ~/ 60;
    final secs = totalSecs % 60;
    final mm = mins.toString().padLeft(2, '0');
    final ss = secs.toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;

    return ValueListenableBuilder<Episode?>(
      valueListenable: widget.audioHandler.currentEpisodeNotifier,
      builder: (context, episode, _) {
        if (episode == null) return const SizedBox.shrink();

        return Container(
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: isDark
                  ? const [
                      Color(0xFF12307C),
                      Color(0xFF0E1B42),
                      InnerFrenchColors.midnight,
                    ]
                  : const [
                      Color(0xFFDCE5FA),
                      InnerFrenchColors.cream,
                      InnerFrenchColors.cream,
                    ],
              stops: const [0.0, 0.38, 1.0],
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: cs.onSurface.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.keyboard_arrow_down_rounded,
                            size: 30),
                        onPressed: () => Navigator.pop(context),
                      ),
                      Expanded(
                        child: Column(
                          children: [
                            Text(
                              'PLAYING FROM ARCHIVE',
                              style: TextStyle(
                                color: cs.onSurfaceVariant,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.3,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${episode.source.name} • ${episode.badgeLabel}',
                              style: TextStyle(
                                color: cs.onSurface,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _DownloadActionIcon(
                        episode: episode,
                        downloadService: widget.downloadService,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Artwork + Offline/Streaming Pill
                        Center(
                          child: Stack(
                            alignment: Alignment.bottomRight,
                            children: [
                              Container(
                                width: 256,
                                height: 256,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(22),
                                  boxShadow: [
                                    BoxShadow(
                                      color: InnerFrenchColors.cobalt
                                          .withValues(alpha: isDark ? 0.45 : 0.25),
                                      blurRadius: 32,
                                      offset: const Offset(0, 14),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(22),
                                  child: Image.network(
                                    episode.artworkUrl,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Container(
                                      color: InnerFrenchColors.cobalt,
                                      alignment: Alignment.center,
                                      child: const Icon(
                                        Icons.podcasts_rounded,
                                        color: InnerFrenchColors.cream,
                                        size: 72,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              ValueListenableBuilder<bool>(
                                valueListenable: widget
                                    .audioHandler.isOfflinePlaybackNotifier,
                                builder: (context, isOffline, _) {
                                  return Container(
                                    margin: const EdgeInsets.all(10),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isOffline
                                          ? InnerFrenchColors.mint
                                          : InnerFrenchColors.midnight
                                              .withValues(alpha: 0.78),
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          isOffline
                                              ? Icons.offline_pin_rounded
                                              : Icons.cell_tower_rounded,
                                          size: 14,
                                          color: isOffline
                                              ? InnerFrenchColors.midnight
                                              : InnerFrenchColors.cream,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          isOffline ? 'OFFLINE' : 'STREAMING',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 0.7,
                                            color: isOffline
                                                ? InnerFrenchColors.midnight
                                                : InnerFrenchColors.cream,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 26),

                        // Episode Title & Metadata
                        Text(
                          episode.cleanTitle,
                          style: TextStyle(
                            color: cs.onSurface,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          [
                            episode.source.name,
                            if (episode.pubDateLabel.isNotEmpty)
                              episode.pubDateLabel,
                            if (episode.durationLabel.isNotEmpty)
                              episode.durationLabel,
                          ].join(' • '),
                          style: TextStyle(
                            color: cs.onSurfaceVariant,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 18),

                        // Scrubber
                        StreamBuilder<Duration>(
                          stream: widget.audioHandler.positionStream,
                          initialData: widget.audioHandler.currentPosition,
                          builder: (context, posSnap) {
                            final livePos = posSnap.data ?? Duration.zero;
                            return StreamBuilder<Duration?>(
                              stream: widget.audioHandler.durationStream,
                              initialData: widget.audioHandler.currentDuration,
                              builder: (context, durSnap) {
                                final total = durSnap.data ?? episode.duration;
                                final maxMs = total.inMilliseconds > 0
                                    ? total.inMilliseconds.toDouble()
                                    : 1.0;
                                final effectiveMs =
                                    (_draggingMs ?? livePos.inMilliseconds.toDouble())
                                        .clamp(0.0, maxMs);
                                final displayPos =
                                    Duration(milliseconds: effectiveMs.round());
                                final remaining = total > displayPos
                                    ? total - displayPos
                                    : Duration.zero;

                                return Column(
                                  children: [
                                    SliderTheme(
                                      data: Theme.of(context)
                                          .sliderTheme
                                          .copyWith(
                                            trackShape:
                                                const RoundedRectSliderTrackShape(),
                                          ),
                                      child: Slider(
                                        min: 0,
                                        max: maxMs,
                                        value: effectiveMs,
                                        onChanged: (v) =>
                                            setState(() => _draggingMs = v),
                                        onChangeEnd: (v) {
                                          setState(() => _draggingMs = null);
                                          widget.audioHandler.seek(
                                            Duration(milliseconds: v.round()),
                                          );
                                        },
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            _formatDuration(displayPos),
                                            style: TextStyle(
                                              color: cs.onSurfaceVariant,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          Text(
                                            '-${_formatDuration(remaining)}',
                                            style: TextStyle(
                                              color: cs.onSurfaceVariant,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                );
                              },
                            );
                          },
                        ),
                        const SizedBox(height: 12),

                        // Spotify-style Transport Controls
                        StreamBuilder<PlaybackState>(
                          stream: widget.audioHandler.playbackState,
                          builder: (context, stateSnap) {
                            final state = stateSnap.data;
                            final playing = state?.playing ?? false;
                            final loading = state?.processingState ==
                                    AudioProcessingState.loading ||
                                state?.processingState ==
                                    AudioProcessingState.buffering;

                            return Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                IconButton(
                                  tooltip: 'Rewind 10s',
                                  icon: const Icon(Icons.replay_10_rounded,
                                      size: 30),
                                  onPressed: () => widget.audioHandler
                                      .skipBy(const Duration(seconds: -10)),
                                ),
                                IconButton(
                                  tooltip: 'Rewind 5s',
                                  icon: const Icon(Icons.replay_5_rounded,
                                      size: 32),
                                  onPressed: widget.audioHandler.rewind5s,
                                ),
                                GestureDetector(
                                  onTap: playing
                                      ? widget.audioHandler.pause
                                      : widget.audioHandler.play,
                                  child: Container(
                                    width: 68,
                                    height: 68,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: isDark
                                          ? InnerFrenchColors.cream
                                          : InnerFrenchColors.cobalt,
                                      boxShadow: [
                                        BoxShadow(
                                          color: (isDark
                                                  ? InnerFrenchColors.mint
                                                  : InnerFrenchColors.cobalt)
                                              .withValues(alpha: 0.35),
                                          blurRadius: 18,
                                          offset: const Offset(0, 6),
                                        ),
                                      ],
                                    ),
                                    child: Center(
                                      child: loading
                                          ? SizedBox(
                                              width: 26,
                                              height: 26,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 3,
                                                color: isDark
                                                    ? InnerFrenchColors.midnight
                                                    : InnerFrenchColors.cream,
                                              ),
                                            )
                                          : Icon(
                                              playing
                                                  ? Icons.pause_rounded
                                                  : Icons.play_arrow_rounded,
                                              size: 38,
                                              color: isDark
                                                  ? InnerFrenchColors.midnight
                                                  : InnerFrenchColors.cream,
                                            ),
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Forward 10s',
                                  icon: const Icon(Icons.forward_10_rounded,
                                      size: 32),
                                  onPressed: () => widget.audioHandler
                                      .skipBy(const Duration(seconds: 10)),
                                ),
                                StreamBuilder<double>(
                                  stream: widget.audioHandler.speedStream,
                                  initialData: 1.0,
                                  builder: (context, speedSnap) {
                                    final speed = speedSnap.data ?? 1.0;
                                    return TextButton(
                                      onPressed: () {
                                        final idx = _speeds.indexWhere(
                                            (s) => (s - speed).abs() < 0.03);
                                        final next = _speeds[
                                            (idx + 1) % _speeds.length];
                                        widget.audioHandler.setSpeed(next);
                                      },
                                      style: TextButton.styleFrom(
                                        minimumSize: const Size(52, 40),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8),
                                      ),
                                      child: Text(
                                        '${speed}x',
                                        style: TextStyle(
                                          color: speed != 1.0
                                              ? InnerFrenchColors.mint
                                              : cs.onSurface,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 15,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 14),

                        // Quick Speed Chips
                        StreamBuilder<double>(
                          stream: widget.audioHandler.speedStream,
                          initialData: 1.0,
                          builder: (context, speedSnap) {
                            final current = speedSnap.data ?? 1.0;
                            return Center(
                              child: Wrap(
                                spacing: 8,
                                children: const [0.8, 0.9, 1.0, 1.1, 1.2].map((s) {
                                  final selected = (current - s).abs() < 0.03;
                                  return ChoiceChip(
                                    label: Text('${s}x'),
                                    selected: selected,
                                    selectedColor: InnerFrenchColors.cobalt,
                                    labelStyle: TextStyle(
                                      color: selected
                                          ? InnerFrenchColors.cream
                                          : cs.onSurface,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12.5,
                                    ),
                                    onSelected: (_) =>
                                        widget.audioHandler.setSpeed(s),
                                  );
                                }).toList(),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 24),

                        // Spotify-style Live Synced Transcript Card
                        InlineTranscriptCard(
                          episode: episode,
                          audioHandler: widget.audioHandler,
                          transcriptService: widget.transcriptService,
                          downloadService: widget.downloadService,
                          progressService: widget.progressService,
                          vocabService: widget.vocabService,
                          dictionaryService: widget.dictionaryService,
                          onOpenSettings: widget.onOpenSettings,
                        ),

                        // Episode Show Notes
                        if (episode.description.isNotEmpty) ...[
                          const SizedBox(height: 20),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainer,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'ABOUT THIS EPISODE',
                                  style: TextStyle(
                                    color: cs.onSurfaceVariant,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.1,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  episode.description,
                                  style: TextStyle(
                                    color: cs.onSurface.withValues(alpha: 0.88),
                                    fontSize: 14,
                                    height: 1.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DownloadActionIcon extends StatelessWidget {
  final Episode episode;
  final DownloadService downloadService;

  const _DownloadActionIcon({
    required this.episode,
    required this.downloadService,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: downloadService,
      builder: (context, _) {
        final status = downloadService.statusOf(episode.id);
        final progress = downloadService.progressOf(episode.id);

        if (status == DownloadStatus.downloading) {
          return IconButton(
            tooltip: 'Cancel download (${(progress * 100).round()}%)',
            onPressed: () => downloadService.cancelDownload(episode.id),
            icon: SizedBox(
              width: 24,
              height: 24,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CircularProgressIndicator(
                    value: progress,
                    strokeWidth: 2.6,
                    color: InnerFrenchColors.mint,
                  ),
                  const Icon(Icons.close_rounded, size: 12),
                ],
              ),
            ),
          );
        }

        if (status == DownloadStatus.downloaded) {
          return IconButton(
            tooltip: 'Downloaded for offline use (tap to remove)',
            icon: const Icon(
              Icons.download_done_rounded,
              color: InnerFrenchColors.mint,
            ),
            onPressed: () async {
              await downloadService.deleteDownload(episode.id);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Removed offline download.')),
                );
              }
            },
          );
        }

        return IconButton(
          tooltip: 'Download for offline listening',
          icon: const Icon(Icons.download_for_offline_outlined),
          onPressed: () async {
            try {
              await downloadService.downloadEpisode(episode);
            } catch (e) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Download failed: $e')),
                );
              }
            }
          },
        );
      },
    );
  }
}
