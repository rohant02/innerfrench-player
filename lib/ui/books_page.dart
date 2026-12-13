import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/book.dart';
import '../services/book_library_service.dart';
import '../services/dictionary_service.dart';
import '../services/progress_service.dart';
import '../services/vocab_service.dart';
import '../theme/innerfrench_theme.dart';
import 'epub_reader_page.dart';
import 'pdf_reader_page.dart';

class BooksPage extends StatefulWidget {
  final BookLibraryService bookLibraryService;
  final DictionaryService dictionaryService;
  final VocabService vocabService;
  final ProgressService progressService;

  const BooksPage({
    super.key,
    required this.bookLibraryService,
    required this.dictionaryService,
    required this.vocabService,
    required this.progressService,
  });

  @override
  State<BooksPage> createState() => _BooksPageState();
}

class _BooksPageState extends State<BooksPage> {
  bool _importing = false;

  Future<void> _importBook() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final book = await widget.bookLibraryService.importBook();
      if (book != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Added "${book.title}" to your library')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Import failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  void _openBook(BookItem book) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => book.format == BookFormat.pdf
            ? PdfReaderPage(
                book: book,
                bookLibraryService: widget.bookLibraryService,
                dictionaryService: widget.dictionaryService,
                vocabService: widget.vocabService,
              )
            : EpubReaderPage(
                book: book,
                bookLibraryService: widget.bookLibraryService,
                dictionaryService: widget.dictionaryService,
                vocabService: widget.vocabService,
                progressService: widget.progressService,
              ),
      ),
    );
  }

  Future<void> _confirmDelete(BookItem book) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Book?'),
        content: Text('Delete "${book.title}" from your local library?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await widget.bookLibraryService.deleteBook(book.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? InnerFrenchColors.mint : InnerFrenchColors.cobalt;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'French Books',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          FilledButton.tonalIcon(
            onPressed: _importing ? null : _importBook,
            icon: _importing
                ? const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.add_rounded, size: 18),
            label: const Text(
              'Import',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([
          widget.bookLibraryService,
          widget.dictionaryService,
        ]),
        builder: (context, _) {
          final books = widget.bookLibraryService.books;
          final dictReady = widget.dictionaryService.isDownloaded;
          final dictDownloading = widget.dictionaryService.isDownloading;

          return Column(
            children: [
              if (!dictReady)
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: InnerFrenchColors.cobalt.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.translate_rounded, color: accent, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          dictDownloading
                              ? (widget.dictionaryService.statusMessage ??
                                  'Downloading offline dictionary...')
                              : 'Download the offline French dictionary & verb conjugator (~13 MB) for instant tap-to-lookup while reading.',
                          style: TextStyle(
                            color: cs.onSurface,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (!dictDownloading)
                        TextButton(
                          onPressed: widget.dictionaryService.downloadDictionary,
                          child: const Text(
                            'Get',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: books.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(28),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 72,
                                height: 72,
                                decoration: BoxDecoration(
                                  color: InnerFrenchColors.cobalt
                                      .withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: const Icon(
                                  Icons.menu_book_rounded,
                                  size: 38,
                                  color: InnerFrenchColors.mint,
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Your French Bookshelf is Empty',
                                style: TextStyle(
                                  color: cs.onSurface,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Import any French EPUB or PDF book from your phone. Tap any word for offline definitions & verb conjugations, or long-press to save phrases for Anki.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: cs.onSurfaceVariant,
                                  fontSize: 13.5,
                                  height: 1.45,
                                ),
                              ),
                              const SizedBox(height: 18),
                              FilledButton.icon(
                                onPressed: _importing ? null : _importBook,
                                style: FilledButton.styleFrom(
                                  backgroundColor: InnerFrenchColors.mint,
                                  foregroundColor: InnerFrenchColors.midnight,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 12,
                                  ),
                                ),
                                icon: const Icon(Icons.file_open_rounded),
                                label: const Text(
                                  'Import EPUB or PDF',
                                  style: TextStyle(fontWeight: FontWeight.w800),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 120),
                        itemCount: books.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, i) {
                          final book = books[i];
                          return _BookCard(
                            book: book,
                            accent: accent,
                            onTap: () => _openBook(book),
                            onDelete: () => _confirmDelete(book),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _BookCard extends StatelessWidget {
  final BookItem book;
  final Color accent;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _BookCard({
    required this.book,
    required this.accent,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasCover =
        book.coverPath.isNotEmpty && File(book.coverPath).existsSync();

    return Material(
      color: cs.surfaceContainer,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: hasCover
                        ? Image.file(
                            File(book.coverPath),
                            width: 54,
                            height: 74,
                            fit: BoxFit.cover,
                          )
                        : Container(
                            width: 54,
                            height: 74,
                            color: InnerFrenchColors.cobalt,
                            alignment: Alignment.center,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  book.format == BookFormat.pdf
                                      ? Icons.picture_as_pdf_rounded
                                      : Icons.menu_book_rounded,
                                  color: InnerFrenchColors.cream,
                                  size: 24,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  book.format.label,
                                  style: const TextStyle(
                                    color: InnerFrenchColors.mint,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                book.format.label,
                                style: TextStyle(
                                  color: accent,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              book.progressLabel,
                              style: TextStyle(
                                color: cs.onSurfaceVariant,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          book.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: cs.onSurface,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                        if (book.author.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            book.author,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: cs.onSurfaceVariant,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove book',
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      color: cs.onSurfaceVariant,
                      size: 20,
                    ),
                    onPressed: onDelete,
                  ),
                ],
              ),
            ),
            if (book.progressFraction > 0)
              LinearProgressIndicator(
                value: book.progressFraction,
                minHeight: 3,
                backgroundColor: cs.outlineVariant.withValues(alpha: 0.35),
                valueColor: AlwaysStoppedAnimation(accent),
              ),
          ],
        ),
      ),
    );
  }
}
