import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../models/book.dart';
import 'epub_parser.dart';

class BookLibraryService extends ChangeNotifier {
  static const String _dbFileName = 'books.db';
  static const String _tableName = 'books';

  Database? _db;
  late Directory _booksDir;
  bool _initialized = false;
  final List<BookItem> _books = [];

  List<BookItem> get books => List.unmodifiable(_books);
  int get count => _books.length;

  Future<void> init() async {
    if (_initialized) return;
    final docs = await getApplicationDocumentsDirectory();
    _booksDir = Directory('${docs.path}${Platform.pathSeparator}books');
    if (!await _booksDir.exists()) {
      await _booksDir.create(recursive: true);
    }

    final dbPath = '${docs.path}${Platform.pathSeparator}$_dbFileName';
    _db = await openDatabase(
      dbPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $_tableName (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            author TEXT NOT NULL DEFAULT '',
            format TEXT NOT NULL,
            file_path TEXT NOT NULL,
            cover_path TEXT NOT NULL DEFAULT '',
            last_chapter_index INTEGER NOT NULL DEFAULT 0,
            last_scroll_offset REAL NOT NULL DEFAULT 0.0,
            last_page INTEGER NOT NULL DEFAULT 1,
            total_pages INTEGER NOT NULL DEFAULT 0,
            added_at_ms INTEGER NOT NULL,
            last_opened_at_ms INTEGER NOT NULL DEFAULT 0
          )
        ''');
      },
    );

    await _reload();
    _initialized = true;
    notifyListeners();
  }

  Future<void> _reload() async {
    final db = _db;
    if (db == null) return;
    final rows = await db.query(
      _tableName,
      orderBy: 'CASE WHEN last_opened_at_ms > 0 THEN last_opened_at_ms ELSE added_at_ms END DESC',
    );
    _books
      ..clear()
      ..addAll(rows.map(BookItem.fromMap));
  }

  /// Prompts the user to pick an `.epub` or `.pdf` file and imports it locally.
  Future<BookItem?> importBook() async {
    await init();
    final pickedFiles = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['epub', 'pdf'],
    );
    if (pickedFiles.isEmpty) return null;

    final picked = pickedFiles.first;
    final ext = (picked.extension ?? '').toLowerCase();
    if (ext != 'epub' && ext != 'pdf') {
      throw const FormatException('Please select an EPUB or PDF file.');
    }

    final bytes = await picked.readAsBytes();
    if (bytes.isEmpty) {
      throw const FormatException('The selected file is empty.');
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final id = 'book_${now}_${picked.name.hashCode.abs()}';
    final destFile = File('${_booksDir.path}${Platform.pathSeparator}$id.$ext');
    await destFile.writeAsBytes(bytes, flush: true);

    final baseName = picked.name.replaceAll(RegExp(r'\.(epub|pdf)$', caseSensitive: false), '').trim();
    var title = baseName.isNotEmpty ? baseName : 'Untitled Book';
    var author = '';
    var coverPath = '';
    var totalPages = 0;

    if (ext == 'epub') {
      final parsed = EpubParser.parseBytes(bytes, fallbackTitle: title);
      title = parsed.title;
      author = parsed.author;
      totalPages = parsed.chapters.length;
      if (parsed.coverBytes != null && parsed.coverBytes!.isNotEmpty) {
        final coverFile = File(
          '${_booksDir.path}${Platform.pathSeparator}${id}_cover.${parsed.coverExtension}',
        );
        await coverFile.writeAsBytes(parsed.coverBytes!, flush: true);
        coverPath = coverFile.path;
      }
    }

    final item = BookItem(
      id: id,
      title: title,
      author: author,
      format: ext == 'pdf' ? BookFormat.pdf : BookFormat.epub,
      filePath: destFile.path,
      coverPath: coverPath,
      totalPages: totalPages,
      addedAtMs: now,
      lastOpenedAtMs: now,
    );

    await _db!.insert(
      _tableName,
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await _reload();
    notifyListeners();
    return item;
  }

  Future<void> updateEpubProgress({
    required String bookId,
    required int chapterIndex,
    required double scrollOffset,
    required int totalChapters,
  }) async {
    await init();
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db!.update(
      _tableName,
      {
        'last_chapter_index': chapterIndex,
        'last_scroll_offset': scrollOffset,
        'total_pages': totalChapters,
        'last_opened_at_ms': now,
      },
      where: 'id = ?',
      whereArgs: [bookId],
    );
    final idx = _books.indexWhere((b) => b.id == bookId);
    if (idx != -1) {
      _books[idx] = _books[idx].copyWith(
        lastChapterIndex: chapterIndex,
        lastScrollOffset: scrollOffset,
        totalPages: totalChapters,
        lastOpenedAtMs: now,
      );
      notifyListeners();
    }
  }

  Future<void> updatePdfProgress({
    required String bookId,
    required int pageNumber,
    required int totalPages,
  }) async {
    await init();
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db!.update(
      _tableName,
      {
        'last_page': pageNumber,
        'total_pages': totalPages,
        'last_opened_at_ms': now,
      },
      where: 'id = ?',
      whereArgs: [bookId],
    );
    final idx = _books.indexWhere((b) => b.id == bookId);
    if (idx != -1) {
      _books[idx] = _books[idx].copyWith(
        lastPage: pageNumber,
        totalPages: totalPages,
        lastOpenedAtMs: now,
      );
      notifyListeners();
    }
  }

  Future<void> deleteBook(String bookId) async {
    await init();
    final idx = _books.indexWhere((b) => b.id == bookId);
    if (idx != -1) {
      final b = _books[idx];
      for (final p in [b.filePath, b.coverPath]) {
        if (p.isNotEmpty) {
          try {
            final f = File(p);
            if (await f.exists()) await f.delete();
          } catch (_) {}
        }
      }
    }
    await _db!.delete(_tableName, where: 'id = ?', whereArgs: [bookId]);
    _books.removeWhere((b) => b.id == bookId);
    notifyListeners();
  }
}
