import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// Renders a French paragraph/line where every individual word can be tapped
/// to open the offline dictionary & conjugation sheet, automatically capturing
/// the surrounding sentence as context.
class TappableFrenchText extends StatefulWidget {
  final String text;
  final TextStyle style;
  final TextAlign textAlign;
  final void Function(String word, String sentenceContext) onTapWord;

  const TappableFrenchText({
    super.key,
    required this.text,
    required this.style,
    this.textAlign = TextAlign.start,
    required this.onTapWord,
  });

  /// Extracts the sentence within [paragraph] containing character offset [charIndex].
  static String extractSentenceAt(String paragraph, int charIndex) {
    if (paragraph.isEmpty) return '';
    final clamped = charIndex.clamp(0, paragraph.length - 1);
    final boundary = RegExp(r'[.!?…]+(?:\s+|$)');
    var start = 0;
    var end = paragraph.length;

    for (final m in boundary.allMatches(paragraph)) {
      if (m.end <= clamped) {
        start = m.end;
      } else {
        end = m.end;
        break;
      }
    }
    return paragraph.substring(start, end).trim();
  }

  @override
  State<TappableFrenchText> createState() => _TappableFrenchTextState();
}

class _TappableFrenchTextState extends State<TappableFrenchText> {
  final List<TapGestureRecognizer> _recognizers = [];
  late List<InlineSpan> _spans;

  @override
  void initState() {
    super.initState();
    _rebuildSpans();
  }

  @override
  void didUpdateWidget(covariant TappableFrenchText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text || oldWidget.style != widget.style) {
      _rebuildSpans();
    }
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  void _rebuildSpans() {
    _disposeRecognizers();
    final spans = <InlineSpan>[];
    final wordRegex = RegExp(r"[\p{L}]+(?:['’\-][\p{L}]+)*", unicode: true);
    var cursor = 0;

    for (final match in wordRegex.allMatches(widget.text)) {
      if (match.start > cursor) {
        spans.add(
          TextSpan(
            text: widget.text.substring(cursor, match.start),
            style: widget.style,
          ),
        );
      }
      final word = match.group(0)!;
      final matchStart = match.start;
      final recognizer = TapGestureRecognizer()
        ..onTap = () {
          final sentence =
              TappableFrenchText.extractSentenceAt(widget.text, matchStart);
          widget.onTapWord(word, sentence.isNotEmpty ? sentence : widget.text);
        };
      _recognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: word,
          style: widget.style,
          recognizer: recognizer,
        ),
      );
      cursor = match.end;
    }

    if (cursor < widget.text.length) {
      spans.add(
        TextSpan(
          text: widget.text.substring(cursor),
          style: widget.style,
        ),
      );
    }

    _spans = spans;
  }

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(children: _spans),
      textAlign: widget.textAlign,
    );
  }
}
