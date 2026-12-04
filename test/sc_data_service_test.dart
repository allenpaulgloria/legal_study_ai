import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:legal_study_ai/models/legal_case.dart';
import 'package:legal_study_ai/services/sc_data_service.dart';

// Testing HTML, JSON, and RSS jurisprudence parsers plus resilient fallback syncing.
void main() {
  group('ScDataService Parsers & Sync', () {
    test('parses LawPhil / SC E-Library HTML decision page accurately', () {
      const sampleHtml = '''
      <!DOCTYPE html>
      <html>
        <head>
          <title>G.R. No. 250001 - People v. Dela Cruz</title>
          <script>console.log("strip me");</script>
        </head>
        <body>
          <nav>Home | Jurisprudence</nav>
          <h2>PEOPLE OF THE PHILIPPINES vs. JUAN DELA CRUZ</h2>
          <p>G.R. No. 250001 | March 14, 2024 | En Banc</p>
          <p>GESMUNDO, C.J.:</p>
          <p>This case examines unlawful taking under Article 308 of the Revised Penal Code and confirms there is no frustrated theft.</p>
          <p>WHEREFORE, the petition is DENIED and the conviction for consummated theft is AFFIRMED.</p>
        </body>
      </html>
      ''';

      final service = ScDataService();
      final parsed = service.parseHtmlDecision(
        sampleHtml,
        sourceUrl: 'https://lawphil.net/judjuris/juri2024/mar2024/gr_250001_2024.html',
      );

      expect(parsed, isNotNull);
      expect(parsed!.grNumber, equals('G.R. No. 250001'));
      expect(parsed.decisionDate, equals('March 14, 2024'));
      expect(parsed.year, equals(2024));
      expect(parsed.ponente, contains('Gesmundo'));
      expect(parsed.subject, equals(LegalSubjects.criminal));
      expect(parsed.fullText, isNot(contains('strip me')));
      expect(parsed.fullText, contains('Article 308'));
    });

    test('parses JSON public legal API payloads', () {
      final jsonPayload = jsonEncode({
        'cases': [
          {
            'title': 'Santos v. Republic',
            'gr_number': 'G.R. No. 240123',
            'decision_date': 'August 10, 2022',
            'ponente': 'Caguioa, J.',
            'subject': 'Civil Law',
            'good_law_status': 'Good Law',
            'doctrines': 'Article 36 Family Code psychological incapacity.',
            'full_text': 'Full decision text discussing psychological incapacity.',
          }
        ]
      });

      final service = ScDataService();
      final cases = service.parseJsonDecisions(jsonPayload);
      expect(cases, hasLength(1));
      expect(cases.first.grNumber, equals('G.R. No. 240123'));
      expect(cases.first.year, equals(2022));
      expect(cases.first.subject, equals(LegalSubjects.civil));
      expect(cases.first.goodLawStatus, equals(GoodLawStatus.goodLaw));
    });

    test('parses RSS feed XML entries from jurisprudence feeds', () {
      const rssXml = '''
      <?xml version="1.0" encoding="UTF-8"?>
      <rss version="2.0">
        <channel>
          <title>Supreme Court Decisions</title>
          <item>
            <title>Republic v. Reyes (G.R. No. 231456)</title>
            <pubDate>Tue, 12 Sep 2023 00:00:00 GMT</pubDate>
            <link>https://elibrary.judiciary.gov.ph/decision/231456</link>
            <description>Land registration under the Regalian Doctrine and alienable and disposable land.</description>
          </item>
        </channel>
      </rss>
      ''';

      final service = ScDataService();
      final parsed = service.parseRssFeed(rssXml);
      expect(parsed, hasLength(1));
      expect(parsed.first.grNumber, equals('G.R. No. 231456'));
      expect(parsed.first.year, equals(2023));
      expect(parsed.first.subject, equals(LegalSubjects.civil));
    });

    test('syncDecisions parses remote JSON response and falls back cleanly on network failure',
        () async {
      final successClient = MockClient((request) async {
        return http.Response(
          jsonEncode([
            {
              'title': 'Mocked Remote v. State',
              'gr_number': 'G.R. No. 299999',
              'decision_date': 'January 5, 2025',
              'ponente': 'Leonen, J.',
              'subject': 'Constitutional Law',
              'full_text': 'Decision upholding judicial review under Section 1, Article VIII.',
            }
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final remoteService = ScDataService(httpClient: successClient);
      final remoteOutcome = await remoteService.syncDecisions(
        endpointUrl: 'https://api.example.ph/decisions',
        query: '299999',
      );
      expect(remoteOutcome.fromRemote, isTrue);
      expect(remoteOutcome.cases, hasLength(1));
      expect(remoteOutcome.cases.first.grNumber, equals('G.R. No. 299999'));

      final offlineClient = MockClient((_) async => http.Response('Offline', 503));
      final offlineService = ScDataService(httpClient: offlineClient);
      final fallbackOutcome = await offlineService.syncDecisions(
        endpointUrl: 'https://api.example.ph/decisions',
        query: 'Oposa',
      );
      expect(fallbackOutcome.fromRemote, isFalse);
      expect(fallbackOutcome.cases, isNotEmpty);
      expect(fallbackOutcome.cases.first.grNumber, equals('G.R. No. 101083'));
    });
  });
}
