import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:legal_study_ai/main.dart';
import 'package:legal_study_ai/providers/app_providers.dart';
import 'package:legal_study_ai/services/hybrid_search_service.dart';
import 'package:legal_study_ai/services/sc_data_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Smoke-testing the root LegalStudyAiApp shell with in-memory SQLite FTS5 and mocked SharedPreferences.
void main() {
  sqfliteFfiInit();

  testWidgets('renders Legal Study AI shell and displays seeded landmark cases',
      (tester) async {
    SharedPreferences.setMockInitialValues({'landmark_cases_seeded_v1': true});

    final mockDataService = ScDataService(
      httpClient: MockClient((_) async => http.Response('', 200)),
    );
    final testSearchService = HybridSearchService(
      dbFactory: databaseFactoryFfiNoIsolate,
      customDbPath: inMemoryDatabasePath,
    );

    await testSearchService.upsertCases(
      mockDataService.getLandmarkFallbackCases(),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hybridSearchServiceProvider.overrideWithValue(testSearchService),
          scDataServiceProvider.overrideWithValue(mockDataService),
        ],
        child: const LegalStudyAiApp(),
      ),
    );

    // Pumping initial frame so CaseLibraryNotifier microtask queries the in-memory FTS5 index.
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Legal Study AI · PH'), findsOneWidget);
    expect(find.text('Tan-Andal v. Andal'), findsOneWidget);
    expect(find.text('Jurisprudence'), findsOneWidget);
    expect(find.text('Socratic'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);

    // Navigating to Settings tab to verify BYOK Gemini 2.5 Flash controls render cleanly.
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Settings & BYOK'), findsOneWidget);
    expect(find.byIcon(Icons.vpn_key_outlined), findsOneWidget);

    await testSearchService.close();
  });
}
