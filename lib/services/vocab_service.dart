import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sqflite/sqflite.dart';

import '../models/vocab_item.dart';

class VocabService extends ChangeNotifier {
  static const String _dbFileName = 'vocab.db';
  static const String _tableName = 'vocab_items';

  Database? _db;
  bool _initialized = false;
  final List<VocabItem> _items = [];

  List<VocabItem> get items => List.unmodifiable(_items);
  int get count => _items.length;

  Future<void> init({String? overrideDbPath}) async {
    if (_initialized) return;
    final String dbPath;
    if (overrideDbPath != null) {
      dbPath = overrideDbPath;
    } else {
      final docs = await getApplicationDocumentsDirectory();
      dbPath = '${docs.path}${Platform.pathSeparator}$_dbFileName';
    }

    _db = await openDatabase(
      dbPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE $_tableName (
            id TEXT PRIMARY KEY,
            term TEXT NOT NULL,
            lemma TEXT NOT NULL DEFAULT '',
            translation TEXT NOT NULL DEFAULT '',
            context_sentence TEXT NOT NULL DEFAULT '',
            source_type TEXT NOT NULL DEFAULT 'manual',
            source_title TEXT NOT NULL DEFAULT '',
            source_location TEXT NOT NULL DEFAULT '',
            notes TEXT NOT NULL DEFAULT '',
            created_at_ms INTEGER NOT NULL
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_vocab_created ON $_tableName (created_at_ms DESC)',
        );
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
      orderBy: 'created_at_ms DESC',
    );
    _items
      ..clear()
      ..addAll(rows.map(VocabItem.fromMap));
  }

  Future<VocabItem> saveItem({
    required String term,
    String lemma = '',
    String translation = '',
    String contextSentence = '',
    VocabSourceType sourceType = VocabSourceType.manual,
    String sourceTitle = '',
    String sourceLocation = '',
    String notes = '',
  }) async {
    await init();
    final now = DateTime.now().millisecondsSinceEpoch;
    final item = VocabItem(
      id: 'v_${now}_${term.hashCode.abs()}',
      term: term.trim(),
      lemma: lemma.trim(),
      translation: translation.trim(),
      contextSentence: contextSentence.trim(),
      sourceType: sourceType,
      sourceTitle: sourceTitle.trim(),
      sourceLocation: sourceLocation.trim(),
      notes: notes.trim(),
      createdAtMs: now,
    );

    await _db!.insert(
      _tableName,
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    _items.insert(0, item);
    notifyListeners();
    return item;
  }

  Future<void> updateItem(VocabItem updated) async {
    await init();
    await _db!.update(
      _tableName,
      updated.toMap(),
      where: 'id = ?',
      whereArgs: [updated.id],
    );
    final idx = _items.indexWhere((e) => e.id == updated.id);
    if (idx != -1) {
      _items[idx] = updated;
      notifyListeners();
    }
  }

  Future<void> deleteItem(String id) async {
    await init();
    await _db!.delete(_tableName, where: 'id = ?', whereArgs: [id]);
    _items.removeWhere((e) => e.id == id);
    notifyListeners();
  }

  List<VocabItem> filtered({
    String query = '',
    VocabSourceType? sourceFilter,
  }) {
    final q = query.trim().toLowerCase();
    return _items.where((item) {
      if (sourceFilter != null && item.sourceType != sourceFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      return item.term.toLowerCase().contains(q) ||
          item.lemma.toLowerCase().contains(q) ||
          item.translation.toLowerCase().contains(q) ||
          item.contextSentence.toLowerCase().contains(q) ||
          item.sourceTitle.toLowerCase().contains(q);
    }).toList();
  }

  /// Formats [items] into Anki-compatible UTF-8 TSV (`Front\tBack\tTags`).
  static String formatTsvContent(List<VocabItem> items) {
    String cleanCell(String raw) => raw
        .replaceAll('\t', ' ')
        .replaceAll('\r\n', '<br>')
        .replaceAll('\n', '<br>')
        .trim();

    String htmlEscape(String raw) => cleanCell(raw)
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('&lt;br&gt;', '<br>');

    final lines = <String>[];
    for (final item in items) {
      final frontParts = <String>['<b>${htmlEscape(item.term)}</b>'];
      if (item.contextSentence.isNotEmpty &&
          item.contextSentence.toLowerCase() != item.term.toLowerCase()) {
        frontParts.add('<br><br><i>${htmlEscape(item.contextSentence)}</i>');
      }

      final backParts = <String>[];
      if (item.translation.isNotEmpty) {
        backParts.add(htmlEscape(item.translation));
      }
      if (item.lemma.isNotEmpty) {
        backParts.add('Base: ${htmlEscape(item.lemma)}');
      }
      if (item.notes.isNotEmpty) {
        backParts.add(htmlEscape(item.notes));
      }
      if (item.sourceTitle.isNotEmpty) {
        final loc = item.sourceLocation.isNotEmpty ? ' • ${item.sourceLocation}' : '';
        backParts.add('<small>${htmlEscape('${item.sourceTitle}$loc')}</small>');
      }
      final back = backParts.isEmpty ? '—' : backParts.join('<br>');
      final tag = 'nhook_francais ${item.sourceType.id}';

      lines.add('${frontParts.join()}\t$back\t$tag');
    }
    return lines.join('\n');
  }

  /// Builds a valid `.apkg` (ZIP containing `collection.anki2` + `media`) on disk
  /// and returns its file path.
  Future<String> exportToApkgFile(
    List<VocabItem> items, {
    String deckName = 'nhook français',
  }) async {
    final tempDir = await getTemporaryDirectory();
    final exportDir = Directory('${tempDir.path}${Platform.pathSeparator}exports');
    if (!await exportDir.exists()) {
      await exportDir.create(recursive: true);
    }

    final ankiDbPath =
        '${exportDir.path}${Platform.pathSeparator}collection_${DateTime.now().millisecondsSinceEpoch}.anki2';
    final apkgPath =
        '${exportDir.path}${Platform.pathSeparator}nhook_francais_vocab.apkg';

    await _writeAnkiSqliteDb(ankiDbPath, items, deckName: deckName);
    final dbBytes = await File(ankiDbPath).readAsBytes();
    try {
      await File(ankiDbPath).delete();
    } catch (_) {}

    final archive = Archive()
      ..addFile(ArchiveFile('collection.anki2', dbBytes.length, dbBytes))
      ..addFile(ArchiveFile('media', 2, utf8.encode('{}')));

    final zipBytes = ZipEncoder().encode(archive);
    await File(apkgPath).writeAsBytes(zipBytes, flush: true);
    return apkgPath;
  }

  Future<String> exportToTsvFile(List<VocabItem> items) async {
    final tempDir = await getTemporaryDirectory();
    final exportDir = Directory('${tempDir.path}${Platform.pathSeparator}exports');
    if (!await exportDir.exists()) {
      await exportDir.create(recursive: true);
    }
    final tsvPath =
        '${exportDir.path}${Platform.pathSeparator}nhook_francais_vocab.tsv';
    await File(tsvPath).writeAsString(formatTsvContent(items), flush: true);
    return tsvPath;
  }

  Future<void> shareAnkiApkg(List<VocabItem> items) async {
    final path = await exportToApkgFile(items);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path, mimeType: 'application/octet-stream')],
        subject: 'nhook français Anki Deck (${items.length} cards)',
      ),
    );
  }

  Future<void> shareAnkiTsv(List<VocabItem> items) async {
    final path = await exportToTsvFile(items);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path, mimeType: 'text/tab-separated-values')],
        subject: 'nhook français Vocab TSV (${items.length} cards)',
      ),
    );
  }

  static Future<void> _writeAnkiSqliteDb(
    String dbPath,
    List<VocabItem> items, {
    required String deckName,
  }) async {
    if (await File(dbPath).exists()) {
      await File(dbPath).delete();
    }
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    const deckId = 1700000000001;
    const modelId = 1700000000002;

    final modelsJson = jsonEncode({
      '$modelId': {
        'id': modelId,
        'name': 'nhook français Basic',
        'type': 0,
        'mod': nowSec,
        'usn': 0,
        'sortf': 0,
        'did': deckId,
        'tmpls': [
          {
            'name': 'Card 1',
            'ord': 0,
            'qfmt': '{{Front}}',
            'afmt': '{{FrontSide}}<hr id="answer">{{Back}}',
            'bqfmt': '',
            'bafmt': '',
            'did': null,
            'bfont': '',
            'bsize': 0,
          },
        ],
        'flds': [
          {
            'name': 'Front',
            'ord': 0,
            'sticky': false,
            'rtl': false,
            'font': 'Arial',
            'size': 20,
          },
          {
            'name': 'Back',
            'ord': 1,
            'sticky': false,
            'rtl': false,
            'font': 'Arial',
            'size': 18,
          },
        ],
        'css':
            '.card { font-family: arial; font-size: 19px; text-align: center; color: #1A1C24; background-color: #F6F5F0; }',
        'latexPre': '',
        'latexPost': '',
        'req': [
          [0, 'any', [0]],
        ],
      },
    });

    final decksJson = jsonEncode({
      '1': {
        'id': 1,
        'name': 'Default',
        'mod': nowSec,
        'usn': 0,
        'lrnToday': [0, 0],
        'revToday': [0, 0],
        'newToday': [0, 0],
        'timeToday': [0, 0],
        'collapsed': false,
        'browserCollapsed': false,
        'desc': '',
        'dyn': 0,
        'conf': 1,
      },
      '$deckId': {
        'id': deckId,
        'name': deckName,
        'mod': nowSec,
        'usn': 0,
        'lrnToday': [0, 0],
        'revToday': [0, 0],
        'newToday': [0, 0],
        'timeToday': [0, 0],
        'collapsed': false,
        'browserCollapsed': false,
        'desc': 'Exported from nhook français',
        'dyn': 0,
        'conf': 1,
      },
    });

    final dconfJson = jsonEncode({
      '1': {
        'id': 1,
        'name': 'Default',
        'mod': 0,
        'usn': 0,
        'maxTaken': 60,
        'autoplay': true,
        'timer': 0,
        'replayq': true,
        'new': {
          'bury': false,
          'delays': [1, 10],
          'initialFactor': 2500,
          'ints': [1, 4, 7],
          'order': 1,
          'perDay': 20,
        },
        'rev': {
          'bury': false,
          'ease4': 1.3,
          'fuzz': 0.05,
          'ivlFct': 1,
          'maxIvl': 36500,
          'perDay': 200,
        },
        'lapse': {
          'delays': [10],
          'leechAction': 0,
          'leechFails': 8,
          'minInt': 1,
          'mult': 0,
        },
      },
    });

    final confJson = jsonEncode({
      'activeDecks': [deckId],
      'curDeck': deckId,
      'newSpread': 0,
      'collapseTime': 1200,
      'timeLim': 0,
      'estTimes': true,
      'dueCounts': true,
      'curModel': '$modelId',
      'nextPos': items.length + 1,
      'sortType': 'noteFld',
      'sortBackwards': false,
      'addToCur': true,
    });

    final db = await openDatabase(
      dbPath,
      version: 1,
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE col (
            id integer primary key,
            crt integer not null,
            mod integer not null,
            scm integer not null,
            ver integer not null,
            dty integer not null,
            usn integer not null,
            ls integer not null,
            conf text not null,
            models text not null,
            decks text not null,
            dconf text not null,
            tags text not null
          )
        ''');
        await db.execute('''
          CREATE TABLE notes (
            id integer primary key,
            guid text not null,
            mid integer not null,
            mod integer not null,
            usn integer not null,
            tags text not null,
            flds text not null,
            sfld text not null,
            csum integer not null,
            flags integer not null,
            data text not null
          )
        ''');
        await db.execute('''
          CREATE TABLE cards (
            id integer primary key,
            nid integer not null,
            did integer not null,
            ord integer not null,
            mod integer not null,
            usn integer not null,
            type integer not null,
            queue integer not null,
            due integer not null,
            ivl integer not null,
            factor integer not null,
            reps integer not null,
            lapses integer not null,
            left integer not null,
            odue integer not null,
            odid integer not null,
            flags integer not null,
            data text not null
          )
        ''');
        await db.execute('''
          CREATE TABLE revlog (
            id integer primary key,
            cid integer not null,
            usn integer not null,
            ease integer not null,
            ivl integer not null,
            lastIvl integer not null,
            factor integer not null,
            time integer not null,
            type integer not null
          )
        ''');
        await db.execute('''
          CREATE TABLE graves (
            usn integer not null,
            oid integer not null,
            type integer not null
          )
        ''');
      },
    );

    try {
      await db.insert('col', {
        'id': 1,
        'crt': nowSec,
        'mod': nowSec * 1000,
        'scm': nowSec * 1000,
        'ver': 11,
        'dty': 0,
        'usn': 0,
        'ls': 0,
        'conf': confJson,
        'models': modelsJson,
        'decks': decksJson,
        'dconf': dconfJson,
        'tags': '{}',
      });

      final tsvRows = formatTsvContent(items).split('\n');
      for (var i = 0; i < items.length; i++) {
        final item = items[i];
        final parts = tsvRows[i].split('\t');
        final front = parts[0];
        final back = parts.length > 1 ? parts[1] : '';
        final tags = parts.length > 2 ? parts[2] : 'nhook_francais';

        final noteId = nowSec * 1000 + i + 1;
        final cardId = noteId + 1000000;
        final guid = 'nhook_${item.id}_$i';

        await db.insert('notes', {
          'id': noteId,
          'guid': guid,
          'mid': modelId,
          'mod': nowSec,
          'usn': 0,
          'tags': ' $tags ',
          'flds': '$front\x1f$back',
          'sfld': item.term,
          'csum': item.term.hashCode.abs(),
          'flags': 0,
          'data': '',
        });

        await db.insert('cards', {
          'id': cardId,
          'nid': noteId,
          'did': deckId,
          'ord': 0,
          'mod': nowSec,
          'usn': 0,
          'type': 0,
          'queue': 0,
          'due': i + 1,
          'ivl': 0,
          'factor': 2500,
          'reps': 0,
          'lapses': 0,
          'left': 0,
          'odue': 0,
          'odid': 0,
          'flags': 0,
          'data': '',
        });
      }
    } finally {
      await db.close();
    }
  }
}
