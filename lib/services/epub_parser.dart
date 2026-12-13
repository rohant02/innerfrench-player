import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

class EpubBlock {
  final String text;
  final bool isHeading;

  const EpubBlock({
    required this.text,
    this.isHeading = false,
  });
}

class EpubChapter {
  final String title;
  final List<EpubBlock> blocks;

  const EpubChapter({
    required this.title,
    required this.blocks,
  });
}

class ParsedEpub {
  final String title;
  final String author;
  final List<EpubChapter> chapters;
  final Uint8List? coverBytes;
  final String coverExtension;

  const ParsedEpub({
    required this.title,
    required this.author,
    required this.chapters,
    this.coverBytes,
    this.coverExtension = 'jpg',
  });
}

/// Lightweight pure-Dart EPUB 2/3 parser built on `archive` + `xml`.
class EpubParser {
  static ParsedEpub parseBytes(
    Uint8List bytes, {
    String fallbackTitle = 'Untitled Book',
  }) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final files = <String, ArchiveFile>{};
    for (final f in archive) {
      if (f.isFile) {
        files[_normalizeZipPath(f.name)] = f;
      }
    }

    final opfPath = _findOpfPath(files);
    if (opfPath == null || !files.containsKey(opfPath)) {
      throw const FormatException('Invalid EPUB: missing OPF package document.');
    }

    final opfDir = _dirname(opfPath);
    final opfXml = _readUtf8(files[opfPath]!);
    final opfDoc = XmlDocument.parse(opfXml);

    final title = _findFirstByLocal(opfDoc, 'title')?.innerText.trim() ?? '';
    final author = _findFirstByLocal(opfDoc, 'creator')?.innerText.trim() ?? '';

    // Build manifest id -> (resolvedPath, mediaType, properties)
    final manifestHref = <String, String>{};
    final manifestType = <String, String>{};
    final manifestProps = <String, String>{};
    String? coverIdFromMeta;

    for (final meta in opfDoc.descendants.whereType<XmlElement>()) {
      if (meta.name.local == 'meta' && meta.getAttribute('name') == 'cover') {
        coverIdFromMeta = meta.getAttribute('content');
      }
      if (meta.name.local == 'item') {
        final id = meta.getAttribute('id') ?? '';
        final href = meta.getAttribute('href') ?? '';
        if (id.isNotEmpty && href.isNotEmpty) {
          manifestHref[id] = _resolvePath(opfDir, Uri.decodeFull(href));
          manifestType[id] = meta.getAttribute('media-type') ?? '';
          manifestProps[id] = meta.getAttribute('properties') ?? '';
        }
      }
    }

    // Locate cover image bytes if present
    Uint8List? coverBytes;
    var coverExt = 'jpg';
    String? coverHref;
    for (final id in manifestHref.keys) {
      if (manifestProps[id]!.contains('cover-image') || id == coverIdFromMeta) {
        coverHref = manifestHref[id];
        break;
      }
    }
    coverHref ??= manifestHref.entries
        .where((e) =>
            (manifestType[e.key] ?? '').startsWith('image/') &&
            e.value.toLowerCase().contains('cover'))
        .map((e) => e.value)
        .firstOrNull;
    if (coverHref != null && files.containsKey(coverHref)) {
      coverBytes = files[coverHref]!.content;
      if (coverHref.toLowerCase().endsWith('.png')) coverExt = 'png';
    }

    // Extract TOC labels (NCX)
    final tocTitles = _parseNcxTitles(files, manifestHref, manifestType);

    // Walk spine items
    final chapters = <EpubChapter>[];
    final spineItems = opfDoc.descendants
        .whereType<XmlElement>()
        .where((e) => e.name.local == 'itemref');

    var chapterCounter = 0;
    for (final ref in spineItems) {
      final idref = ref.getAttribute('idref');
      if (idref == null) continue;
      final resolved = manifestHref[idref];
      if (resolved == null || !files.containsKey(resolved)) continue;
      final html = _readUtf8(files[resolved]!);
      final blocks = extractBlocksFromHtml(html);
      if (blocks.isEmpty) continue;

      chapterCounter++;
      final headingTitle = blocks
          .where((b) => b.isHeading && b.text.length <= 100)
          .map((b) => b.text)
          .firstOrNull;
      final chTitle =
          tocTitles[resolved] ?? headingTitle ?? 'Chapter $chapterCounter';
      chapters.add(EpubChapter(title: chTitle, blocks: blocks));
    }

    if (chapters.isEmpty) {
      throw const FormatException('No readable text chapters found in EPUB.');
    }

    return ParsedEpub(
      title: title.isNotEmpty ? title : fallbackTitle,
      author: author,
      chapters: chapters,
      coverBytes: coverBytes,
      coverExtension: coverExt,
    );
  }

  /// Extracts clean readable headings and paragraphs from an EPUB XHTML document.
  static List<EpubBlock> extractBlocksFromHtml(String html) {
    // Strip <head>, <script>, <style>
    var body = html;
    final bodyMatch = RegExp(
      r'<body[^>]*>([\s\S]*?)</body>',
      caseSensitive: false,
    ).firstMatch(html);
    if (bodyMatch != null) {
      body = bodyMatch.group(1)!;
    }
    body = body
        .replaceAll(
          RegExp(r'<(script|style|head)[^>]*>[\s\S]*?</\1>',
              caseSensitive: false),
          '',
        )
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');

    final blocks = <EpubBlock>[];
    final blockRegex = RegExp(
      r'<(h[1-4]|p|li|blockquote)[^>]*>([\s\S]*?)</\1>',
      caseSensitive: false,
    );

    for (final m in blockRegex.allMatches(body)) {
      final tag = m.group(1)!.toLowerCase();
      final rawInner = m.group(2)!;
      final cleaned = decodeHtmlEntities(
        rawInner.replaceAll(RegExp(r'<[^>]+>'), ' '),
      ).replaceAll(RegExp(r'[ \t\r]+'), ' ').replaceAll(RegExp(r'\n\s*'), '\n').trim();
      if (cleaned.isEmpty) continue;
      blocks.add(
        EpubBlock(
          text: cleaned,
          isHeading: tag.startsWith('h'),
        ),
      );
    }

    // Fallback if document used plain <div>s instead of <p>
    if (blocks.isEmpty) {
      final plain = decodeHtmlEntities(
        body.replaceAll(RegExp(r'<[^>]+>'), '\n'),
      );
      for (final line in plain.split(RegExp(r'\n+'))) {
        final trimmed = line.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (trimmed.isNotEmpty) {
          blocks.add(EpubBlock(text: trimmed));
        }
      }
    }

    return blocks;
  }

  static String decodeHtmlEntities(String input) {
    var s = input
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&#160;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&rsquo;', '’')
        .replaceAll('&lsquo;', '‘')
        .replaceAll('&rdquo;', '”')
        .replaceAll('&ldquo;', '“')
        .replaceAll('&laquo;', '«')
        .replaceAll('&raquo;', '»')
        .replaceAll('&hellip;', '…')
        .replaceAll('&mdash;', '—')
        .replaceAll('&ndash;', '–')
        .replaceAll('&oelig;', 'œ')
        .replaceAll('&OElig;', 'Œ')
        .replaceAll('&eacute;', 'é')
        .replaceAll('&egrave;', 'è')
        .replaceAll('&ecirc;', 'ê')
        .replaceAll('&agrave;', 'à')
        .replaceAll('&acirc;', 'â')
        .replaceAll('&ccedil;', 'ç')
        .replaceAll('&icirc;', 'î')
        .replaceAll('&ocirc;', 'ô')
        .replaceAll('&ugrave;', 'ù')
        .replaceAll('&ucirc;', 'û');

    s = s.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
      final code = int.tryParse(m.group(1)!, radix: 16);
      return code != null ? String.fromCharCode(code) : m.group(0)!;
    });
    s = s.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      final code = int.tryParse(m.group(1)!);
      return code != null ? String.fromCharCode(code) : m.group(0)!;
    });
    return s;
  }

  static Map<String, String> _parseNcxTitles(
    Map<String, ArchiveFile> files,
    Map<String, String> manifestHref,
    Map<String, String> manifestType,
  ) {
    final titles = <String, String>{};
    final ncxPath = manifestType.entries
        .where((e) => e.value.contains('dtbncx') || (manifestHref[e.key] ?? '').endsWith('.ncx'))
        .map((e) => manifestHref[e.key]!)
        .firstOrNull;
    if (ncxPath == null || !files.containsKey(ncxPath)) return titles;

    try {
      final ncxDir = _dirname(ncxPath);
      final doc = XmlDocument.parse(_readUtf8(files[ncxPath]!));
      for (final point in doc.descendants.whereType<XmlElement>()) {
        if (point.name.local != 'navPoint') continue;
        final label = point.descendants
            .whereType<XmlElement>()
            .where((e) => e.name.local == 'text')
            .firstOrNull
            ?.innerText
            .trim();
        final src = point.descendants
            .whereType<XmlElement>()
            .where((e) => e.name.local == 'content')
            .firstOrNull
            ?.getAttribute('src');
        if (label != null && label.isNotEmpty && src != null && src.isNotEmpty) {
          final cleanSrc = src.split('#').first;
          final resolved = _resolvePath(ncxDir, Uri.decodeFull(cleanSrc));
          titles.putIfAbsent(resolved, () => label);
        }
      }
    } catch (_) {}
    return titles;
  }

  static String? _findOpfPath(Map<String, ArchiveFile> files) {
    final container = files['meta-inf/container.xml'] ??
        files.entries
            .where((e) => e.key.toLowerCase() == 'meta-inf/container.xml')
            .map((e) => e.value)
            .firstOrNull;
    if (container != null) {
      try {
        final doc = XmlDocument.parse(_readUtf8(container));
        final rootfile = _findFirstByLocal(doc, 'rootfile');
        final fullPath = rootfile?.getAttribute('full-path');
        if (fullPath != null && fullPath.isNotEmpty) {
          return _normalizeZipPath(fullPath);
        }
      } catch (_) {}
    }
    return files.keys.where((k) => k.toLowerCase().endsWith('.opf')).firstOrNull;
  }

  static XmlElement? _findFirstByLocal(XmlNode root, String local) {
    for (final el in root.descendants.whereType<XmlElement>()) {
      if (el.name.local == local) return el;
    }
    return null;
  }

  static String _readUtf8(ArchiveFile file) {
    return utf8.decode(file.content, allowMalformed: true);
  }

  static String _normalizeZipPath(String p) =>
      p.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');

  static String _dirname(String p) {
    final idx = p.lastIndexOf('/');
    return idx == -1 ? '' : p.substring(0, idx);
  }

  static String _resolvePath(String baseDir, String rel) {
    final cleanRel = _normalizeZipPath(rel);
    if (baseDir.isEmpty) return cleanRel;
    final segments = <String>[
      ...baseDir.split('/'),
      ...cleanRel.split('/'),
    ];
    final normalized = <String>[];
    for (final seg in segments) {
      if (seg.isEmpty || seg == '.') continue;
      if (seg == '..') {
        if (normalized.isNotEmpty) normalized.removeLast();
      } else {
        normalized.add(seg);
      }
    }
    return normalized.join('/');
  }
}
