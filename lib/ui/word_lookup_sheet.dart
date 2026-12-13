import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/vocab_item.dart';
import '../services/dictionary_service.dart';
import '../services/vocab_service.dart';
import '../theme/innerfrench_theme.dart';
import 'save_vocab_sheet.dart';

/// Shared bottom sheet opened when tapping any French word in a podcast transcript
/// or EPUB/PDF book. Displays offline definitions, conjugation form analysis,
/// expandable conjugation tables, and 1-tap saving to Vocab / Anki.
class WordLookupSheet extends StatefulWidget {
  final String rawWord;
  final String contextSentence;
  final VocabSourceType sourceType;
  final String sourceTitle;
  final String sourceLocation;
  final DictionaryService dictionaryService;
  final VocabService vocabService;

  const WordLookupSheet({
    super.key,
    required this.rawWord,
    required this.contextSentence,
    required this.sourceType,
    required this.sourceTitle,
    required this.sourceLocation,
    required this.dictionaryService,
    required this.vocabService,
  });

  @override
  State<WordLookupSheet> createState() => _WordLookupSheetState();
}

class _WordLookupSheetState extends State<WordLookupSheet> {
  static const _pronouns6 = ['je', 'tu', 'il/elle', 'nous', 'vous', 'ils/elles'];
  static const _pronounsImp = ['tu', 'nous', 'vous'];
  static const _pronounsPp = ['masc. sg.', 'masc. pl.', 'fém. sg.', 'fém. pl.'];

  DictionaryLookupResult? _result;
  bool _loading = true;
  bool _showFullTable = false;
  String? _selectedTense;

  @override
  void initState() {
    super.initState();
    _runLookup();
  }

  Future<void> _runLookup() async {
    setState(() => _loading = true);
    final res = await widget.dictionaryService.lookupWord(widget.rawWord);
    if (mounted) {
      setState(() {
        _result = res;
        _loading = false;
        if (res.conjugationTable.isNotEmpty) {
          _selectedTense = res.conjugationTable.keys.first;
        }
      });
    }
  }

  Future<void> _openSaveSheet() async {
    final res = _result;
    final term = (res != null && res.displayWord.isNotEmpty)
        ? res.displayWord
        : widget.rawWord.trim();
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SaveVocabSheet(
        vocabService: widget.vocabService,
        initialTerm: term,
        initialLemma: res?.primaryLemma ?? '',
        initialTranslation: res?.primaryTranslation ?? '',
        initialContextSentence: widget.contextSentence,
        sourceType: widget.sourceType,
        sourceTitle: widget.sourceTitle,
        sourceLocation: widget.sourceLocation,
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved "$term" to Vocab')),
      );
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? InnerFrenchColors.mint : InnerFrenchColors.cobalt;
    final media = MediaQuery.of(context);
    final bottomSpace =
        math.max(media.viewInsets.bottom, media.viewPadding.bottom);

    return ListenableBuilder(
      listenable: widget.dictionaryService,
      builder: (context, _) {
        final dictReady = widget.dictionaryService.isDownloaded;
        final downloading = widget.dictionaryService.isDownloading;
        final res = _result;

        return Container(
          constraints: BoxConstraints(maxHeight: media.size.height * 0.88),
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
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            res?.displayWord.isNotEmpty == true
                                ? res!.displayWord
                                : DictionaryService.normalizeFrenchToken(
                                    widget.rawWord,
                                  ),
                            style: TextStyle(
                              color: cs.onSurface,
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (res != null &&
                              (res.ipa.isNotEmpty ||
                                  res.pos.isNotEmpty ||
                                  res.gender.isNotEmpty)) ...[
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (res.ipa.isNotEmpty)
                                  Text(
                                    '/${res.ipa}/',
                                    style: TextStyle(
                                      color: cs.onSurfaceVariant,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                if (res.pos.isNotEmpty)
                                  _Badge(label: res.pos, color: accent),
                                if (res.gender.isNotEmpty)
                                  _Badge(
                                    label: res.gender,
                                    color: InnerFrenchColors.rose,
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: _openSaveSheet,
                      style: FilledButton.styleFrom(
                        backgroundColor: InnerFrenchColors.mint,
                        foregroundColor: InnerFrenchColors.midnight,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                      icon: const Icon(Icons.bookmark_add_rounded, size: 18),
                      label: const Text(
                        'Save',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                if (!dictReady) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Offline French Dictionary Not Downloaded',
                          style: TextStyle(
                            color: cs.onSurface,
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Download the free offline French-English dictionary & 7,000+ verb conjugator once for instant lookups with no internet.',
                          style: TextStyle(
                            color: cs.onSurfaceVariant,
                            fontSize: 12.5,
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (downloading) ...[
                          LinearProgressIndicator(
                            value: widget.dictionaryService.downloadProgress > 0
                                ? widget.dictionaryService.downloadProgress
                                : null,
                            color: InnerFrenchColors.mint,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            widget.dictionaryService.statusMessage ??
                                'Downloading...',
                            style: TextStyle(
                              color: cs.onSurfaceVariant,
                              fontSize: 12,
                            ),
                          ),
                        ] else
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: () async {
                                await widget.dictionaryService
                                    .downloadDictionary();
                                if (widget.dictionaryService.isDownloaded) {
                                  await _runLookup();
                                }
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: InnerFrenchColors.cobalt,
                                foregroundColor: InnerFrenchColors.cream,
                              ),
                              icon: const Icon(Icons.download_rounded, size: 18),
                              label: const Text(
                                'Download Offline Dictionary',
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ),
                        if (!downloading &&
                            widget.dictionaryService.statusMessage != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            widget.dictionaryService.statusMessage!,
                            style: TextStyle(color: cs.error, fontSize: 12),
                          ),
                        ],
                      ],
                    ),
                  ),
                ] else if (_loading) ...[
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ] else if (res == null || !res.found) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      'No offline dictionary entry found for "${res?.query ?? widget.rawWord}". You can still tap Save above to add it with your own note.',
                      style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
                    ),
                  ),
                ] else ...[
                  // Conjugation / Inflection identification
                  if (res.inflections.isNotEmpty) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: InnerFrenchColors.cobalt.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'CONJUGATION / GRAMMAR FORM',
                            style: TextStyle(
                              color: accent,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.9,
                            ),
                          ),
                          const SizedBox(height: 6),
                          ...res.inflections.take(5).map(
                                (m) => Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '• ',
                                        style: TextStyle(
                                          color: accent,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      Expanded(
                                        child: Text.rich(
                                          TextSpan(
                                            children: [
                                              TextSpan(
                                                text: m.lemma,
                                                style: TextStyle(
                                                  color: cs.onSurface,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                              TextSpan(
                                                text: ' — ${m.grammarTag}',
                                                style: TextStyle(
                                                  color: cs.onSurfaceVariant,
                                                ),
                                              ),
                                            ],
                                          ),
                                          style: const TextStyle(fontSize: 13.5),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  // Definitions (direct or via infinitive lemma)
                  if (res.definitions.isNotEmpty) ...[
                    _DefinitionsSection(
                      title: 'DEFINITIONS',
                      definitions: res.definitions,
                      accent: accent,
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (res.lemmaDefinitions.isNotEmpty &&
                      res.conjugationLemma != res.query) ...[
                    _DefinitionsSection(
                      title: 'INFINITIVE: ${res.conjugationLemma!.toUpperCase()}',
                      definitions: res.lemmaDefinitions,
                      accent: accent,
                    ),
                    const SizedBox(height: 12),
                  ],

                  // Expandable Full Conjugation Table
                  if (res.conjugationTable.isNotEmpty) ...[
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () =>
                          setState(() => _showFullTable = !_showFullTable),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.table_chart_rounded,
                                size: 18, color: accent),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Conjugation table for "${res.conjugationLemma}"',
                                style: TextStyle(
                                  color: cs.onSurface,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                            Icon(
                              _showFullTable
                                  ? Icons.expand_less_rounded
                                  : Icons.expand_more_rounded,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_showFullTable) ...[
                      const SizedBox(height: 10),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: res.conjugationTable.keys.map((tense) {
                            final selected = tense == _selectedTense;
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(tense),
                                selected: selected,
                                onSelected: (_) =>
                                    setState(() => _selectedTense = tense),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (_selectedTense != null &&
                          res.conjugationTable[_selectedTense] != null)
                        _buildConjugationRows(
                          cs,
                          accent,
                          _selectedTense!,
                          res.conjugationTable[_selectedTense]!,
                          res.query,
                        ),
                    ],
                  ],
                ],

                if (widget.contextSentence.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Text(
                    'CONTEXT',
                    style: TextStyle(
                      color: cs.onSurfaceVariant,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.9,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    widget.contextSentence,
                    style: TextStyle(
                      color: cs.onSurfaceVariant,
                      fontStyle: FontStyle.italic,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildConjugationRows(
    ColorScheme cs,
    Color accent,
    String tense,
    List<String> forms,
    String highlightWord,
  ) {
    final labels = forms.length == 6
        ? _pronouns6
        : forms.length == 3
            ? _pronounsImp
            : forms.length == 4
                ? _pronounsPp
                : List<String>.filled(forms.length, '');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          for (var i = 0; i < forms.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  if (labels[i].isNotEmpty)
                    SizedBox(
                      width: 82,
                      child: Text(
                        labels[i],
                        style: TextStyle(
                          color: cs.onSurfaceVariant,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  Expanded(
                    child: Text(
                      forms[i],
                      style: TextStyle(
                        color: forms[i].toLowerCase() == highlightWord
                            ? accent
                            : cs.onSurface,
                        fontWeight: forms[i].toLowerCase() == highlightWord
                            ? FontWeight.w900
                            : FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _DefinitionsSection extends StatelessWidget {
  final String title;
  final List<String> definitions;
  final Color accent;

  const _DefinitionsSection({
    required this.title,
    required this.definitions,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: cs.onSurfaceVariant,
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.9,
          ),
        ),
        const SizedBox(height: 6),
        ...definitions.asMap().entries.map(
              (entry) => Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${entry.key + 1}. ',
                      style: TextStyle(
                        color: accent,
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        entry.value,
                        style: TextStyle(
                          color: cs.onSurface,
                          fontSize: 14,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  final String label;
  final Color color;

  const _Badge({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
