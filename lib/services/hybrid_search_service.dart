import 'dart:convert';
import 'dart:math' as math;

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/legal_case.dart';

// Combining SQLite FTS5 exact citation search with local conceptual vector similarity for offline legal study.
class HybridSearchService {
  HybridSearchService({
    this._dbFactory,
    this._customDbPath,
  });

  static const String _dbName = 'legal_study_ai.db';
  static const int _dbVersion = 1;

  final DatabaseFactory? _dbFactory;
  final String? _customDbPath;
  Database? _database;

  // Mapping Philippine legal doctrines, statutes, and Latin maxims to shared concept buckets for offline semantic matching.
  static const Map<String, List<String>> _legalConceptClusters = {
    'concept_ecology': [
      'environment',
      'ecology',
      'ecological',
      'intergenerational',
      'timber',
      'forest',
      'forests',
      'nature',
      'pollution',
      'kalikasan',
      'generations',
      'unborn',
      'healthful',
      'section 16',
      'article ii',
      'oposa',
      'locus standi',
      'standing',
    ],
    'concept_psych_incapacity': [
      'psychological',
      'incapacity',
      'annulment',
      'marriage',
      'void',
      'article 36',
      'family code',
      'juridical antecedence',
      'incurability',
      'gravity',
      'marital',
      'spouse',
      'molina',
      'tan-andal',
      'tsoi',
      'consummate',
      'procreation',
    ],
    'concept_bws_self_defense': [
      'battered',
      'bws',
      'syndrome',
      'self-defense',
      'self defense',
      'unlawful aggression',
      'parricide',
      'justifying',
      'circumstance',
      'abuse',
      'cycle of violence',
      'article 11',
      '9262',
      'genosa',
      'husband',
      'wife',
    ],
    'concept_executive_power': [
      'president',
      'executive',
      'residual',
      'unenumerated',
      'return',
      'passport',
      'travel',
      'national security',
      'marcos',
      'manglapus',
      'separation of powers',
      'commander',
    ],
    'concept_separation_powers': [
      'pork barrel',
      'pdaf',
      'appropriation',
      'appropriations',
      'legislature',
      'congress',
      'discretionary',
      'budget',
      'belgica',
      'ochoa',
      'non-delegability',
      'delegation',
      'checks and balances',
      'grave abuse',
    ],
    'concept_estoppel_jurisdiction': [
      'jurisdiction',
      'estoppel',
      'laches',
      'estoppel by laches',
      'belated',
      'subject matter',
      'tijam',
      'sibonghanoy',
      'fifteen years',
      'procedural',
      'waiver',
      'remedial',
      'forum',
    ],
    'concept_theft_consummation': [
      'theft',
      'frustrated',
      'consummated',
      'attempted',
      'asportation',
      'unlawful taking',
      'apoderamiento',
      'article 308',
      'valenzuela',
      'supermarket',
      'felony',
      'stages of execution',
      'article 6',
    ],
    'concept_warrantless_search': [
      'search',
      'seizure',
      'warrantless',
      'bill of rights',
      'private individual',
      'exclusionary rule',
      'fruit of the poisonous tree',
      'marti',
      'privacy',
      'constable',
      'police',
      'state action',
      'marijuana',
      'courier',
    ],
    'concept_public_domain': [
      'public domain',
      'alienable',
      'disposable',
      'regalian',
      'regalian doctrine',
      'prescription',
      'acquisitive',
      'patrimonial',
      'land registration',
      'torrens',
      'malabanan',
      'foreshore',
      'reclaimed',
      'chavez',
      'amari',
      'jura regalia',
    ],
    'concept_religious_freedom': [
      'religion',
      'religious',
      'benevolent neutrality',
      'compelling state interest',
      'free exercise',
      'establishment clause',
      'conscientious',
      'escritor',
      'estrada',
      'immorality',
      'jehovah',
      'accommodation',
    ],
    'concept_mining_natural_resources': [
      'mining',
      'ftaa',
      'financial or technical assistance',
      'foreign',
      'natural resources',
      'minerals',
      'la bugal',
      'filipino first',
      'article xii',
      'beneficial ownership',
      'state control',
    ],
    'concept_due_process_equal_protection': [
      'due process',
      'equal protection',
      'constitutional',
      'grave abuse of discretion',
      'certiorari',
      'rule 65',
      'judicial review',
      'stare decisis',
      'res judicata',
      'parens patriae',
      'dura lex sed lex',
    ],
  };

  static const Set<String> _stopWords = {
    'the',
    'and',
    'for',
    'that',
    'with',
    'from',
    'this',
    'were',
    'which',
    'their',
    'there',
    'been',
    'have',
    'into',
    'upon',
    'under',
    'about',
    'would',
    'could',
    'should',
    'what',
    'when',
    'where',
    'does',
    'case',
    'court',
    'supreme',
    'philippines',
    'republic',
    'people',
  };

  Future<Database> get database async {
    if (_database != null && _database!.isOpen) {
      return _database!;
    }
    _database = await _openDatabase();
    return _database!;
  }

  Future<Database> _openDatabase() async {
    final factory = _dbFactory ?? databaseFactory;
    final path = _customDbPath ?? p.join(await getDatabasesPath(), _dbName);

    return factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: _dbVersion,
        onCreate: _onCreate,
      ),
    );
  }

  // Indexing G.R. numbers, titles, doctrines, digests, and full text into SQLite FTS5 with sync triggers.
  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE cases (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        gr_number TEXT NOT NULL UNIQUE,
        normalized_gr TEXT NOT NULL,
        decision_date TEXT NOT NULL,
        year INTEGER NOT NULL,
        ponente TEXT NOT NULL,
        subject TEXT NOT NULL,
        full_text TEXT NOT NULL,
        digest_summary TEXT NOT NULL DEFAULT '',
        doctrines TEXT NOT NULL DEFAULT '',
        good_law_status TEXT NOT NULL DEFAULT 'Good Law',
        source_url TEXT NOT NULL DEFAULT '',
        synced_at TEXT NOT NULL,
        vector_json TEXT NOT NULL DEFAULT '{}'
      )
    ''');

    await db.execute(
      'CREATE INDEX idx_cases_normalized_gr ON cases(normalized_gr)',
    );
    await db.execute('CREATE INDEX idx_cases_subject_year ON cases(subject, year)');

    await db.execute('''
      CREATE VIRTUAL TABLE cases_fts USING fts5(
        gr_number,
        title,
        ponente,
        subject,
        full_text,
        digest_summary,
        doctrines,
        content='cases',
        content_rowid='id',
        tokenize='porter unicode61'
      )
    ''');

    await db.execute('''
      CREATE TRIGGER cases_ai AFTER INSERT ON cases BEGIN
        INSERT INTO cases_fts(rowid, gr_number, title, ponente, subject, full_text, digest_summary, doctrines)
        VALUES (new.id, new.gr_number, new.title, new.ponente, new.subject, new.full_text, new.digest_summary, new.doctrines);
      END;
    ''');

    await db.execute('''
      CREATE TRIGGER cases_ad AFTER DELETE ON cases BEGIN
        INSERT INTO cases_fts(cases_fts, rowid, gr_number, title, ponente, subject, full_text, digest_summary, doctrines)
        VALUES('delete', old.id, old.gr_number, old.title, old.ponente, old.subject, old.full_text, old.digest_summary, old.doctrines);
      END;
    ''');

    await db.execute('''
      CREATE TRIGGER cases_au AFTER UPDATE ON cases BEGIN
        INSERT INTO cases_fts(cases_fts, rowid, gr_number, title, ponente, subject, full_text, digest_summary, doctrines)
        VALUES('delete', old.id, old.gr_number, old.title, old.ponente, old.subject, old.full_text, old.digest_summary, old.doctrines);
        INSERT INTO cases_fts(rowid, gr_number, title, ponente, subject, full_text, digest_summary, doctrines)
        VALUES (new.id, new.gr_number, new.title, new.ponente, new.subject, new.full_text, new.digest_summary, new.doctrines);
      END;
    ''');
  }

  /// Inserts or updates a decision while recomputing its local semantic concept vector.
  Future<int> upsertCase(LegalCase legalCase) async {
    final db = await database;
    final vector = buildLocalVector(
      '${legalCase.grNumber} ${legalCase.title} ${legalCase.subject} '
      '${legalCase.doctrines} ${legalCase.digestSummary} ${legalCase.fullText}',
    );
    final vectorJson = jsonEncode(vector);

    final existing = await db.query(
      'cases',
      columns: ['id', 'digest_summary'],
      where: 'gr_number = ?',
      whereArgs: [legalCase.grNumber],
      limit: 1,
    );

    if (existing.isNotEmpty) {
      final existingId = existing.first['id'] as int;
      final preservedDigest = legalCase.digestSummary.trim().isNotEmpty
          ? legalCase.digestSummary
          : (existing.first['digest_summary'] as String? ?? '');
      final updatedCase = legalCase.copyWith(
        id: existingId,
        digestSummary: preservedDigest,
      );
      await db.update(
        'cases',
        updatedCase.toDbMap(vectorJson: vectorJson),
        where: 'id = ?',
        whereArgs: [existingId],
      );
      return existingId;
    }

    return db.insert(
      'cases',
      legalCase.toDbMap(vectorJson: vectorJson),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int> upsertCases(List<LegalCase> cases) async {
    var count = 0;
    for (final legalCase in cases) {
      await upsertCase(legalCase);
      count++;
    }
    return count;
  }

  /// Persists an AI-generated digest directly into the case row so FTS5 and vector search index it immediately.
  Future<void> updateCaseDigest(int caseId, String digestMarkdown) async {
    final db = await database;
    final current = await getCaseById(caseId);
    if (current == null) return;

    final updated = current.copyWith(digestSummary: digestMarkdown);
    final vector = buildLocalVector(
      '${updated.grNumber} ${updated.title} ${updated.subject} '
      '${updated.doctrines} ${updated.digestSummary} ${updated.fullText}',
    );

    await db.update(
      'cases',
      {
        'digest_summary': digestMarkdown,
        'vector_json': jsonEncode(vector),
      },
      where: 'id = ?',
      whereArgs: [caseId],
    );
  }

  Future<LegalCase?> getCaseById(int id) async {
    final db = await database;
    final rows = await db.query(
      'cases',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return LegalCase.fromDbMap(rows.first);
  }

  Future<LegalCase?> getCaseByGrNumber(String grNumber) async {
    final db = await database;
    final normalized = grNumber.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final rows = await db.query(
      'cases',
      where: 'normalized_gr = ? OR gr_number = ?',
      whereArgs: [normalized, grNumber],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return LegalCase.fromDbMap(rows.first);
  }

  Future<int> getCaseCount() async {
    final db = await database;
    final result = await db.rawQuery('SELECT COUNT(*) AS cnt FROM cases');
    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<List<int>> getAvailableYears() async {
    final db = await database;
    final rows = await db.rawQuery(
      'SELECT DISTINCT year FROM cases WHERE year > 0 ORDER BY year DESC',
    );
    return rows.map((r) => r['year'] as int).toList();
  }

  Future<void> deleteCase(int id) async {
    final db = await database;
    await db.delete('cases', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> clearAllCases() async {
    final db = await database;
    await db.delete('cases');
  }

  Future<void> close() async {
    if (_database != null && _database!.isOpen) {
      await _database!.close();
      _database = null;
    }
  }

  /// Runs hybrid search blending exact G.R. citation boosts, SQLite FTS5 BM25 ranking, and local vector cosine similarity.
  Future<List<CaseSearchResult>> searchCases({
    String query = '',
    String? subject,
    int? minYear,
    int? maxYear,
    GoodLawStatus? goodLawStatus,
    int limit = 30,
  }) async {
    final db = await database;
    final trimmedQuery = query.trim();

    final whereClauses = <String>[];
    final whereArgs = <Object?>[];

    if (subject != null && subject.isNotEmpty && subject != LegalSubjects.all) {
      whereClauses.add('c.subject = ?');
      whereArgs.add(subject);
    }
    if (minYear != null) {
      whereClauses.add('c.year >= ?');
      whereArgs.add(minYear);
    }
    if (maxYear != null) {
      whereClauses.add('c.year <= ?');
      whereArgs.add(maxYear);
    }
    if (goodLawStatus != null) {
      whereClauses.add('c.good_law_status = ?');
      whereArgs.add(goodLawStatus.label);
    }

    final whereSql =
        whereClauses.isEmpty ? '' : 'WHERE ${whereClauses.join(' AND ')}';

    if (trimmedQuery.isEmpty) {
      final rows = await db.rawQuery(
        'SELECT c.* FROM cases c $whereSql ORDER BY c.year DESC, c.id DESC LIMIT ?',
        [...whereArgs, limit],
      );
      return rows
          .map(
            (row) => CaseSearchResult(
              legalCase: LegalCase.fromDbMap(row),
              relevanceScore: 1.0,
            ),
          )
          .toList();
    }

    // Querying SQLite FTS5 first for exact G.R. numbers, statutes, Latin maxims, and keyword hits with BM25 weighting.
    final ftsQuery = buildFtsQuery(trimmedQuery);
    final ftsRanks = <int, double>{};
    final ftsSnippets = <int, String>{};

    if (ftsQuery.isNotEmpty) {
      final ftsFilter = whereClauses.isEmpty
          ? 'WHERE cases_fts MATCH ?'
          : 'WHERE cases_fts MATCH ? AND ${whereClauses.join(' AND ')}';

      try {
        final ftsRows = await db.rawQuery(
          '''
          SELECT c.id,
                 bm25(cases_fts, 12.0, 7.0, 2.0, 3.0, 1.0, 2.5, 6.0) AS rank_score,
                 snippet(cases_fts, 4, '«', '»', '…', 22) AS hit_snippet
          FROM cases_fts
          JOIN cases c ON c.id = cases_fts.rowid
          $ftsFilter
          ORDER BY rank_score ASC
          LIMIT 60
          ''',
          [ftsQuery, ...whereArgs],
        );

        for (final row in ftsRows) {
          final id = row['id'] as int;
          // SQLite BM25 returns negative scores where more negative means stronger match; inverting into (0, 1].
          final rawRank = (row['rank_score'] as num?)?.toDouble() ?? 0.0;
          final normalizedFts = 1.0 / (1.0 + math.exp(rawRank * 0.18));
          ftsRanks[id] = normalizedFts.clamp(0.0, 1.0);
          final snippet = (row['hit_snippet'] as String?)?.trim();
          if (snippet != null && snippet.isNotEmpty) {
            ftsSnippets[id] = snippet;
          }
        }
      } catch (_) {
        // Falling back cleanly to local vector + lexical scoring if an unusual FTS syntax token fails to parse.
      }
    }

    // Loading metadata-filtered candidates to compute local cosine similarity and exact citation boosts.
    final candidateRows = await db.rawQuery(
      'SELECT c.* FROM cases c $whereSql',
      whereArgs,
    );

    final queryVector = buildLocalVector(trimmedQuery);
    final normalizedQueryGr =
        trimmedQuery.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final numericTokens = RegExp(r'\d{4,7}')
        .allMatches(trimmedQuery)
        .map((m) => m.group(0)!)
        .toList();
    final queryLower = trimmedQuery.toLowerCase();

    final scored = <CaseSearchResult>[];

    for (final row in candidateRows) {
      final legalCase = LegalCase.fromDbMap(row);
      final caseId = legalCase.id ?? -1;
      final ftsScore = ftsRanks[caseId] ?? 0.0;

      // Detecting exact or numeric G.R. / A.M. citation match for top-priority ranking.
      var exactCitation = false;
      if (normalizedQueryGr.length >= 4 &&
          (legalCase.normalizedGrNumber == normalizedQueryGr ||
              legalCase.normalizedGrNumber.contains(normalizedQueryGr))) {
        exactCitation = true;
      } else if (numericTokens.any((numStr) => legalCase.grNumber.contains(numStr))) {
        exactCitation = true;
      }

      // Computing cosine similarity over local legal concept + lexical term vectors for offline semantic recall.
      final docVector = _decodeVector(row['vector_json'] as String?);
      final semanticScore = cosineSimilarity(queryVector, docVector);

      // Boosting matches where the query phrase appears verbatim in the title or established doctrines.
      var phraseBonus = 0.0;
      if (legalCase.title.toLowerCase().contains(queryLower)) {
        phraseBonus += 0.20;
      }
      if (legalCase.doctrines.toLowerCase().contains(queryLower)) {
        phraseBonus += 0.18;
      }

      final combinedScore = (exactCitation ? 0.50 : 0.0) +
          (ftsScore * 0.40) +
          (semanticScore * 0.38) +
          phraseBonus;

      if (exactCitation || ftsScore > 0.0 || semanticScore >= 0.08 || phraseBonus > 0.0) {
        scored.add(
          CaseSearchResult(
            legalCase: legalCase,
            relevanceScore: combinedScore.clamp(0.0, 1.5),
            ftsScore: ftsScore,
            semanticScore: semanticScore,
            exactCitationMatch: exactCitation,
            snippet: ftsSnippets[caseId] ?? _fallbackSnippet(legalCase, trimmedQuery),
          ),
        );
      }
    }

    scored.sort((a, b) {
      final byScore = b.relevanceScore.compareTo(a.relevanceScore);
      if (byScore != 0) return byScore;
      return b.legalCase.year.compareTo(a.legalCase.year);
    });

    return scored.take(limit).toList();
  }

  // Building a safe FTS5 MATCH expression supporting prefix matching on legal terms and G.R. numbers.
  static String buildFtsQuery(String rawQuery) {
    final cleaned = rawQuery
        .replaceAll(RegExp(r'["*():^~]'), ' ')
        .replaceAll('-', ' ')
        .trim();
    if (cleaned.isEmpty) return '';

    final tokens = cleaned
        .split(RegExp(r'\s+'))
        .map((t) => t.trim())
        .where((t) => t.length >= 2 && !_stopWords.contains(t.toLowerCase()))
        .toList();

    if (tokens.isEmpty) {
      final fallbackTokens = cleaned
          .split(RegExp(r'\s+'))
          .where((t) => t.isNotEmpty)
          .toList();
      if (fallbackTokens.isEmpty) return '';
      return fallbackTokens.map((t) => '"$t"*').join(' OR ');
    }

    // Joining tokens with OR in FTS5 while BM25 naturally rewards documents matching more terms.
    return tokens.map((t) => '"$t"*').join(' OR ');
  }

  /// Generates a normalized local sparse TF + legal concept vector for offline cosine similarity.
  static Map<String, double> buildLocalVector(String text) {
    final lower = text.toLowerCase();
    final weights = <String, double>{};

    // Extracting normalized lexical tokens and statutory references.
    final words = RegExp(r'[a-z0-9]{2,}')
        .allMatches(lower)
        .map((m) => m.group(0)!)
        .where((w) => !_stopWords.contains(w))
        .toList();

    for (final word in words) {
      final stem = _lightStem(word);
      weights[stem] = (weights[stem] ?? 0.0) + 1.0;
    }

    // Adding adjacent bigrams to capture Latin maxims and multi-word legal doctrines.
    for (var i = 0; i < words.length - 1; i++) {
      final bigram = '${_lightStem(words[i])}_${_lightStem(words[i + 1])}';
      weights[bigram] = (weights[bigram] ?? 0.0) + 0.6;
    }

    // Projecting domain keywords into Philippine legal concept clusters so conceptual queries match doctrines offline.
    for (final entry in _legalConceptClusters.entries) {
      var clusterHits = 0.0;
      for (final trigger in entry.value) {
        if (lower.contains(trigger)) {
          clusterHits += 1.0;
        }
      }
      if (clusterHits > 0) {
        weights[entry.key] = (weights[entry.key] ?? 0.0) + (2.4 * math.log(1 + clusterHits));
      }
    }

    // L2-normalizing vector weights so cosine similarity is a direct dot product.
    var normSq = 0.0;
    for (final value in weights.values) {
      normSq += value * value;
    }
    if (normSq == 0.0) return const {};

    final norm = math.sqrt(normSq);
    final normalized = <String, double>{};
    // Retaining top 160 weighted dimensions per document to keep SQLite rows compact and fast.
    final sortedEntries = weights.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    for (final entry in sortedEntries.take(160)) {
      normalized[entry.key] = double.parse((entry.value / norm).toStringAsFixed(5));
    }
    return normalized;
  }

  /// Computes cosine similarity between two L2-normalized sparse vectors.
  static double cosineSimilarity(
    Map<String, double> a,
    Map<String, double> b,
  ) {
    if (a.isEmpty || b.isEmpty) return 0.0;
    final smaller = a.length <= b.length ? a : b;
    final larger = a.length <= b.length ? b : a;

    var dot = 0.0;
    for (final entry in smaller.entries) {
      final other = larger[entry.key];
      if (other != null) {
        dot += entry.value * other;
      }
    }
    return dot.clamp(0.0, 1.0);
  }

  static String _lightStem(String word) {
    if (word.length <= 4) return word;
    if (word.endsWith('ies') && word.length > 5) {
      return '${word.substring(0, word.length - 3)}y';
    }
    if (word.endsWith('ing') && word.length > 6) {
      return word.substring(0, word.length - 3);
    }
    if (word.endsWith('ed') && word.length > 5) {
      return word.substring(0, word.length - 2);
    }
    if (word.endsWith('es') && word.length > 5) {
      return word.substring(0, word.length - 2);
    }
    if (word.endsWith('s') && !word.endsWith('ss')) {
      return word.substring(0, word.length - 1);
    }
    return word;
  }

  Map<String, double> _decodeVector(String? rawJson) {
    if (rawJson == null || rawJson.isEmpty) return const {};
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is Map<String, dynamic>) {
        return decoded.map(
          (key, value) => MapEntry(key, (value as num).toDouble()),
        );
      }
    } catch (_) {
      return const {};
    }
    return const {};
  }

  String _fallbackSnippet(LegalCase legalCase, String query) {
    final source = legalCase.doctrines.isNotEmpty
        ? legalCase.doctrines
        : legalCase.fullText;
    if (source.length <= 160) return source;
    final idx = source.toLowerCase().indexOf(query.toLowerCase());
    if (idx < 0) return '${source.substring(0, 155).trim()}…';
    final start = math.max(0, idx - 50);
    final end = math.min(source.length, idx + 110);
    return '${start > 0 ? '…' : ''}${source.substring(start, end).trim()}${end < source.length ? '…' : ''}';
  }
}
