import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';

import '../models/podcast_source.dart';
import '../services/podcast_search_service.dart';
import '../services/progress_service.dart';
import '../theme/innerfrench_theme.dart';

enum _DiscoverTab { search, rss }

/// Bottom sheet for discovering podcasts via the Apple Podcasts Search API
/// or subscribing via a direct RSS 2.0 feed URL.
class PodcastSearchSheet extends StatefulWidget {
  final PodcastSearchService searchService;
  final ProgressService progressService;
  final ValueChanged<PodcastSource> onSelectPodcast;

  const PodcastSearchSheet({
    super.key,
    required this.searchService,
    required this.progressService,
    required this.onSelectPodcast,
  });

  @override
  State<PodcastSearchSheet> createState() => _PodcastSearchSheetState();
}

class _PodcastSearchSheetState extends State<PodcastSearchSheet> {
  static const _quickSuggestions = [
    'French',
    'Coffee Break French',
    'News in Slow French',
    'Transfert',
    'France Inter',
    'Duolingo French',
  ];

  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _rssController = TextEditingController();

  _DiscoverTab _tab = _DiscoverTab.search;

  bool _searching = false;
  String? _searchError;
  bool _hasSearched = false;
  List<PodcastSearchResult> _results = const [];

  bool _inspectingRss = false;
  String? _rssError;
  RssFeedPreview? _rssPreview;

  @override
  void dispose() {
    _searchController.dispose();
    _rssController.dispose();
    super.dispose();
  }

  Future<void> _runSearch([String? overrideQuery]) async {
    final query = (overrideQuery ?? _searchController.text).trim();
    if (overrideQuery != null) {
      _searchController.text = query;
    }
    if (query.isEmpty) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _searchError = null;
      _hasSearched = true;
    });

    try {
      final results = await widget.searchService.searchApplePodcasts(query);
      if (mounted) {
        setState(() {
          _results = results;
          _searching = false;
        });
      }
    } on DioException catch (e) {
      if (mounted) {
        setState(() {
          _searching = false;
          _searchError = _friendlyNetworkError(e);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _searching = false;
          _searchError = 'Search failed: $e';
        });
      }
    }
  }

  Future<void> _inspectRss() async {
    final rawUrl = _rssController.text.trim();
    if (rawUrl.isEmpty) {
      setState(() => _rssError = 'Please paste an RSS 2.0 feed URL.');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _inspectingRss = true;
      _rssError = null;
      _rssPreview = null;
    });

    try {
      final preview = await widget.searchService.inspectRssFeed(rawUrl);
      if (mounted) {
        setState(() {
          _rssPreview = preview;
          _inspectingRss = false;
        });
      }
    } on FormatException catch (e) {
      if (mounted) {
        setState(() {
          _inspectingRss = false;
          _rssError = e.message;
        });
      }
    } on DioException catch (e) {
      if (mounted) {
        setState(() {
          _inspectingRss = false;
          _rssError = _friendlyNetworkError(e);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _inspectingRss = false;
          _rssError = 'Could not load feed: $e';
        });
      }
    }
  }

  String _friendlyNetworkError(DioException e) {
    if (e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.connectionTimeout) {
      return 'No internet connection or request timed out. Check your connection and try again.';
    }
    final status = e.response?.statusCode;
    if (status != null) {
      return 'Server returned HTTP $status. Check the URL and try again.';
    }
    return e.message ?? 'Network request failed.';
  }

  Future<void> _subscribeAndOpen(PodcastSource source) async {
    final saved = await widget.progressService.addCustomPodcast(source);
    widget.onSelectPodcast(saved);
    if (mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _subscribeOnly(PodcastSource source) async {
    await widget.progressService.addCustomPodcast(source);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Subscribed to ${source.name}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final media = MediaQuery.of(context);
    final bottomSpace =
        math.max(media.viewInsets.bottom, media.viewPadding.bottom);

    return Container(
      constraints: BoxConstraints(maxHeight: media.size.height * 0.92),
      padding: EdgeInsets.fromLTRB(20, 12, 20, bottomSpace + 20),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: ListenableBuilder(
        listenable: widget.progressService,
        builder: (context, _) {
          final customSubs = widget.progressService.customPodcasts;

          return Column(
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
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Discover & Add Podcasts',
                          style: TextStyle(
                            color: cs.onSurface,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Search Apple Podcasts or paste any RSS 2.0 feed URL',
                          style: TextStyle(
                            color: cs.onSurfaceVariant,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // Mode Toggle (Apple Podcasts Search vs Direct RSS URL)
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    _TabButton(
                      label: 'Apple Podcasts',
                      icon: Icons.search_rounded,
                      selected: _tab == _DiscoverTab.search,
                      onTap: () => setState(() => _tab = _DiscoverTab.search),
                    ),
                    _TabButton(
                      label: 'Custom RSS URL',
                      icon: Icons.rss_feed_rounded,
                      selected: _tab == _DiscoverTab.rss,
                      onTap: () => setState(() => _tab = _DiscoverTab.rss),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_tab == _DiscoverTab.search)
                        _buildSearchTab(cs)
                      else
                        _buildRssTab(cs),
                      if (customSubs.isNotEmpty) ...[
                        const SizedBox(height: 20),
                        Text(
                          'YOUR ADDED PODCASTS (${customSubs.length})',
                          style: TextStyle(
                            color: cs.onSurfaceVariant,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ...customSubs.map(
                          (sub) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _SubscribedRow(
                              source: sub,
                              isSelected:
                                  widget.progressService.selectedPodcast == sub,
                              onOpen: () {
                                widget.onSelectPodcast(sub);
                                Navigator.pop(context);
                              },
                              onRemove: () async {
                                await widget.progressService
                                    .removeCustomPodcast(sub.id);
                              },
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSearchTab(ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchController,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _runSearch(),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Search podcasts (e.g. French, News...)',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear_rounded),
                          onPressed: () {
                            _searchController.clear();
                            setState(() {
                              _results = const [];
                              _searchError = null;
                              _hasSearched = false;
                            });
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: cs.surfaceContainerHigh,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _searching ? null : () => _runSearch(),
              style: FilledButton.styleFrom(
                backgroundColor: InnerFrenchColors.cobalt,
                foregroundColor: InnerFrenchColors.cream,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Text(
                'Go',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        if (!_hasSearched && !_searching) ...[
          const SizedBox(height: 12),
          Text(
            'Try searching for:',
            style: TextStyle(
              color: cs.onSurfaceVariant,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _quickSuggestions
                .map(
                  (term) => ActionChip(
                    label: Text(term),
                    onPressed: () => _runSearch(term),
                  ),
                )
                .toList(),
          ),
        ],
        if (_searching) ...[
          const SizedBox(height: 28),
          const Center(
            child: Column(
              children: [
                CircularProgressIndicator(color: InnerFrenchColors.mint),
                SizedBox(height: 10),
                Text('Searching Apple Podcasts...'),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ] else if (_searchError != null) ...[
          const SizedBox(height: 16),
          _ErrorBanner(message: _searchError!),
        ] else if (_hasSearched && _results.isEmpty) ...[
          const SizedBox(height: 24),
          Center(
            child: Text(
              'No podcasts with public RSS feeds found for "${_searchController.text.trim()}".',
              textAlign: TextAlign.center,
              style: TextStyle(color: cs.onSurfaceVariant),
            ),
          ),
        ] else if (_results.isNotEmpty) ...[
          const SizedBox(height: 12),
          ..._results.map((result) {
            final existing =
                widget.progressService.findPodcastByFeedUrl(result.feedUrl);
            final subscribed = existing != null;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _SearchResultCard(
                result: result,
                subscribed: subscribed,
                onTapCard: () {
                  if (existing != null) {
                    widget.onSelectPodcast(existing);
                    Navigator.pop(context);
                  } else {
                    _subscribeAndOpen(result.toPodcastSource());
                  }
                },
                onTapSubscribe: () {
                  if (existing != null) {
                    widget.onSelectPodcast(existing);
                    Navigator.pop(context);
                  } else {
                    _subscribeOnly(result.toPodcastSource());
                  }
                },
              ),
            );
          }),
        ],
      ],
    );
  }

  Widget _buildRssTab(ColorScheme cs) {
    final preview = _rssPreview;
    final existing = preview != null
        ? widget.progressService.findPodcastByFeedUrl(preview.source.feedUrl)
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Paste any podcast RSS 2.0 XML URL to preview its episodes and subscribe.',
          style: TextStyle(
            color: cs.onSurfaceVariant,
            fontSize: 12.5,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _rssController,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _inspectRss(),
          decoration: InputDecoration(
            hintText: 'https://feeds.example.com/podcast.xml',
            prefixIcon: const Icon(Icons.link_rounded),
            filled: true,
            fillColor: cs.surfaceContainerHigh,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _inspectingRss ? null : _inspectRss,
            style: FilledButton.styleFrom(
              backgroundColor: InnerFrenchColors.cobalt,
              foregroundColor: InnerFrenchColors.cream,
              padding: const EdgeInsets.symmetric(vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: _inspectingRss
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: InnerFrenchColors.cream,
                    ),
                  )
                : const Icon(Icons.rss_feed_rounded),
            label: Text(
              _inspectingRss ? 'Checking feed...' : 'Preview RSS Feed',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ),
        if (_rssError != null) ...[
          const SizedBox(height: 12),
          _ErrorBanner(message: _rssError!),
        ],
        if (preview != null) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: InnerFrenchColors.mint.withValues(alpha: 0.45),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _PodcastThumb(
                      url: preview.source.defaultArtworkUrl,
                      size: 56,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            preview.source.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: cs.onSurface,
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${preview.source.artist} • ${preview.episodeCount} episodes',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: cs.onSurfaceVariant,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () {
                      if (existing != null) {
                        widget.onSelectPodcast(existing);
                        Navigator.pop(context);
                      } else {
                        _subscribeAndOpen(preview.source);
                      }
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: InnerFrenchColors.mint,
                      foregroundColor: InnerFrenchColors.midnight,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: Icon(
                      existing != null
                          ? Icons.open_in_new_rounded
                          : Icons.add_rounded,
                    ),
                    label: Text(
                      existing != null ? 'Open Podcast' : 'Subscribe & Open',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _TabButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _TabButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          decoration: BoxDecoration(
            color: selected ? InnerFrenchColors.cobalt : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? InnerFrenchColors.mint : cs.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected ? InnerFrenchColors.cream : cs.onSurface,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchResultCard extends StatelessWidget {
  final PodcastSearchResult result;
  final bool subscribed;
  final VoidCallback onTapCard;
  final VoidCallback onTapSubscribe;

  const _SearchResultCard({
    required this.result,
    required this.subscribed,
    required this.onTapCard,
    required this.onTapSubscribe,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final metaParts = <String>[
      result.artist,
      if (result.episodeCount != null && result.episodeCount! > 0)
        '${result.episodeCount} eps',
      if (result.genre != null) result.genre!,
    ];

    return Material(
      color: cs.surfaceContainer,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTapCard,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              _PodcastThumb(url: result.artworkUrl, size: 52),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      result.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: cs.onSurface,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      metaParts.join(' • '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: cs.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (subscribed)
                FilledButton.tonalIcon(
                  onPressed: onTapSubscribe,
                  style: FilledButton.styleFrom(
                    backgroundColor:
                        InnerFrenchColors.mint.withValues(alpha: 0.2),
                    foregroundColor: InnerFrenchColors.mint,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.check_rounded, size: 16),
                  label: const Text(
                    'Open',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                )
              else
                FilledButton(
                  onPressed: onTapSubscribe,
                  style: FilledButton.styleFrom(
                    backgroundColor: InnerFrenchColors.cobalt,
                    foregroundColor: InnerFrenchColors.cream,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    'Add',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SubscribedRow extends StatelessWidget {
  final PodcastSource source;
  final bool isSelected;
  final VoidCallback onOpen;
  final VoidCallback onRemove;

  const _SubscribedRow({
    required this.source,
    required this.isSelected,
    required this.onOpen,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainer,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              _PodcastThumb(url: source.defaultArtworkUrl, size: 40),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      source.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: cs.onSurface,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    Text(
                      isSelected ? 'Active podcast' : source.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isSelected
                            ? InnerFrenchColors.mint
                            : cs.onSurfaceVariant,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Remove podcast',
                icon: Icon(
                  Icons.delete_outline_rounded,
                  color: cs.error,
                  size: 20,
                ),
                onPressed: onRemove,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PodcastThumb extends StatelessWidget {
  final String url;
  final double size;

  const _PodcastThumb({required this.url, required this.size});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: url.isNotEmpty
          ? Image.network(
              url,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _fallback(),
            )
          : _fallback(),
    );
  }

  Widget _fallback() => Container(
        width: size,
        height: size,
        color: InnerFrenchColors.cobalt,
        alignment: Alignment.center,
        child: Icon(
          Icons.podcasts_rounded,
          color: InnerFrenchColors.cream,
          size: size * 0.5,
        ),
      );
}

class _ErrorBanner extends StatelessWidget {
  final String message;

  const _ErrorBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.errorContainer.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, color: cs.error, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: cs.onSurface, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }
}
