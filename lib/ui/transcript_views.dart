import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/episode.dart';
import '../models/transcript.dart';
import '../services/audio_handler.dart';
import '../services/download_service.dart';
import '../services/progress_service.dart';
import '../services/transcript_service.dart';
import '../theme/innerfrench_theme.dart';

/// Spotify-style Lyrics/Transcript preview card embedded in the Now Playing screen.
class InlineTranscriptCard extends StatefulWidget {
  final Episode episode;
  final PodcastAudioHandler audioHandler;
  final TranscriptService transcriptService;
  final DownloadService downloadService;
  final ProgressService progressService;
  final VoidCallback onOpenSettings;

  const InlineTranscriptCard({
    super.key,
    required this.episode,
    required this.audioHandler,
    required this.transcriptService,
    required this.downloadService,
    required this.progressService,
    required this.onOpenSettings,
  });

  @override
  State<InlineTranscriptCard> createState() => _InlineTranscriptCardState();
}

class _InlineTranscriptCardState extends State<InlineTranscriptCard> {
  @override
  void initState() {
    super.initState();
    widget.transcriptService.loadTranscript(widget.episode.id);
  }

  @override
  void didUpdateWidget(covariant InlineTranscriptCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.episode.id != widget.episode.id) {
      widget.transcriptService.loadTranscript(widget.episode.id);
    }
  }

  Future<void> _handleImport() async {
    try {
      final imported =
          await widget.transcriptService.importFromFile(widget.episode.id);
      if (imported != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Loaded ${imported.segments.length} synced lines (${imported.source.toUpperCase()})',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Import failed: $e')),
        );
      }
    }
  }

  Future<void> _handlePaste() async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PasteTranscriptSheet(
        episode: widget.episode,
        audioHandler: widget.audioHandler,
        transcriptService: widget.transcriptService,
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Transcript synced! Tap any line to jump.')),
      );
    }
  }

  Future<void> _handleAutoTranscribe() async {
    try {
      await widget.transcriptService.transcribeViaWhisperApi(
        episode: widget.episode,
        downloads: widget.downloadService,
        progress: widget.progressService,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Word-level transcript generated and saved offline!'),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst('Exception: ', '');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          action: SnackBarAction(
            label: 'Settings',
            textColor: InnerFrenchColors.mint,
            onPressed: widget.onOpenSettings,
          ),
        ),
      );
    }
  }

  void _openFullScreen() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => FullTranscriptSheet(
        episode: widget.episode,
        audioHandler: widget.audioHandler,
        transcriptService: widget.transcriptService,
        downloadService: widget.downloadService,
        progressService: widget.progressService,
        onOpenSettings: widget.onOpenSettings,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.transcriptService,
      builder: (context, _) {
        final transcript =
            widget.transcriptService.getLoadedTranscript(widget.episode.id);
        final isTranscribing =
            widget.transcriptService.isTranscribing(widget.episode.id);

        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                InnerFrenchColors.cobalt,
                Color(0xFF0E2C7A),
                InnerFrenchColors.cobaltDeep,
              ],
            ),
            boxShadow: [
              BoxShadow(
                color: InnerFrenchColors.cobalt.withValues(alpha: 0.35),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.subtitles_rounded,
                    color: InnerFrenchColors.mint,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'LIVE TRANSCRIPT',
                    style: TextStyle(
                      color: InnerFrenchColors.cream,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                      letterSpacing: 1.2,
                    ),
                  ),
                  if (transcript != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: InnerFrenchColors.mint.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        transcript.source.toUpperCase(),
                        style: const TextStyle(
                          color: InnerFrenchColors.mint,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (transcript != null)
                    FilledButton.tonalIcon(
                      onPressed: _openFullScreen,
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white.withValues(alpha: 0.14),
                        foregroundColor: InnerFrenchColors.cream,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.open_in_full_rounded, size: 14),
                      label: const Text(
                        'Expand',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              if (isTranscribing)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: InnerFrenchColors.mint,
                        ),
                      ),
                      SizedBox(width: 12),
                      Text(
                        'Generating word-level timestamps...',
                        style: TextStyle(
                          color: InnerFrenchColors.cream,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                )
              else if (transcript == null || transcript.isEmpty)
                _buildEmptyState()
              else
                _buildLivePreview(transcript),
            ],
          ),
        );
      },
    );
  }

  Widget _buildEmptyState() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Follow every French word live as Hugo & Ingrid speak.',
          style: TextStyle(
            color: InnerFrenchColors.cream.withValues(alpha: 0.92),
            fontSize: 15,
            fontWeight: FontWeight.w600,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Paste a transcript from innerfrench.com for instant auto-sync, import .srt/.vtt/.json, or auto-transcribe with Whisper.',
          style: TextStyle(
            color: InnerFrenchColors.cream.withValues(alpha: 0.7),
            fontSize: 12.5,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _handlePaste,
              style: FilledButton.styleFrom(
                backgroundColor: InnerFrenchColors.cream,
                foregroundColor: InnerFrenchColors.cobaltDeep,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
              icon: const Icon(Icons.content_paste_rounded, size: 17),
              label: const Text(
                'Paste & Auto-Sync',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            OutlinedButton.icon(
              onPressed: _handleImport,
              style: OutlinedButton.styleFrom(
                foregroundColor: InnerFrenchColors.cream,
                side: BorderSide(color: InnerFrenchColors.cream.withValues(alpha: 0.35)),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
              icon: const Icon(Icons.upload_file_rounded, size: 17),
              label: const Text('Import SRT/JSON'),
            ),
            OutlinedButton.icon(
              onPressed: _handleAutoTranscribe,
              style: OutlinedButton.styleFrom(
                foregroundColor: InnerFrenchColors.mint,
                side: BorderSide(color: InnerFrenchColors.mint.withValues(alpha: 0.5)),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
              icon: const Icon(Icons.auto_awesome_rounded, size: 17),
              label: const Text('Auto-Transcribe'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildLivePreview(EpisodeTranscript transcript) {
    return StreamBuilder<Duration>(
      stream: widget.audioHandler.positionStream,
      initialData: widget.audioHandler.currentPosition,
      builder: (context, posSnap) {
        final pos = posSnap.data ?? Duration.zero;
        final activeIdx = transcript.activeSegmentIndex(pos);
        final centerIdx = activeIdx < 0 ? 0 : activeIdx;
        final startIdx = (centerIdx - 1).clamp(0, transcript.segments.length - 1);
        final endIdx = (centerIdx + 2).clamp(0, transcript.segments.length - 1);

        return GestureDetector(
          onTap: _openFullScreen,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = startIdx; i <= endIdx; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: GestureDetector(
                    onTap: () => widget.audioHandler.seek(
                      transcript.seekPositionForSegment(transcript.segments[i]),
                    ),
                    child: _SyncedSegmentText(
                      segment: transcript.segments[i],
                      isActive: i == activeIdx,
                      isPast: activeIdx >= 0 && i < activeIdx,
                      activeWordIndex: i == activeIdx
                          ? transcript.activeWordIndex(i, pos)
                          : -1,
                      fontSize: i == activeIdx ? 18.5 : 15.5,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Renders a single transcript line with Spotify-style word-by-word karaoke highlight.
class _SyncedSegmentText extends StatelessWidget {
  final TranscriptSegment segment;
  final bool isActive;
  final bool isPast;
  final int activeWordIndex;
  final double fontSize;

  const _SyncedSegmentText({
    required this.segment,
    required this.isActive,
    required this.isPast,
    required this.activeWordIndex,
    required this.fontSize,
  });

  @override
  Widget build(BuildContext context) {
    if (!isActive || segment.words.isEmpty) {
      return Text(
        segment.text,
        style: TextStyle(
          color: isPast
              ? InnerFrenchColors.cream.withValues(alpha: 0.48)
              : InnerFrenchColors.cream.withValues(alpha: 0.62),
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
          height: 1.4,
        ),
      );
    }

    final spans = <InlineSpan>[];
    for (var i = 0; i < segment.words.length; i++) {
      final w = segment.words[i];
      final isCurrentWord = i == activeWordIndex;
      final isSpokenWord = activeWordIndex >= 0 && i < activeWordIndex;

      spans.add(
        TextSpan(
          text: i == segment.words.length - 1 ? w.word : '${w.word} ',
          style: TextStyle(
            color: isCurrentWord
                ? InnerFrenchColors.mint
                : isSpokenWord
                    ? InnerFrenchColors.cream
                    : InnerFrenchColors.cream.withValues(alpha: 0.72),
            fontWeight: isCurrentWord ? FontWeight.w900 : FontWeight.w700,
            backgroundColor: isCurrentWord
                ? InnerFrenchColors.mint.withValues(alpha: 0.14)
                : null,
          ),
        ),
      );
    }

    return RichText(
      text: TextSpan(
        style: TextStyle(
          fontSize: fontSize,
          height: 1.45,
        ),
        children: spans,
      ),
    );
  }
}

/// Full-screen Spotify-style Live Synced Transcript sheet with auto-scroll & sync fine-tuning.
class FullTranscriptSheet extends StatefulWidget {
  final Episode episode;
  final PodcastAudioHandler audioHandler;
  final TranscriptService transcriptService;
  final DownloadService downloadService;
  final ProgressService progressService;
  final VoidCallback onOpenSettings;

  const FullTranscriptSheet({
    super.key,
    required this.episode,
    required this.audioHandler,
    required this.transcriptService,
    required this.downloadService,
    required this.progressService,
    required this.onOpenSettings,
  });

  @override
  State<FullTranscriptSheet> createState() => _FullTranscriptSheetState();
}

class _FullTranscriptSheetState extends State<FullTranscriptSheet> {
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _itemKeys = {};

  int _lastScrolledIndex = -1;
  bool _autoScrollEnabled = true;
  bool _showTimingBar = false;
  double _fontSize = 21.0;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  GlobalKey _keyFor(int index) =>
      _itemKeys.putIfAbsent(index, () => GlobalKey());

  void _scrollToSegment(int index) {
    if (!_autoScrollEnabled || index < 0 || index == _lastScrolledIndex) return;
    _lastScrolledIndex = index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _itemKeys[index]?.currentContext;
      if (ctx != null && mounted) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.35,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            InnerFrenchColors.cobalt,
            Color(0xFF0A2468),
            InnerFrenchColors.midnight,
          ],
          stops: [0.0, 0.55, 1.0],
        ),
      ),
      child: ListenableBuilder(
        listenable: widget.transcriptService,
        builder: (context, _) {
          final transcript =
              widget.transcriptService.getLoadedTranscript(widget.episode.id);

          return Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: InnerFrenchColors.cream.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.episode.cleanTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: InnerFrenchColors.cream,
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                          Text(
                            '${widget.episode.badgeLabel} • Tap any line to seek',
                            style: TextStyle(
                              color: InnerFrenchColors.cream.withValues(alpha: 0.7),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Adjust text size',
                      icon: const Icon(Icons.text_fields_rounded,
                          color: InnerFrenchColors.cream),
                      onPressed: () {
                        setState(() {
                          _fontSize = _fontSize >= 25
                              ? 18
                              : (_fontSize + 3.5);
                        });
                      },
                    ),
                    IconButton(
                      tooltip: 'Sync timing offset',
                      icon: Icon(
                        Icons.tune_rounded,
                        color: _showTimingBar
                            ? InnerFrenchColors.mint
                            : InnerFrenchColors.cream,
                      ),
                      onPressed: () {
                        setState(() => _showTimingBar = !_showTimingBar);
                      },
                    ),
                    PopupMenuButton<String>(
                      icon: const Icon(Icons.more_vert_rounded,
                          color: InnerFrenchColors.cream),
                      onSelected: (action) async {
                        if (action == 'paste') {
                          await showModalBottomSheet<bool>(
                            context: context,
                            isScrollControlled: true,
                            backgroundColor: Colors.transparent,
                            builder: (_) => PasteTranscriptSheet(
                              episode: widget.episode,
                              audioHandler: widget.audioHandler,
                              transcriptService: widget.transcriptService,
                            ),
                          );
                        } else if (action == 'import') {
                          await widget.transcriptService
                              .importFromFile(widget.episode.id);
                        } else if (action == 'delete') {
                          await widget.transcriptService
                              .deleteTranscript(widget.episode.id);
                          if (context.mounted) Navigator.pop(context);
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'paste',
                          child: Text('Replace via Paste & Auto-Sync'),
                        ),
                        PopupMenuItem(
                          value: 'import',
                          child: Text('Import .srt / .vtt / .json'),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text('Remove Transcript'),
                        ),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded,
                          color: InnerFrenchColors.cream),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              if (_showTimingBar && transcript != null)
                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Offset: ${(transcript.offsetMs / 1000).toStringAsFixed(1)}s',
                        style: const TextStyle(
                          color: InnerFrenchColors.mint,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      Row(
                        children: [
                          _OffsetChip(
                            label: '-5s',
                            onTap: () => widget.transcriptService
                                .nudgeOffset(widget.episode.id, -5000),
                          ),
                          const SizedBox(width: 6),
                          _OffsetChip(
                            label: '-1s',
                            onTap: () => widget.transcriptService
                                .nudgeOffset(widget.episode.id, -1000),
                          ),
                          const SizedBox(width: 6),
                          _OffsetChip(
                            label: '+1s',
                            onTap: () => widget.transcriptService
                                .nudgeOffset(widget.episode.id, 1000),
                          ),
                          const SizedBox(width: 6),
                          _OffsetChip(
                            label: '+5s',
                            onTap: () => widget.transcriptService
                                .nudgeOffset(widget.episode.id, 5000),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: transcript == null || transcript.isEmpty
                    ? const Center(
                        child: Text(
                          'No transcript loaded yet.',
                          style: TextStyle(color: InnerFrenchColors.cream),
                        ),
                      )
                    : Stack(
                        children: [
                          NotificationListener<UserScrollNotification>(
                            onNotification: (notification) {
                              if (_autoScrollEnabled) {
                                setState(() => _autoScrollEnabled = false);
                              }
                              return false;
                            },
                            child: StreamBuilder<Duration>(
                              stream: widget.audioHandler.positionStream,
                              initialData: widget.audioHandler.currentPosition,
                              builder: (context, posSnap) {
                                final pos = posSnap.data ?? Duration.zero;
                                final activeIdx =
                                    transcript.activeSegmentIndex(pos);
                                _scrollToSegment(activeIdx);

                                return SingleChildScrollView(
                                  controller: _scrollController,
                                  padding: const EdgeInsets.fromLTRB(
                                      22, 18, 22, 120),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      for (var i = 0;
                                          i < transcript.segments.length;
                                          i++)
                                        Padding(
                                          key: _keyFor(i),
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 10),
                                          child: InkWell(
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            onTap: () {
                                              setState(() {
                                                _autoScrollEnabled = true;
                                              });
                                              widget.audioHandler.seek(
                                                transcript
                                                    .seekPositionForSegment(
                                                  transcript.segments[i],
                                                ),
                                              );
                                            },
                                            child: AnimatedContainer(
                                              duration: const Duration(
                                                  milliseconds: 220),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 8,
                                              ),
                                              decoration: BoxDecoration(
                                                color: i == activeIdx
                                                    ? Colors.white
                                                        .withValues(alpha: 0.1)
                                                    : Colors.transparent,
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                              child: _SyncedSegmentText(
                                                segment: transcript.segments[i],
                                                isActive: i == activeIdx,
                                                isPast: activeIdx >= 0 &&
                                                    i < activeIdx,
                                                activeWordIndex: i == activeIdx
                                                    ? transcript.activeWordIndex(
                                                        i, pos)
                                                    : -1,
                                                fontSize: i == activeIdx
                                                    ? _fontSize + 1.5
                                                    : _fontSize - 1.5,
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                          if (!_autoScrollEnabled)
                            Positioned(
                              right: 16,
                              bottom: 16,
                              child: FilledButton.icon(
                                onPressed: () {
                                  setState(() {
                                    _autoScrollEnabled = true;
                                    _lastScrolledIndex = -1;
                                  });
                                },
                                style: FilledButton.styleFrom(
                                  backgroundColor: InnerFrenchColors.mint,
                                  foregroundColor: InnerFrenchColors.midnight,
                                ),
                                icon: const Icon(Icons.my_location_rounded,
                                    size: 16),
                                label: const Text(
                                  'Sync to audio',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
              _CompactTranscriptTransport(audioHandler: widget.audioHandler),
            ],
          );
        },
      ),
    );
  }
}

class _OffsetChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _OffsetChip({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: InnerFrenchColors.cream,
            fontWeight: FontWeight.w700,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}

class _CompactTranscriptTransport extends StatelessWidget {
  final PodcastAudioHandler audioHandler;

  const _CompactTranscriptTransport({required this.audioHandler});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
      decoration: BoxDecoration(
        color: InnerFrenchColors.midnight.withValues(alpha: 0.85),
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: StreamBuilder<PlaybackState>(
        stream: audioHandler.playbackState,
        builder: (context, snap) {
          final playing = snap.data?.playing ?? false;
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: const Icon(Icons.replay_5_rounded,
                    color: InnerFrenchColors.cream, size: 28),
                onPressed: audioHandler.rewind5s,
              ),
              const SizedBox(width: 24),
              FilledButton(
                onPressed: playing ? audioHandler.pause : audioHandler.play,
                style: FilledButton.styleFrom(
                  backgroundColor: InnerFrenchColors.cream,
                  foregroundColor: InnerFrenchColors.midnight,
                  shape: const CircleBorder(),
                  padding: const EdgeInsets.all(14),
                ),
                child: Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 30,
                ),
              ),
              const SizedBox(width: 24),
              IconButton(
                icon: const Icon(Icons.forward_10_rounded,
                    color: InnerFrenchColors.cream, size: 28),
                onPressed: () =>
                    audioHandler.skipBy(const Duration(seconds: 15)),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Modal sheet to paste an episode transcript (e.g. from innerfrench.com) for instant auto-sync.
class PasteTranscriptSheet extends StatefulWidget {
  final Episode episode;
  final PodcastAudioHandler audioHandler;
  final TranscriptService transcriptService;

  const PasteTranscriptSheet({
    super.key,
    required this.episode,
    required this.audioHandler,
    required this.transcriptService,
  });

  @override
  State<PasteTranscriptSheet> createState() => _PasteTranscriptSheetState();
}

class _PasteTranscriptSheetState extends State<PasteTranscriptSheet> {
  final TextEditingController _controller = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _openOfficialTranscript() async {
    final rawUrl =
        widget.episode.transcriptPageUrl ?? 'https://innerfrench.com/podcast/';
    final uri = Uri.tryParse(rawUrl);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _save() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    setState(() => _saving = true);
    try {
      await widget.transcriptService.savePastedText(
        widget.episode,
        text,
        widget.audioHandler.currentDuration,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(20, 14, 20, bottomInset + 20),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: cs.outline,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Paste & Auto-Sync Transcript',
            style: TextStyle(
              color: cs.onSurface,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Copy the transcript from your free innerFrench account and paste it below. Sentences and words will sync automatically to ${widget.episode.badgeLabel}.',
            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _openOfficialTranscript,
            icon: const Icon(Icons.open_in_new_rounded, size: 16),
            label: const Text('Open Episode Transcript on innerfrench.com'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            maxLines: 7,
            decoration: InputDecoration(
              hintText: 'Bonjour à tous et bienvenue dans ce nouvel épisode...',
              filled: true,
              fillColor: cs.surfaceContainerHigh,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(
                backgroundColor: InnerFrenchColors.cobalt,
                foregroundColor: InnerFrenchColors.cream,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: InnerFrenchColors.cream,
                      ),
                    )
                  : const Text(
                      'Sync Transcript',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
