import 'package:flutter_test/flutter_test.dart';
import 'package:legal_study_ai/models/legal_case.dart';
import 'package:legal_study_ai/services/hybrid_search_service.dart';
import 'package:legal_study_ai/services/sc_data_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Verifying real SQLite FTS5 indexing, exact G.R. citation boosting, metadata filters, and offline conceptual similarity.
void main() {
  sqfliteFfiInit();

  group('HybridSearchService (SQLite FTS5 + Local Vector Similarity)', () {
    late HybridSearchService searchService;
    late ScDataService dataService;

    setUp(() async {
      dataService = ScDataService();
      searchService = HybridSearchService(
        dbFactory: databaseFactoryFfi,
        customDbPath: inMemoryDatabasePath,
      );
      await searchService.upsertCases(dataService.getLandmarkFallbackCases());
    });

    tearDown(() async {
      await searchService.close();
    });

    test('indexes all landmark decisions and avoids duplicates on upsert', () async {
      final initialCount = await searchService.getCaseCount();
      expect(initialCount, greaterThanOrEqualTo(11));

      // Upserting the same dataset again must update in place rather than duplicate rows.
      await searchService.upsertCases(dataService.getLandmarkFallbackCases());
      expect(await searchService.getCaseCount(), equals(initialCount));
    });

    test('ranks exact G.R. number lookup first with exactCitationMatch flag', () async {
      final results = await searchService.searchCases(query: 'G.R. No. 101083');
      expect(results, isNotEmpty);
      expect(results.first.legalCase.grNumber, equals('G.R. No. 101083'));
      expect(results.first.legalCase.title, contains('Oposa'));
      expect(results.first.exactCitationMatch, isTrue);

      // Verifying numeric-only docket search also hits exact citation boost.
      final numericHit = await searchService.searchCases(query: '196359');
      expect(numericHit, isNotEmpty);
      expect(numericHit.first.legalCase.grNumber, equals('G.R. No. 196359'));
      expect(numericHit.first.exactCitationMatch, isTrue);
    });

    test('retrieves exact Latin maxims and statutory phrases via FTS5', () async {
      final lachesResults =
          await searchService.searchCases(query: 'estoppel by laches');
      expect(lachesResults, isNotEmpty);
      expect(lachesResults.first.legalCase.grNumber, equals('G.R. No. L-21450'));
      expect(lachesResults.first.ftsScore, greaterThan(0));

      final theftMaxim =
          await searchService.searchCases(query: 'nulla poena sine lege');
      expect(theftMaxim, isNotEmpty);
      expect(theftMaxim.first.legalCase.grNumber, equals('G.R. No. 160188'));
    });

    test('matches conceptual legal queries offline via local vector cosine similarity',
        () async {
      final bwsHits = await searchService.searchCases(
        query: 'abused wife cycle of violence self defense killing sleeping husband',
      );
      expect(bwsHits, isNotEmpty);
      expect(bwsHits.first.legalCase.grNumber, equals('G.R. No. 135981'));
      expect(bwsHits.first.semanticScore, greaterThan(0.15));

      final porkHits = await searchService.searchCases(
        query: 'congressional pork barrel discretionary funds unconstitutional',
      );
      expect(porkHits, isNotEmpty);
      expect(porkHits.first.legalCase.grNumber, equals('G.R. No. 208566'));
    });

    test('applies subject, year range, and citator GoodLawStatus metadata filters',
        () async {
      final civilOnly = await searchService.searchCases(
        subject: LegalSubjects.civil,
      );
      expect(civilOnly, isNotEmpty);
      expect(
        civilOnly.every((r) => r.legalCase.subject == LegalSubjects.civil),
        isTrue,
      );

      final modifiedOnly = await searchService.searchCases(
        goodLawStatus: GoodLawStatus.modified,
      );
      expect(modifiedOnly, hasLength(1));
      expect(modifiedOnly.first.legalCase.grNumber, equals('G.R. No. 108763'));

      final modernCases = await searchService.searchCases(
        minYear: 2010,
        maxYear: 2025,
      );
      expect(modernCases, isNotEmpty);
      expect(
        modernCases.every(
          (r) => r.legalCase.year >= 2010 && r.legalCase.year <= 2025,
        ),
        isTrue,
      );
    });

    test('persists AI digest into SQLite and re-indexes it in FTS5', () async {
      final oposa = await searchService.getCaseByGrNumber('G.R. No. 101083');
      expect(oposa, isNotNull);

      await searchService.updateCaseDigest(
        oposa!.id!,
        '## Doctrines\nUniquePhraseForFtsTriggerVerification in environmental law.',
      );

      final hits = await searchService.searchCases(
        query: 'UniquePhraseForFtsTriggerVerification',
      );
      expect(hits, isNotEmpty);
      expect(hits.first.legalCase.grNumber, equals('G.R. No. 101083'));
      expect(hits.first.legalCase.hasDigest, isTrue);
    });
  });

  group('Android FTS4 and Fallback Engine Compatibility', () {
    test('works end-to-end when Android SQLite only supports FTS4', () async {
      final dataService = ScDataService();
      final fts4Service = HybridSearchService(
        dbFactory: databaseFactoryFfiNoIsolate,
        customDbPath: inMemoryDatabasePath,
        preferredEngine: FtsEngine.fts4,
      );

      await fts4Service.upsertCases(dataService.getLandmarkFallbackCases());
      expect(
        fts4Service.activeEngine,
        anyOf(equals(FtsEngine.fts4), equals(FtsEngine.fallback)),
      );
      expect(await fts4Service.getCaseCount(), greaterThanOrEqualTo(11));

      final exactHit = await fts4Service.searchCases(query: 'G.R. No. 101083');
      expect(exactHit, isNotEmpty);
      expect(exactHit.first.legalCase.grNumber, equals('G.R. No. 101083'));
      expect(exactHit.first.exactCitationMatch, isTrue);

      final lachesHit = await fts4Service.searchCases(query: 'estoppel by laches');
      expect(lachesHit, isNotEmpty);
      expect(lachesHit.first.legalCase.grNumber, equals('G.R. No. L-21450'));

      final conceptHit = await fts4Service.searchCases(query: 'pork barrel');
      expect(conceptHit, isNotEmpty);
      expect(conceptHit.first.legalCase.grNumber, equals('G.R. No. 208566'));

      await fts4Service.close();
    });

    test('works cleanly in pure lexical + local vector fallback mode', () async {
      final dataService = ScDataService();
      final fallbackService = HybridSearchService(
        dbFactory: databaseFactoryFfiNoIsolate,
        customDbPath: inMemoryDatabasePath,
        preferredEngine: FtsEngine.fallback,
      );

      await fallbackService.upsertCases(dataService.getLandmarkFallbackCases());
      expect(fallbackService.activeEngine, equals(FtsEngine.fallback));

      final hit = await fallbackService.searchCases(query: 'Article 36');
      expect(hit, isNotEmpty);
      expect(
        hit.any((r) => r.legalCase.grNumber == 'G.R. No. 196359'),
        isTrue,
      );

      await fallbackService.close();
    });
  });
}
