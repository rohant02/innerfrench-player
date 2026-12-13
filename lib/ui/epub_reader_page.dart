import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/book.dart';
import '../models/vocab_item.dart';
import '../services/book_library_service.dart';
import '../services/dictionary_service.dart';
import '../services/epub_parser.dart';
import '../services/progress_service.dart';
import '../services/vocab_service.dart';
import '../theme/innerfrench_theme.dart';
import 'save_vocab_sheet.dart';
import 'tappable_french_text.dart';
import 'word_lookup_sheet.dart';

class EpubReaderPage extends StatefulWidget {
  final BookItem book;
  final BookLibraryService bookLibraryService;
  final DictionaryService dictionaryService;
  final VocabService vocabService;
  final ProgressService progressService;

  const EpubReaderPage({
    super.key,
    required this.book,
    required this.bookLibraryService,
    required this.dictionaryService,
    required this.vocabService,
    required this.progressService,
  });

  @override
  State<EpubReaderPage> createState() => _EpubReaderPageState();
}

class _EpubReaderPageState extends State<EpubReaderPage> {
  final ScrollController _scrollController = ScrollController();

  ParsedEpub? _epub;
  String? _error;
  bool _loading = true;
  int _chapterIndex = 0;
  double _fontSize = 18.0;

  @override
  void initState() {
    super.initState();
    _chapterIndex = widget.book.lastChapterIndex;
    _loadBook();
  }

  @override
  void dispose() {
    _persistProgress();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadBook() async {
    try {
      final bytes = await File(widget.book.filePath).readAsBytes();
      final parsed = EpubParser.parseBytes(
        bytes,
        fallbackTitle: widget.book.title,
      );
      final clampedIndex =
          _chapterIndex.clamp(0, parsed.chapters.length - 1);
      if (mounted) {
        setState(() {
          _epub = parsed;
          _chapterIndex = clampedIndex;
          _loading = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollController.hasClients &&
              widget.book.lastScrollOffset > 0 &&
              clampedIndex == widget.book.lastChapterIndex) {
            final maxScroll = _scrollController.position.maxScrollExtent;
            _scrollController.jumpTo(
              widget.book.lastScrollOffset.clamp(0.0, maxScroll),
            );
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  void _persistProgress() {
    final epub = _epub;
    if (epub == null) return;
    final offset =
        _scrollController.hasClients ? _scrollController.offset : 0.0;
    widget.bookLibraryService.updateEpubProgress(
      bookId: widget.book.id,
      chapterIndex: _chapterIndex,
      scrollOffset: offset,
      totalChapters: epub.chapters.length,
    );
  }

  void _goToChapter(int index) {
    final epub = _epub;
    if (epub == null) return;
    final next = index.clamp(0, epub.chapters.length - 1);
    setState(() => _chapterIndex = next);
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    _persistProgress();
  }

  void _lookupWord(String word, String sentence, String chapterTitle) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => WordLookupSheet(
        rawWord: word,
        contextSentence: sentence,
        sourceType: VocabSourceType.epub,
        sourceTitle: widget.book.title,
        sourceLocation: chapterTitle,
        dictionaryService: widget.dictionaryService,
        vocabService: widget.vocabService,
      ),
    );
  }

  void _saveParagraph(String paragraph, String chapterTitle) {
    showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SaveVocabSheet(
        vocabService: widget.vocabService,
        initialTerm: paragraph,
        initialContextSentence: paragraph,
        sourceType: VocabSourceType.epub,
        sourceTitle: widget.book.title,
        sourceLocation: chapterTitle,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final epub = _epub;
    final currentChapter =
        (epub != null && _chapterIndex < epub.chapters.length)
            ? epub.chapters[_chapterIndex]
            : null;

    return Scaffold(
      backgroundColor:
          isDark ? InnerFrenchColors.midnight : InnerFrenchColors.cream,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.book.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
            ),
            if (currentChapter != null)
              Text(
                '${currentChapter.title} (${_chapterIndex + 1}/${epub!.chapters.length})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: cs.onSurfaceVariant,
                ),
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Smaller text',
            icon: const Icon(Icons.text_decrease_rounded),
            onPressed: () =>
                setState(() => _fontSize = (_fontSize - 1.5).clamp(14.0, 28.0)),
          ),
          IconButton(
            tooltip: 'Larger text',
            icon: const Icon(Icons.text_increase_rounded),
            onPressed: () =>
                setState(() => _fontSize = (_fontSize + 1.5).clamp(14.0, 28.0)),
          ),
          IconButton(
            tooltip: 'Toggle Cream / Midnight theme',
            icon: Icon(
              isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
            ),
            onPressed: widget.progressService.toggleThemeMode,
          ),
        ],
      ),
      drawer: epub == null
          ? null
          : Drawer(
              child: SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            epub.title,
                            style: TextStyle(
                              color: cs.onSurface,
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                          if (epub.author.isNotEmpty)
                            Text(
                              epub.author,
                              style: TextStyle(
                                color: cs.onSurfaceVariant,
                                fontSize: 12.5,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const Divider(),
                    Expanded(
                      child: ListView.builder(
                        itemCount: epub.chapters.length,
                        itemBuilder: (ctx, i) {
                          final selected = i == _chapterIndex;
                          return ListTile(
                            selected: selected,
                            leading: Text(
                              '${i + 1}',
                              style: TextStyle(
                                color: selected
                                    ? InnerFrenchColors.mint
                                    : cs.onSurfaceVariant,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            title: Text(
                              epub.chapters[i].title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: selected
                                    ? FontWeight.w800
                                    : FontWeight.w500,
                              ),
                            ),
                            onTap: () {
                              Navigator.pop(ctx);
                              _goToChapter(i);
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Could not open EPUB:\n$_error',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: cs.error),
                    ),
                  ),
                )
              : currentChapter == null
                  ? const Center(child: Text('Empty chapter'))
                  : Column(
                      children: [
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 6,
                          ),
                          color: cs.surfaceContainerHigh.withValues(alpha: 0.6),
                          child: Text(
                            'Tap any word for definition & conjugation • Long-press paragraph to save phrase',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: cs.onSurfaceVariant,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                        Expanded(
                          child: ListView.builder(
                            controller: _scrollController,
                            padding: const EdgeInsets.fromLTRB(20, 18, 20, 32),
                            itemCount: currentChapter.blocks.length,
                            itemBuilder: (context, i) {
                              final block = currentChapter.blocks[i];
                              final style = block.isHeading
                                  ? TextStyle(
                                      color: cs.onSurface,
                                      fontSize: _fontSize + 4,
                                      fontWeight: FontWeight.w800,
                                      height: 1.35,
                                    )
                                  : TextStyle(
                                      color: cs.onSurface,
                                      fontSize: _fontSize,
                                      height: 1.65,
                                    );
                              return Padding(
                                padding: EdgeInsets.only(
                                  top: block.isHeading ? 12 : 0,
                                  bottom: block.isHeading ? 14 : 16,
                                ),
                                child: GestureDetector(
                                  onLongPress: () => _saveParagraph(
                                    block.text,
                                    currentChapter.title,
                                  ),
                                  child: TappableFrenchText(
                                    text: block.text,
                                    style: style,
                                    onTapWord: (word, sentence) => _lookupWord(
                                      word,
                                      sentence,
                                      currentChapter.title,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        // Bottom Chapter Navigation Bar
                        SafeArea(
                          top: false,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainer,
                              border: Border(
                                top: BorderSide(
                                  color: cs.outlineVariant,
                                  width: 0.6,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                TextButton.icon(
                                  onPressed: _chapterIndex > 0
                                      ? () => _goToChapter(_chapterIndex - 1)
                                      : null,
                                  icon: const Icon(Icons.chevron_left_rounded),
                                  label: const Text('Prev'),
                                ),
                                Expanded(
                                  child: Text(
                                    'Chapter ${_chapterIndex + 1} of ${epub!.chapters.length}',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: cs.onSurfaceVariant,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed:
                                      _chapterIndex < epub.chapters.length - 1
                                          ? () =>
                                              _goToChapter(_chapterIndex + 1)
                                          : null,
                                  icon: const Icon(Icons.chevron_right_rounded),
                                  label: const Text('Next'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
    );
  }
}
