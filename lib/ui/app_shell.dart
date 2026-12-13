import 'package:material_ui/material_ui.dart';

import '../services/audio_handler.dart';
import '../services/book_library_service.dart';
import '../services/dictionary_service.dart';
import '../services/download_service.dart';
import '../services/feed_service.dart';
import '../services/podcast_search_service.dart';
import '../services/progress_service.dart';
import '../services/transcript_service.dart';
import '../services/update_service.dart';
import '../services/vocab_service.dart';
import '../theme/innerfrench_theme.dart';
import 'books_page.dart';
import 'home_page.dart';
import 'now_playing_sheet.dart';
import 'settings_sheet.dart';
import 'vocab_page.dart';

class AppShell extends StatefulWidget {
  final PodcastAudioHandler audioHandler;
  final FeedService feedService;
  final DownloadService downloadService;
  final ProgressService progressService;
  final TranscriptService transcriptService;
  final PodcastSearchService podcastSearchService;
  final UpdateService updateService;
  final VocabService vocabService;
  final DictionaryService dictionaryService;
  final BookLibraryService bookLibraryService;

  const AppShell({
    super.key,
    required this.audioHandler,
    required this.feedService,
    required this.downloadService,
    required this.progressService,
    required this.transcriptService,
    required this.podcastSearchService,
    required this.updateService,
    required this.vocabService,
    required this.dictionaryService,
    required this.bookLibraryService,
  });

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _tabIndex = 0;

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

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      body: Stack(
        children: [
          IndexedStack(
            index: _tabIndex,
            children: [
              HomePage(
                audioHandler: widget.audioHandler,
                feedService: widget.feedService,
                downloadService: widget.downloadService,
                progressService: widget.progressService,
                transcriptService: widget.transcriptService,
                podcastSearchService: widget.podcastSearchService,
                updateService: widget.updateService,
                vocabService: widget.vocabService,
                dictionaryService: widget.dictionaryService,
                showMiniPlayer: false,
              ),
              BooksPage(
                bookLibraryService: widget.bookLibraryService,
                dictionaryService: widget.dictionaryService,
                vocabService: widget.vocabService,
                progressService: widget.progressService,
              ),
              VocabPage(vocabService: widget.vocabService),
            ],
          ),
          Positioned(
            left: 10,
            right: 10,
            bottom: 8,
            child: SpotifyMiniPlayer(
              audioHandler: widget.audioHandler,
              onTap: _openNowPlaying,
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        backgroundColor: cs.surfaceContainer,
        indicatorColor: isDark
            ? InnerFrenchColors.cobalt
            : InnerFrenchColors.cobalt.withValues(alpha: 0.14),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.podcasts_outlined),
            selectedIcon: Icon(Icons.podcasts_rounded),
            label: 'Podcasts',
          ),
          const NavigationDestination(
            icon: Icon(Icons.menu_book_outlined),
            selectedIcon: Icon(Icons.menu_book_rounded),
            label: 'Books',
          ),
          NavigationDestination(
            icon: ListenableBuilder(
              listenable: widget.vocabService,
              builder: (_, _) => Badge(
                isLabelVisible: widget.vocabService.count > 0,
                label: Text('${widget.vocabService.count}'),
                child: const Icon(Icons.style_outlined),
              ),
            ),
            selectedIcon: const Icon(Icons.style_rounded),
            label: 'Vocab',
          ),
        ],
      ),
    );
  }
}
