import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';

import '../models/episode.dart';
import '../services/audio_handler.dart';
import '../services/dictionary_service.dart';
import '../services/download_service.dart';
import '../services/feed_service.dart';
import '../services/podcast_search_service.dart';
import '../services/progress_service.dart';
import '../services/transcript_service.dart';
import '../services/update_service.dart';
import '../services/vocab_service.dart';
import '../theme/innerfrench_theme.dart';
import 'now_playing_sheet.dart';
import 'podcast_search_sheet.dart';
import 'settings_sheet.dart';

enum _EpisodeFilter { all, downloaded, inProgress, unplayed }

class HomePage extends StatefulWidget {
  final PodcastAudioHandler audioHandler;
  final FeedService feedService;
  final DownloadService downloadService;
  final ProgressService progressService;
  final TranscriptService transcriptService;
  final PodcastSearchService podcastSearchService;
  final UpdateService? updateService;
  final VocabService? vocabService;
  final DictionaryService? dictionaryService;
  final bool showMiniPlayer;

  const HomePage({
    super.key,
    required this.audioHandler,
    required this.feedService,
    required this.downloadService,
    required this.progressService,
    required this.transcriptService,
    required this.podcastSearchService,
    this.updateService,
    this.vocabService,
    this.dictionaryService,
    this.showMiniPlayer = true,
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final TextEditingController _searchController = TextEditingController();

  late PodcastSource _selectedSource;
  final Map<PodcastSource, List<Episode>> _episodesBySource = {};
  final Map<PodcastSource, bool> _loadingBySource = {};
  final Map<PodcastSource, bool> _fromCacheBySource = {};
  final Map<PodcastSource, String?> _errorBySource = {};

  String _query = '';
  _EpisodeFilter _filter = _EpisodeFilter.all;
  bool _newestFirst = false; // Default E01 first as recommended by innerFrench

  List<Episode> get _allEpisodes => _episodesBySource[_selectedSource] ?? const [];
  bool get _loading => _loadingBySource[_selectedSource] ?? true;
  bool get _fromCache => _fromCacheBySource[_selectedSource] ?? false;
  String? get _error => _errorBySource[_selectedSource];

  @override
  void initState() {
    super.initState();
    _selectedSource = widget.progressService.selectedPodcast;
    _loadFeed(source: _selectedSource);
    final updater = widget.updateService;
    if (updater != null) {
      unawaited(updater.checkForUpdate(silent: true));
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _selectSource(PodcastSource source) async {
    if (_selectedSource == source) return;
    setState(() {
      _selectedSource = source;
      _query = '';
      _searchController.clear();
    });
    await widget.progressService.setSelectedPodcast(source);
    if (!_episodesBySource.containsKey(source) &&
        (_loadingBySource[source] != true)) {
      await _loadFeed(source: source);
    }
  }

  Future<void> _loadFeed({
    PodcastSource? source,
    bool silent = false,
  }) async {
    final target = source ?? _selectedSource;
    if (!silent) {
      setState(() {
        _loadingBySource[target] = true;
        _errorBySource[target] = null;
      });
    }
    try {
      final result = await widget.feedService.loadEpisodes(source: target);
      if (mounted) {
        setState(() {
          _episodesBySource[target] = result.episodes;
          _fromCacheBySource[target] = result.fromCache;
          _loadingBySource[target] = false;
          _errorBySource[target] = null;
        });
        unawaited(
          widget.transcriptService.syncDownloadedEpisodes(
            episodes: result.episodes,
            downloads: widget.downloadService,
            progress: widget.progressService,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorBySource[target] = e.toString();
          _loadingBySource[target] = false;
        });
      }
    }
  }

  List<Episode> _filteredEpisodes() {
    final q = _query.trim().toLowerCase();
    var list = _allEpisodes.where((ep) {
      if (q.isNotEmpty) {
        final matchTitle = ep.title.toLowerCase().contains(q);
        final matchDesc = ep.description.toLowerCase().contains(q);
        if (!matchTitle && !matchDesc) return false;
      }
      switch (_filter) {
        case _EpisodeFilter.all:
          return true;
        case _EpisodeFilter.downloaded:
          return widget.downloadService.isDownloaded(ep.id);
        case _EpisodeFilter.inProgress:
          return widget.progressService.getProgress(ep.id).inProgress;
        case _EpisodeFilter.unplayed:
          return !widget.progressService.getProgress(ep.id).completed;
      }
    }).toList();

    if (_newestFirst) {
      list = list.reversed.toList();
    }
    return list;
  }

  Episode? _heroPlayTarget() {
    if (_allEpisodes.isEmpty) return null;
    final lastId =
        widget.progressService.lastPlayedEpisodeIdFor(_selectedSource);
    if (lastId != null) {
      final found = _allEpisodes.where((e) => e.id == lastId).firstOrNull;
      if (found != null) return found;
    }
    return _allEpisodes.first;
  }

  void _openNowPlaying() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => NowPlayingSheet(
        audioHandler: widget.audioHandler,
        downloadService: widget.downloadService,
        progressService: widget.progressService,
        transcriptService: widget.transcriptService,
        vocabService: widget.vocabService,
        dictionaryService: widget.dictionaryService,
        onOpenSettings: _openSettings,
      ),
    );
  }

  void _openSettings() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SettingsSheet(
        downloadService: widget.downloadService,
        progressService: widget.progressService,
        transcriptService: widget.transcriptService,
        updateService: widget.updateService,
        dictionaryService: widget.dictionaryService,
      ),
    );
  }

  void _openPodcastSearch() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PodcastSearchSheet(
        searchService: widget.podcastSearchService,
        progressService: widget.progressService,
        onSelectPodcast: (source) {
          _selectSource(source);
        },
      ),
    );
  }

  Future<void> _onTapPlayEpisode(Episode ep) async {
    try {
      await widget.audioHandler.playEpisode(ep);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Playback error: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge([
          widget.downloadService,
          widget.progressService,
          widget.transcriptService,
          if (widget.updateService != null) widget.updateService!,
        ]),
        builder: (context, _) {
          final allSources = widget.progressService.allPodcasts;
          if (!allSources.contains(_selectedSource)) {
            _selectedSource = widget.progressService.selectedPodcast;
          }
          final visible = _filteredEpisodes();
          final heroTarget = _heroPlayTarget();
          final downloadedCount = _allEpisodes
              .where((ep) => widget.downloadService.isDownloaded(ep.id))
              .length;
          final heroArtworkUrl = _allEpisodes.isNotEmpty
              ? _allEpisodes.first.artworkUrl
              : _selectedSource.defaultArtworkUrl;

          return Stack(
            children: [
              RefreshIndicator(
                color: InnerFrenchColors.mint,
                onRefresh: () =>
                    _loadFeed(source: _selectedSource, silent: true),
                child: CustomScrollView(
                  slivers: [
                    // Spotify-style Collapsing Gradient Hero Header
                    SliverAppBar(
                      expandedHeight: 236,
                      pinned: true,
                      stretch: true,
                      backgroundColor: isDark
                          ? InnerFrenchColors.cobaltDeep
                          : InnerFrenchColors.cobalt,
                      title: Text(
                        _selectedSource.name,
                        style: const TextStyle(
                          color: InnerFrenchColors.cream,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                      actions: [
                        IconButton(
                          tooltip: 'Discover & add podcasts',
                          icon: const Icon(
                            Icons.add_circle_outline_rounded,
                            color: InnerFrenchColors.cream,
                          ),
                          onPressed: _openPodcastSearch,
                        ),
                        IconButton(
                          tooltip: isDark
                              ? 'Switch to innerFrench Cream theme'
                              : 'Switch to Spotify Midnight theme',
                          icon: Icon(
                            isDark
                                ? Icons.light_mode_rounded
                                : Icons.dark_mode_rounded,
                            color: InnerFrenchColors.cream,
                          ),
                          onPressed: widget.progressService.toggleThemeMode,
                        ),
                        IconButton(
                          tooltip: 'Settings',
                          icon: const Icon(
                            Icons.settings_rounded,
                            color: InnerFrenchColors.cream,
                          ),
                          onPressed: _openSettings,
                        ),
                      ],
                      flexibleSpace: FlexibleSpaceBar(
                        collapseMode: CollapseMode.pin,
                        background: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomCenter,
                              colors: isDark
                                  ? const [
                                      InnerFrenchColors.cobalt,
                                      Color(0xFF1A3A8A),
                                      InnerFrenchColors.midnight,
                                    ]
                                  : const [
                                      InnerFrenchColors.cobalt,
                                      Color(0xFF335AB5),
                                      InnerFrenchColors.cream,
                                    ],
                              stops: const [0.0, 0.58, 1.0],
                            ),
                          ),
                          child: SafeArea(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(18, 52, 18, 16),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  // Official Cover Art with innerFrench Editorial Shadow
                                  Container(
                                    width: 112,
                                    height: 112,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(16),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black
                                              .withValues(alpha: 0.4),
                                          blurRadius: 20,
                                          offset: const Offset(0, 8),
                                        ),
                                      ],
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(16),
                                      child: heroArtworkUrl.isNotEmpty
                                          ? Image.network(
                                              heroArtworkUrl,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, _, _) =>
                                                  Container(
                                                color: InnerFrenchColors.cream,
                                                alignment: Alignment.center,
                                                child: const Icon(
                                                  Icons.podcasts_rounded,
                                                  color:
                                                      InnerFrenchColors.cobalt,
                                                  size: 48,
                                                ),
                                              ),
                                            )
                                          : Container(
                                              color: InnerFrenchColors.cream,
                                              alignment: Alignment.center,
                                              child: const Icon(
                                                Icons.podcasts_rounded,
                                                color: InnerFrenchColors.cobalt,
                                                size: 48,
                                              ),
                                            ),
                                    ),
                                  ),
                                  const SizedBox(width: 16),
                                  Expanded(
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: InnerFrenchColors.rose
                                                .withValues(alpha: 0.25),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: const Text(
                                            'PODCAST ARCHIVE',
                                            style: TextStyle(
                                              color: InnerFrenchColors.cream,
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: 1.1,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          _selectedSource.subtitle,
                                          style: const TextStyle(
                                            color: InnerFrenchColors.cream,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '${_allEpisodes.length} episodes • $downloadedCount offline',
                                          style: TextStyle(
                                            color: InnerFrenchColors.cream
                                                .withValues(alpha: 0.8),
                                            fontSize: 12.5,
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        if (heroTarget != null)
                                          FilledButton.icon(
                                            onPressed: () {
                                              _onTapPlayEpisode(heroTarget);
                                              _openNowPlaying();
                                            },
                                            style: FilledButton.styleFrom(
                                              backgroundColor:
                                                  InnerFrenchColors.mint,
                                              foregroundColor:
                                                  InnerFrenchColors.midnight,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 16,
                                                vertical: 8,
                                              ),
                                              minimumSize: Size.zero,
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                            ),
                                            icon: const Icon(
                                              Icons.play_arrow_rounded,
                                              size: 20,
                                            ),
                                            label: Text(
                                              widget.progressService
                                                          .lastPlayedEpisodeIdFor(
                                                              _selectedSource) !=
                                                      null
                                                  ? 'Resume ${heroTarget.badgeLabel}'
                                                  : 'Start ${heroTarget.badgeLabel}',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 13,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),

                    // App Update Available Banner
                    if (widget.updateService?.hasUpdate ?? false)
                      SliverToBoxAdapter(
                        child: Container(
                          margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: InnerFrenchColors.mint.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: InnerFrenchColors.mint.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.system_update_rounded,
                                size: 18,
                                color: InnerFrenchColors.mint,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Update v${widget.updateService!.availableRelease!.version} available',
                                  style: TextStyle(
                                    color: cs.onSurface,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: _openSettings,
                                child: const Text(
                                  'Update',
                                  style: TextStyle(fontWeight: FontWeight.w800),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                    // Offline Notice Banner
                    if (_fromCache)
                      SliverToBoxAdapter(
                        child: Container(
                          margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: InnerFrenchColors.amber.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.cloud_off_rounded,
                                size: 18,
                                color: InnerFrenchColors.amber,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Offline mode — showing cached archive. Downloaded episodes play without internet.',
                                  style: TextStyle(
                                    color: cs.onSurface,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                    // Podcast Switcher + Search + Filter Chips + Sort
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                        child: Column(
                          children: [
                            _PodcastSwitcher(
                              sources: allSources,
                              selected: _selectedSource,
                              onSelected: _selectSource,
                              onAddPodcast: _openPodcastSearch,
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _searchController,
                              onChanged: (v) => setState(() => _query = v),
                              decoration: InputDecoration(
                                hintText:
                                    'Search ${_selectedSource.name} episodes...',
                                prefixIcon: const Icon(Icons.search_rounded),
                                suffixIcon: _query.isNotEmpty
                                    ? IconButton(
                                        icon: const Icon(Icons.clear_rounded),
                                        onPressed: () {
                                          _searchController.clear();
                                          setState(() => _query = '');
                                        },
                                      )
                                    : null,
                                filled: true,
                                fillColor: cs.surfaceContainerHigh,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 0,
                                  horizontal: 16,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: Row(
                                      children: [
                                        _FilterChip(
                                          label: 'All',
                                          selected:
                                              _filter == _EpisodeFilter.all,
                                          onTap: () => setState(() =>
                                              _filter = _EpisodeFilter.all),
                                        ),
                                        const SizedBox(width: 8),
                                        _FilterChip(
                                          label: 'Downloaded ($downloadedCount)',
                                          selected: _filter ==
                                              _EpisodeFilter.downloaded,
                                          onTap: () => setState(() => _filter =
                                              _EpisodeFilter.downloaded),
                                        ),
                                        const SizedBox(width: 8),
                                        _FilterChip(
                                          label: 'In Progress',
                                          selected: _filter ==
                                              _EpisodeFilter.inProgress,
                                          onTap: () => setState(() => _filter =
                                              _EpisodeFilter.inProgress),
                                        ),
                                        const SizedBox(width: 8),
                                        _FilterChip(
                                          label: 'Unplayed',
                                          selected: _filter ==
                                              _EpisodeFilter.unplayed,
                                          onTap: () => setState(() => _filter =
                                              _EpisodeFilter.unplayed),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                IconButton.filledTonal(
                                  tooltip: _newestFirst
                                      ? 'Sorted: Newest first'
                                      : 'Sorted: Oldest first (E01)',
                                  onPressed: () => setState(
                                    () => _newestFirst = !_newestFirst,
                                  ),
                                  icon: Icon(
                                    _newestFirst
                                        ? Icons.arrow_downward_rounded
                                        : Icons.arrow_upward_rounded,
                                    size: 18,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Body States
                    if (_loading)
                      const SliverFillRemaining(
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_error != null)
                      SliverFillRemaining(
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.wifi_off_rounded, size: 48),
                                const SizedBox(height: 12),
                                Text(
                                  'Could not load ${_selectedSource.name} feed',
                                  style: TextStyle(
                                    color: cs.onSurface,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 16,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _error!,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: cs.onSurfaceVariant,
                                    fontSize: 12.5,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                FilledButton(
                                  onPressed: () =>
                                      _loadFeed(source: _selectedSource),
                                  child: const Text('Retry'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    else if (visible.isEmpty)
                      SliverFillRemaining(
                        child: Center(
                          child: Text(
                            _filter == _EpisodeFilter.downloaded
                                ? 'No downloaded episodes yet.\nTap the download icon on any episode!'
                                : 'No episodes match your filter.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: cs.onSurfaceVariant),
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          4,
                          16,
                          116 + MediaQuery.viewPaddingOf(context).bottom,
                        ),
                        sliver: SliverList.separated(
                          itemCount: visible.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final ep = visible[index];
                            return ValueListenableBuilder<Episode?>(
                              valueListenable:
                                  widget.audioHandler.currentEpisodeNotifier,
                              builder: (context, currentEp, _) {
                                final isCurrent = currentEp?.id == ep.id;
                                return StreamBuilder<PlaybackState>(
                                  stream: widget.audioHandler.playbackState,
                                  builder: (context, stateSnap) {
                                    final isPlayingThis = isCurrent &&
                                        (stateSnap.data?.playing ?? false);
                                    return _EpisodeCard(
                                      episode: ep,
                                      isCurrent: isCurrent,
                                      isPlaying: isPlayingThis,
                                      progress: widget.progressService
                                          .getProgress(ep.id),
                                      downloadStatus: widget.downloadService
                                          .statusOf(ep.id),
                                      downloadProgress: widget.downloadService
                                          .progressOf(ep.id),
                                      hasTranscript: widget.transcriptService
                                          .hasTranscript(ep.id),
                                      onTapCard: () {
                                        if (!isCurrent) {
                                          _onTapPlayEpisode(ep);
                                        }
                                        _openNowPlaying();
                                      },
                                      onTapPlay: () => _onTapPlayEpisode(ep),
                                      onTapDownload: () =>
                                          _handleDownloadTap(ep),
                                    );
                                  },
                                );
                              },
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),

              // Floating Spotify-style Mini-Player Dock
              if (widget.showMiniPlayer)
                Positioned(
                  left: 10,
                  right: 10,
                  bottom: 10,
                  child: SafeArea(
                    top: false,
                    child: SpotifyMiniPlayer(
                      audioHandler: widget.audioHandler,
                      onTap: _openNowPlaying,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _handleDownloadTap(Episode ep) async {
    final status = widget.downloadService.statusOf(ep.id);
    if (status == DownloadStatus.downloading) {
      widget.downloadService.cancelDownload(ep.id);
      return;
    }
    if (status == DownloadStatus.downloaded) {
      final remove = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Remove Offline Episode?'),
          content: Text(
            'Delete the downloaded audio for "${ep.cleanTitle}" from device storage?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Remove'),
            ),
          ],
        ),
      );
      if (remove == true) {
        await widget.downloadService.deleteDownload(ep.id);
      }
      return;
    }

    try {
      await widget.downloadService.downloadEpisode(ep);
      final queuedTranscript = widget.downloadService.isDownloaded(ep.id) &&
          widget.transcriptService.enqueueBackgroundTranscription(
            episode: ep,
            downloads: widget.downloadService,
            progress: widget.progressService,
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              queuedTranscript
                  ? '${ep.badgeLabel} downloaded — generating Whisper transcript in background...'
                  : '${ep.badgeLabel} downloaded for offline playback!',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Download failed: $e')),
        );
      }
    }
  }
}

class _PodcastSwitcher extends StatelessWidget {
  final List<PodcastSource> sources;
  final PodcastSource selected;
  final ValueChanged<PodcastSource> onSelected;
  final VoidCallback onAddPodcast;

  const _PodcastSwitcher({
    required this.sources,
    required this.selected,
    required this.onSelected,
    required this.onAddPodcast,
  });

  Widget _buildPill(
    BuildContext context,
    PodcastSource source, {
    required bool expand,
  }) {
    final cs = Theme.of(context).colorScheme;
    final isSelected = source == selected;
    final pill = GestureDetector(
      onTap: () => onSelected(source),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        decoration: BoxDecoration(
          color: isSelected ? InnerFrenchColors.cobalt : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.podcasts_rounded,
              size: 16,
              color:
                  isSelected ? InnerFrenchColors.mint : cs.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                source.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isSelected ? InnerFrenchColors.cream : cs.onSurface,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return expand ? Expanded(child: pill) : pill;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final addBtn = InkWell(
      onTap: onAddPodcast,
      borderRadius: BorderRadius.circular(11),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
        decoration: BoxDecoration(
          color: InnerFrenchColors.cobalt.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.add_rounded,
              size: 16,
              color: Theme.of(context).brightness == Brightness.dark
                  ? InnerFrenchColors.mint
                  : InnerFrenchColors.cobalt,
            ),
            const SizedBox(width: 2),
            Text(
              'Add',
              style: TextStyle(
                color: Theme.of(context).brightness == Brightness.dark
                    ? InnerFrenchColors.mint
                    : InnerFrenchColors.cobalt,
                fontWeight: FontWeight.w800,
                fontSize: 12.5,
              ),
            ),
          ],
        ),
      ),
    );

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
      ),
      child: sources.length <= 2
          ? Row(
              children: [
                ...sources.map((s) => _buildPill(context, s, expand: true)),
                const SizedBox(width: 4),
                addBtn,
              ],
            )
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ...sources.map(
                    (s) => Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 160),
                        child: _buildPill(context, s, expand: false),
                      ),
                    ),
                  ),
                  addBtn,
                ],
              ),
            ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: InnerFrenchColors.cobalt,
      labelStyle: TextStyle(
        color: selected ? InnerFrenchColors.cream : cs.onSurface,
        fontWeight: FontWeight.w700,
        fontSize: 12.5,
      ),
      onSelected: (_) => onTap(),
    );
  }
}

class _EpisodeCard extends StatelessWidget {
  final Episode episode;
  final bool isCurrent;
  final bool isPlaying;
  final EpisodeProgress progress;
  final DownloadStatus downloadStatus;
  final double downloadProgress;
  final bool hasTranscript;
  final VoidCallback onTapCard;
  final VoidCallback onTapPlay;
  final VoidCallback onTapDownload;

  const _EpisodeCard({
    required this.episode,
    required this.isCurrent,
    required this.isPlaying,
    required this.progress,
    required this.downloadStatus,
    required this.downloadProgress,
    required this.hasTranscript,
    required this.onTapCard,
    required this.onTapPlay,
    required this.onTapDownload,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeAccent =
        isDark ? InnerFrenchColors.mint : InnerFrenchColors.cobalt;

    return Material(
      color: isCurrent
          ? (isDark
              ? InnerFrenchColors.cobalt.withValues(alpha: 0.25)
              : InnerFrenchColors.cobalt.withValues(alpha: 0.08))
          : cs.surfaceContainer,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTapCard,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Thumbnail + Episode Badge
                  Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.network(
                          episode.artworkUrl,
                          width: 58,
                          height: 58,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                            width: 58,
                            height: 58,
                            color: InnerFrenchColors.cobalt,
                            alignment: Alignment.center,
                            child: Text(
                              episode.badgeLabel,
                              style: const TextStyle(
                                color: InnerFrenchColors.cream,
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 4,
                        bottom: 4,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: InnerFrenchColors.cobaltDeep
                                .withValues(alpha: 0.88),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            episode.badgeLabel,
                            style: const TextStyle(
                              color: InnerFrenchColors.cream,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  // Text Details
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                episode.cleanTitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isCurrent ? activeAccent : cs.onSurface,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14.5,
                                  height: 1.25,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            if (progress.completed) ...[
                              Icon(
                                Icons.check_circle_rounded,
                                size: 13,
                                color: activeAccent,
                              ),
                              const SizedBox(width: 4),
                            ],
                            Expanded(
                              child: Text(
                                [
                                  if (episode.pubDateLabel.isNotEmpty)
                                    episode.pubDateLabel,
                                  if (episode.durationLabel.isNotEmpty)
                                    episode.durationLabel,
                                  if (episode.fileSizeLabel.isNotEmpty)
                                    episode.fileSizeLabel,
                                ].join(' • '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: cs.onSurfaceVariant,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            if (hasTranscript)
                              Container(
                                margin: const EdgeInsets.only(left: 6),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: activeAccent.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  'CC',
                                  style: TextStyle(
                                    color: activeAccent,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        if (episode.description.isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Text(
                            episode.description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: cs.onSurfaceVariant.withValues(alpha: 0.85),
                              fontSize: 12,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  // Compact Download + Play Action Column
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: onTapPlay,
                        style: IconButton.styleFrom(
                          backgroundColor: isCurrent
                              ? activeAccent
                              : cs.surfaceContainerHigh,
                          foregroundColor: isCurrent
                              ? (isDark
                                  ? InnerFrenchColors.midnight
                                  : InnerFrenchColors.cream)
                              : cs.onSurface,
                        ),
                        icon: Icon(
                          isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 20,
                        ),
                      ),
                      const SizedBox(height: 2),
                      _DownloadMiniButton(
                        status: downloadStatus,
                        progress: downloadProgress,
                        onTap: onTapDownload,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (progress.inProgress)
              LinearProgressIndicator(
                value: progress.fraction,
                minHeight: 3,
                backgroundColor: cs.outlineVariant.withValues(alpha: 0.35),
                valueColor: AlwaysStoppedAnimation(activeAccent),
              ),
          ],
        ),
      ),
    );
  }
}

class _DownloadMiniButton extends StatelessWidget {
  final DownloadStatus status;
  final double progress;
  final VoidCallback onTap;

  const _DownloadMiniButton({
    required this.status,
    required this.progress,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (status == DownloadStatus.downloading) {
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: SizedBox(
            width: 24,
            height: 24,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CircularProgressIndicator(
                  value: progress,
                  strokeWidth: 2.5,
                  color: InnerFrenchColors.mint,
                ),
                Text(
                  '${(progress * 100).round()}',
                  style: TextStyle(
                    color: cs.onSurface,
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (status == DownloadStatus.downloaded) {
      return IconButton(
        visualDensity: VisualDensity.compact,
        tooltip: 'Downloaded for offline use',
        onPressed: onTap,
        icon: const Icon(
          Icons.download_done_rounded,
          size: 20,
          color: InnerFrenchColors.mint,
        ),
      );
    }

    return IconButton(
      visualDensity: VisualDensity.compact,
      tooltip: 'Download episode',
      onPressed: onTap,
      icon: Icon(
        Icons.download_for_offline_outlined,
        size: 20,
        color: cs.onSurfaceVariant,
      ),
    );
  }
}

class SpotifyMiniPlayer extends StatelessWidget {
  final PodcastAudioHandler audioHandler;
  final VoidCallback onTap;

  const SpotifyMiniPlayer({
    super.key,
    required this.audioHandler,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Episode?>(
      valueListenable: audioHandler.currentEpisodeNotifier,
      builder: (context, episode, _) {
        if (episode == null) return const SizedBox.shrink();

        return GestureDetector(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: const LinearGradient(
                colors: [
                  InnerFrenchColors.cobalt,
                  Color(0xFF122C6F),
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.45),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: Image.network(
                          episode.artworkUrl,
                          width: 44,
                          height: 44,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                            width: 44,
                            height: 44,
                            color: InnerFrenchColors.cobaltDeep,
                            child: const Icon(
                              Icons.podcasts_rounded,
                              color: InnerFrenchColors.cream,
                              size: 22,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              episode.cleanTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: InnerFrenchColors.cream,
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                            const SizedBox(height: 2),
                            ValueListenableBuilder<bool>(
                              valueListenable:
                                  audioHandler.isOfflinePlaybackNotifier,
                              builder: (context, isOffline, _) {
                                return Text(
                                  '${episode.badgeLabel} • ${isOffline ? 'Offline' : 'Streaming'} • Tap for transcript',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: InnerFrenchColors.cream
                                        .withValues(alpha: 0.74),
                                    fontSize: 11.5,
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(
                          Icons.replay_5_rounded,
                          color: InnerFrenchColors.cream,
                        ),
                        onPressed: audioHandler.rewind5s,
                      ),
                      StreamBuilder<PlaybackState>(
                        stream: audioHandler.playbackState,
                        builder: (context, snap) {
                          final playing = snap.data?.playing ?? false;
                          return IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              playing
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: InnerFrenchColors.mint,
                              size: 30,
                            ),
                            onPressed: playing
                                ? audioHandler.pause
                                : audioHandler.play,
                          );
                        },
                      ),
                    ],
                  ),
                ),
                // Live thin progress bar at bottom edge like Spotify
                StreamBuilder<Duration>(
                  stream: audioHandler.positionStream,
                  initialData: audioHandler.currentPosition,
                  builder: (context, posSnap) {
                    final pos = posSnap.data ?? Duration.zero;
                    return StreamBuilder<Duration?>(
                      stream: audioHandler.durationStream,
                      initialData: audioHandler.currentDuration,
                      builder: (context, durSnap) {
                        final total = durSnap.data ?? episode.duration;
                        final fraction = total.inMilliseconds > 0
                            ? (pos.inMilliseconds / total.inMilliseconds)
                                .clamp(0.0, 1.0)
                            : 0.0;
                        return LinearProgressIndicator(
                          value: fraction,
                          minHeight: 2.5,
                          backgroundColor: Colors.white.withValues(alpha: 0.16),
                          valueColor: const AlwaysStoppedAnimation(
                            InnerFrenchColors.mint,
                          ),
                        );
                      },
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
