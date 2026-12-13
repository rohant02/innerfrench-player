import 'package:material_ui/material_ui.dart';

import '../models/vocab_item.dart';
import '../services/vocab_service.dart';
import '../theme/innerfrench_theme.dart';
import 'save_vocab_sheet.dart';

class VocabPage extends StatefulWidget {
  final VocabService vocabService;

  const VocabPage({
    super.key,
    required this.vocabService,
  });

  @override
  State<VocabPage> createState() => _VocabPageState();
}

class _VocabPageState extends State<VocabPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';
  VocabSourceType? _sourceFilter;
  bool _exporting = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openAddDialog() async {
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SaveVocabSheet(
        vocabService: widget.vocabService,
      ),
    );
  }

  Future<void> _openEditDialog(VocabItem item) async {
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => SaveVocabSheet(
        vocabService: widget.vocabService,
        existing: item,
      ),
    );
  }

  Future<void> _exportAnki(List<VocabItem> items, {required bool asApkg}) async {
    if (items.isEmpty || _exporting) return;
    setState(() => _exporting = true);
    try {
      if (asApkg) {
        await widget.vocabService.shareAnkiApkg(items);
      } else {
        await widget.vocabService.shareAnkiTsv(items);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Saved Vocab & Phrases',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          ListenableBuilder(
            listenable: widget.vocabService,
            builder: (context, _) {
              final visible = widget.vocabService.filtered(
                query: _query,
                sourceFilter: _sourceFilter,
              );
              return PopupMenuButton<String>(
                enabled: visible.isNotEmpty && !_exporting,
                tooltip: 'Export to Anki',
                icon: _exporting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.ios_share_rounded),
                onSelected: (choice) {
                  if (choice == 'apkg') {
                    _exportAnki(visible, asApkg: true);
                  } else if (choice == 'tsv') {
                    _exportAnki(visible, asApkg: false);
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'apkg',
                    child: Row(
                      children: [
                        const Icon(Icons.style_rounded, size: 18),
                        const SizedBox(width: 10),
                        Text('Export Anki Deck (.apkg) • ${visible.length}'),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'tsv',
                    child: Row(
                      children: [
                        const Icon(Icons.table_rows_rounded, size: 18),
                        const SizedBox(width: 10),
                        Text('Export Anki TSV (.tsv) • ${visible.length}'),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
          IconButton(
            tooltip: 'Add phrase',
            icon: const Icon(Icons.add_rounded),
            onPressed: _openAddDialog,
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: widget.vocabService,
        builder: (context, _) {
          final visible = widget.vocabService.filtered(
            query: _query,
            sourceFilter: _sourceFilter,
          );

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Column(
                  children: [
                    TextField(
                      controller: _searchCtrl,
                      onChanged: (v) => setState(() => _query = v),
                      decoration: InputDecoration(
                        hintText: 'Search saved words, translations, context...',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _query.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear_rounded),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  setState(() => _query = '');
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
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ChoiceChip(
                            label: Text('All (${widget.vocabService.count})'),
                            selected: _sourceFilter == null,
                            onSelected: (_) =>
                                setState(() => _sourceFilter = null),
                          ),
                          const SizedBox(width: 8),
                          for (final t in VocabSourceType.values) ...[
                            ChoiceChip(
                              label: Text(t.label),
                              selected: _sourceFilter == t,
                              onSelected: (_) =>
                                  setState(() => _sourceFilter = t),
                            ),
                            const SizedBox(width: 8),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: visible.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(28),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.style_outlined,
                                size: 48,
                                color: cs.onSurfaceVariant,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                widget.vocabService.count == 0
                                    ? 'No saved phrases yet'
                                    : 'No matching cards',
                                style: TextStyle(
                                  color: cs.onSurface,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                widget.vocabService.count == 0
                                    ? 'Tap the bookmark icon on any podcast transcript line or tap + above to start building your Anki deck.'
                                    : 'Try clearing your search or filter.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: cs.onSurfaceVariant,
                                  fontSize: 13,
                                ),
                              ),
                              if (widget.vocabService.count == 0) ...[
                                const SizedBox(height: 16),
                                FilledButton.icon(
                                  onPressed: _openAddDialog,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: InnerFrenchColors.mint,
                                    foregroundColor: InnerFrenchColors.midnight,
                                  ),
                                  icon: const Icon(Icons.add_rounded),
                                  label: const Text(
                                    'Add First Phrase',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
                        itemCount: visible.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final item = visible[index];
                          return _VocabCard(
                            item: item,
                            isDark: isDark,
                            onTap: () => _openEditDialog(item),
                            onDelete: () =>
                                widget.vocabService.deleteItem(item.id),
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

class _VocabCard extends StatelessWidget {
  final VocabItem item;
  final bool isDark;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _VocabCard({
    required this.item,
    required this.isDark,
    required this.onTap,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final accent = isDark ? InnerFrenchColors.mint : InnerFrenchColors.cobalt;

    return Material(
      color: cs.surfaceContainer,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
                            item.sourceType.label.toUpperCase(),
                            style: TextStyle(
                              color: accent,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                        if (item.sourceTitle.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${item.sourceTitle}${item.sourceLocation.isNotEmpty ? ' • ${item.sourceLocation}' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: cs.onSurfaceVariant,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      item.term,
                      style: TextStyle(
                        color: cs.onSurface,
                        fontWeight: FontWeight.w800,
                        fontSize: 15.5,
                      ),
                    ),
                    if (item.translation.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        item.translation,
                        style: TextStyle(
                          color: accent,
                          fontWeight: FontWeight.w600,
                          fontSize: 13.5,
                        ),
                      ),
                    ],
                    if (item.contextSentence.isNotEmpty &&
                        item.contextSentence.toLowerCase() !=
                            item.term.toLowerCase()) ...[
                      const SizedBox(height: 4),
                      Text(
                        item.contextSentence,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: cs.onSurfaceVariant,
                          fontStyle: FontStyle.italic,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Delete card',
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
      ),
    );
  }
}
