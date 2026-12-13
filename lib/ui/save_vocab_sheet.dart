import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/vocab_item.dart';
import '../services/vocab_service.dart';
import '../theme/innerfrench_theme.dart';

/// Bottom sheet for saving a new French word/phrase or editing an existing [VocabItem].
class SaveVocabSheet extends StatefulWidget {
  final VocabService vocabService;
  final VocabItem? existing;
  final String initialTerm;
  final String initialLemma;
  final String initialTranslation;
  final String initialContextSentence;
  final VocabSourceType sourceType;
  final String sourceTitle;
  final String sourceLocation;

  const SaveVocabSheet({
    super.key,
    required this.vocabService,
    this.existing,
    this.initialTerm = '',
    this.initialLemma = '',
    this.initialTranslation = '',
    this.initialContextSentence = '',
    this.sourceType = VocabSourceType.manual,
    this.sourceTitle = '',
    this.sourceLocation = '',
  });

  @override
  State<SaveVocabSheet> createState() => _SaveVocabSheetState();
}

class _SaveVocabSheetState extends State<SaveVocabSheet> {
  late final TextEditingController _termCtrl;
  late final TextEditingController _translationCtrl;
  late final TextEditingController _lemmaCtrl;
  late final TextEditingController _contextCtrl;
  late final TextEditingController _notesCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _termCtrl = TextEditingController(text: e?.term ?? widget.initialTerm);
    _translationCtrl = TextEditingController(
      text: e?.translation ?? widget.initialTranslation,
    );
    _lemmaCtrl = TextEditingController(text: e?.lemma ?? widget.initialLemma);
    _contextCtrl = TextEditingController(
      text: e?.contextSentence ?? widget.initialContextSentence,
    );
    _notesCtrl = TextEditingController(text: e?.notes ?? '');
  }

  @override
  void dispose() {
    _termCtrl.dispose();
    _translationCtrl.dispose();
    _lemmaCtrl.dispose();
    _contextCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final term = _termCtrl.text.trim();
    if (term.isEmpty) return;

    setState(() => _saving = true);
    try {
      if (widget.existing != null) {
        await widget.vocabService.updateItem(
          widget.existing!.copyWith(
            term: term,
            lemma: _lemmaCtrl.text.trim(),
            translation: _translationCtrl.text.trim(),
            contextSentence: _contextCtrl.text.trim(),
            notes: _notesCtrl.text.trim(),
          ),
        );
      } else {
        await widget.vocabService.saveItem(
          term: term,
          lemma: _lemmaCtrl.text.trim(),
          translation: _translationCtrl.text.trim(),
          contextSentence: _contextCtrl.text.trim(),
          sourceType: widget.sourceType,
          sourceTitle: widget.sourceTitle,
          sourceLocation: widget.sourceLocation,
          notes: _notesCtrl.text.trim(),
        );
      }
      if (mounted) Navigator.pop(context, true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final media = MediaQuery.of(context);
    final bottomSpace =
        math.max(media.viewInsets.bottom, media.viewPadding.bottom);
    final isEditing = widget.existing != null;

    return Container(
      constraints: BoxConstraints(maxHeight: media.size.height * 0.92),
      padding: EdgeInsets.fromLTRB(20, 12, 20, bottomSpace + 20),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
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
              isEditing ? 'Edit Saved Phrase' : 'Save to Vocab',
              style: TextStyle(
                color: cs.onSurface,
                fontSize: 19,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (widget.sourceTitle.isNotEmpty ||
                (widget.existing?.sourceTitle.isNotEmpty ?? false)) ...[
              const SizedBox(height: 4),
              Text(
                widget.existing != null
                    ? '${widget.existing!.sourceTitle}${widget.existing!.sourceLocation.isNotEmpty ? ' • ${widget.existing!.sourceLocation}' : ''}'
                    : '${widget.sourceTitle}${widget.sourceLocation.isNotEmpty ? ' • ${widget.sourceLocation}' : ''}',
                style: TextStyle(
                  color: cs.onSurfaceVariant,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 14),
            TextField(
              controller: _termCtrl,
              maxLines: 2,
              minLines: 1,
              decoration: InputDecoration(
                labelText: 'French word or phrase *',
                filled: true,
                fillColor: cs.surfaceContainerHigh,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _translationCtrl,
              maxLines: 2,
              minLines: 1,
              decoration: InputDecoration(
                labelText: 'Meaning / Translation (optional)',
                filled: true,
                fillColor: cs.surfaceContainerHigh,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _lemmaCtrl,
              decoration: InputDecoration(
                labelText: 'Base verb / infinitive (optional)',
                filled: true,
                fillColor: cs.surfaceContainerHigh,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _contextCtrl,
              maxLines: 3,
              minLines: 1,
              decoration: InputDecoration(
                labelText: 'Context sentence (optional)',
                filled: true,
                fillColor: cs.surfaceContainerHigh,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _notesCtrl,
              maxLines: 2,
              minLines: 1,
              decoration: InputDecoration(
                labelText: 'Grammar / notes (optional)',
                filled: true,
                fillColor: cs.surfaceContainerHigh,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: InnerFrenchColors.mint,
                  foregroundColor: InnerFrenchColors.midnight,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.bookmark_added_rounded),
                label: Text(
                  isEditing ? 'Update Card' : 'Save Card',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
