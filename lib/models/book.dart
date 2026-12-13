enum BookFormat {
  epub('epub', 'EPUB'),
  pdf('pdf', 'PDF');

  final String id;
  final String label;

  const BookFormat(this.id, this.label);

  static BookFormat fromId(String? raw) =>
      raw?.toLowerCase() == 'pdf' ? BookFormat.pdf : BookFormat.epub;
}

class BookItem {
  final String id;
  final String title;
  final String author;
  final BookFormat format;
  final String filePath;
  final String coverPath;
  final int lastChapterIndex;
  final double lastScrollOffset;
  final int lastPage;
  final int totalPages;
  final int addedAtMs;
  final int lastOpenedAtMs;

  const BookItem({
    required this.id,
    required this.title,
    this.author = '',
    required this.format,
    required this.filePath,
    this.coverPath = '',
    this.lastChapterIndex = 0,
    this.lastScrollOffset = 0.0,
    this.lastPage = 1,
    this.totalPages = 0,
    required this.addedAtMs,
    this.lastOpenedAtMs = 0,
  });

  double get progressFraction {
    if (totalPages <= 0) return 0.0;
    if (format == BookFormat.epub) {
      return ((lastChapterIndex + 1) / totalPages).clamp(0.0, 1.0);
    }
    return (lastPage / totalPages).clamp(0.0, 1.0);
  }

  String get progressLabel {
    if (totalPages <= 0) return 'New';
    if (format == BookFormat.epub) {
      return 'Ch. ${lastChapterIndex + 1} / $totalPages';
    }
    return 'Page $lastPage / $totalPages';
  }

  BookItem copyWith({
    String? title,
    String? author,
    String? coverPath,
    int? lastChapterIndex,
    double? lastScrollOffset,
    int? lastPage,
    int? totalPages,
    int? lastOpenedAtMs,
  }) {
    return BookItem(
      id: id,
      title: title ?? this.title,
      author: author ?? this.author,
      format: format,
      filePath: filePath,
      coverPath: coverPath ?? this.coverPath,
      lastChapterIndex: lastChapterIndex ?? this.lastChapterIndex,
      lastScrollOffset: lastScrollOffset ?? this.lastScrollOffset,
      lastPage: lastPage ?? this.lastPage,
      totalPages: totalPages ?? this.totalPages,
      addedAtMs: addedAtMs,
      lastOpenedAtMs: lastOpenedAtMs ?? this.lastOpenedAtMs,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'author': author,
        'format': format.id,
        'file_path': filePath,
        'cover_path': coverPath,
        'last_chapter_index': lastChapterIndex,
        'last_scroll_offset': lastScrollOffset,
        'last_page': lastPage,
        'total_pages': totalPages,
        'added_at_ms': addedAtMs,
        'last_opened_at_ms': lastOpenedAtMs,
      };

  factory BookItem.fromMap(Map<String, dynamic> map) => BookItem(
        id: (map['id'] ?? '').toString(),
        title: (map['title'] ?? 'Untitled').toString(),
        author: (map['author'] ?? '').toString(),
        format: BookFormat.fromId(map['format']?.toString()),
        filePath: (map['file_path'] ?? '').toString(),
        coverPath: (map['cover_path'] ?? '').toString(),
        lastChapterIndex: (map['last_chapter_index'] as num?)?.toInt() ?? 0,
        lastScrollOffset: (map['last_scroll_offset'] as num?)?.toDouble() ?? 0.0,
        lastPage: (map['last_page'] as num?)?.toInt() ?? 1,
        totalPages: (map['total_pages'] as num?)?.toInt() ?? 0,
        addedAtMs: (map['added_at_ms'] as num?)?.toInt() ?? 0,
        lastOpenedAtMs: (map['last_opened_at_ms'] as num?)?.toInt() ?? 0,
      );
}
