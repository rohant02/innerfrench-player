enum VocabSourceType {
  podcast('podcast', 'Podcast'),
  epub('epub', 'EPUB'),
  pdf('pdf', 'PDF'),
  manual('manual', 'Manual');

  final String id;
  final String label;

  const VocabSourceType(this.id, this.label);

  static VocabSourceType fromId(String? raw) {
    for (final t in VocabSourceType.values) {
      if (t.id == raw) return t;
    }
    return VocabSourceType.manual;
  }
}

class VocabItem {
  final String id;
  final String term;
  final String lemma;
  final String translation;
  final String contextSentence;
  final VocabSourceType sourceType;
  final String sourceTitle;
  final String sourceLocation;
  final String notes;
  final int createdAtMs;

  const VocabItem({
    required this.id,
    required this.term,
    this.lemma = '',
    this.translation = '',
    this.contextSentence = '',
    this.sourceType = VocabSourceType.manual,
    this.sourceTitle = '',
    this.sourceLocation = '',
    this.notes = '',
    required this.createdAtMs,
  });

  VocabItem copyWith({
    String? term,
    String? lemma,
    String? translation,
    String? contextSentence,
    VocabSourceType? sourceType,
    String? sourceTitle,
    String? sourceLocation,
    String? notes,
  }) {
    return VocabItem(
      id: id,
      term: term ?? this.term,
      lemma: lemma ?? this.lemma,
      translation: translation ?? this.translation,
      contextSentence: contextSentence ?? this.contextSentence,
      sourceType: sourceType ?? this.sourceType,
      sourceTitle: sourceTitle ?? this.sourceTitle,
      sourceLocation: sourceLocation ?? this.sourceLocation,
      notes: notes ?? this.notes,
      createdAtMs: createdAtMs,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'term': term,
        'lemma': lemma,
        'translation': translation,
        'context_sentence': contextSentence,
        'source_type': sourceType.id,
        'source_title': sourceTitle,
        'source_location': sourceLocation,
        'notes': notes,
        'created_at_ms': createdAtMs,
      };

  factory VocabItem.fromMap(Map<String, dynamic> map) => VocabItem(
        id: (map['id'] ?? '').toString(),
        term: (map['term'] ?? '').toString(),
        lemma: (map['lemma'] ?? '').toString(),
        translation: (map['translation'] ?? '').toString(),
        contextSentence: (map['context_sentence'] ?? '').toString(),
        sourceType: VocabSourceType.fromId(map['source_type']?.toString()),
        sourceTitle: (map['source_title'] ?? '').toString(),
        sourceLocation: (map['source_location'] ?? '').toString(),
        notes: (map['notes'] ?? '').toString(),
        createdAtMs: (map['created_at_ms'] as num?)?.toInt() ?? 0,
      );
}
