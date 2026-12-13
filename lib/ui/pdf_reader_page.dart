import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';

import '../models/book.dart';
import '../models/vocab_item.dart';
import '../services/book_library_service.dart';
import '../services/dictionary_service.dart';
import '../services/vocab_service.dart';
import '../theme/innerfrench_theme.dart';
import 'save_vocab_sheet.dart';
import 'word_lookup_sheet.dart';

class PdfReaderPage extends StatefulWidget {
  final BookItem book;
  final BookLibraryService bookLibraryService;
  final DictionaryService dictionaryService;
  final VocabService vocabService;

  const PdfReaderPage({
    super.key,
    required this.book,
    required this.bookLibraryService,
    required this.dictionaryService,
    required this.vocabService,
  });

  @override
  State<PdfReaderPage> createState() => _PdfReaderPageState();
}

class _PdfReaderPageState extends State<PdfReaderPage> {
  final PdfViewerController _controller = PdfViewerController();

  int _currentPage = 1;
  int _totalPages = 0;
  String _selectedText = '';

  @override
  void initState() {
    super.initState();
    _currentPage = widget.book.lastPage > 0 ? widget.book.lastPage : 1;
    _totalPages = widget.book.totalPages;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _saveProgress(int page, int total) {
    if (total <= 0) return;
    widget.bookLibraryService.updatePdfProgress(
      bookId: widget.book.id,
      pageNumber: page,
      totalPages: total,
    );
  }

  void _lookupSelected() {
    final text = _selectedText.trim();
    if (text.isEmpty) return;
    final firstWord = text.split(RegExp(r'\s+')).first;
    _controller.clearSelection();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => WordLookupSheet(
        rawWord: firstWord,
        contextSentence: text,
        sourceType: VocabSourceType.pdf,
        sourceTitle: widget.book.title,
        sourceLocation: 'Page $_currentPage',
        dictionaryService: widget.dictionaryService,
        vocabService: widget.vocabService,
      ),
    );
  }

  void _saveSelected() {
    final text = _selectedText.trim();
    if (text.isEmpty) return;
    _controller.clearSelection();
    showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SaveVocabSheet(
        vocabService: widget.vocabService,
        initialTerm: text,
        initialContextSentence: text,
        sourceType: VocabSourceType.pdf,
        sourceTitle: widget.book.title,
        sourceLocation: 'Page $_currentPage',
      ),
    );
  }

  Future<void> _jumpToPageDialog() async {
    if (_totalPages <= 1) return;
    final ctrl = TextEditingController(text: '$_currentPage');
    final target = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Go to Page'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: InputDecoration(
            hintText: '1 – $_totalPages',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final n = int.tryParse(ctrl.text.trim());
              Navigator.pop(ctx, n);
            },
            child: const Text('Go'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (target != null && target >= 1 && target <= _totalPages) {
      _controller.jumpToPage(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasSelection = _selectedText.trim().isNotEmpty;

    return Scaffold(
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
            if (_totalPages > 0)
              Text(
                'Page $_currentPage of $_totalPages',
                style: TextStyle(
                  fontSize: 11.5,
                  color: cs.onSurfaceVariant,
                ),
              ),
          ],
        ),
        actions: [
          if (_totalPages > 1)
            IconButton(
              tooltip: 'Jump to page',
              icon: const Icon(Icons.pin_rounded),
              onPressed: _jumpToPageDialog,
            ),
        ],
      ),
      body: Stack(
        children: [
          SfPdfViewer.file(
            File(widget.book.filePath),
            controller: _controller,
            enableTextSelection: true,
            canShowTextSelectionMenu: false,
            onDocumentLoaded: (details) {
              final total = details.document.pages.count;
              if (mounted) {
                setState(() => _totalPages = total);
              }
              if (_currentPage > 1 && _currentPage <= total) {
                _controller.jumpToPage(_currentPage);
              }
              _saveProgress(_currentPage, total);
            },
            onPageChanged: (details) {
              final page = details.newPageNumber;
              if (mounted) {
                setState(() => _currentPage = page);
              }
              _saveProgress(page, _totalPages);
            },
            onTextSelectionChanged: (details) {
              final selected = (details.selectedText ?? '').trim();
              if (mounted) {
                setState(() => _selectedText = selected);
              }
            },
          ),
          if (hasSelection)
            Positioned(
              left: 14,
              right: 14,
              bottom: 14,
              child: SafeArea(
                top: false,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: InnerFrenchColors.mint.withValues(alpha: 0.45),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.35),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _selectedText,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: cs.onSurface,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _controller.clearSelection();
                              setState(() => _selectedText = '');
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.tonalIcon(
                              onPressed: _lookupSelected,
                              icon:
                                  const Icon(Icons.translate_rounded, size: 17),
                              label: const Text(
                                'Look Up',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: _saveSelected,
                              style: FilledButton.styleFrom(
                                backgroundColor: InnerFrenchColors.mint,
                                foregroundColor: InnerFrenchColors.midnight,
                              ),
                              icon: const Icon(
                                Icons.bookmark_add_rounded,
                                size: 17,
                              ),
                              label: const Text(
                                'Save Phrase',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
