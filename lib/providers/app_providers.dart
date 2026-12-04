/// Riverpod dependency injection graph and reactive state managers.
///
/// Responsibility: Connects UI screens to persistence, networking, and AI
/// services through unidirectional state flow ([SettingsNotifier],
/// [CaseLibraryNotifier], and [NavIndexNotifier]), ensuring clean Separation of
/// Concerns and straightforward test overrides.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/legal_case.dart';
import '../services/gemini_legal_service.dart';
import '../services/hybrid_search_service.dart';
import '../services/sc_data_service.dart';
import '../services/settings_service.dart';

/// Provides the local preferences wrapper for BYOK settings persistence.
final settingsServiceProvider = Provider<SettingsService>(
  (ref) => SettingsService(),
);

/// Provides the SQLite hybrid search engine and closes its connection on dispose.
///
/// Registering [Ref.onDispose] ties the database lifecycle to the provider scope
/// to prevent leaked file handles in tests or app teardown.
final hybridSearchServiceProvider = Provider<HybridSearchService>(
  (ref) {
    final service = HybridSearchService();
    ref.onDispose(() {
      service.close();
    });
    return service;
  },
);

/// Provides the HTTP jurisprudence fetcher and multi-format parser.
final scDataServiceProvider = Provider<ScDataService>(
  (ref) => ScDataService(),
);

/// Provides the Gemini 2.5 Flash grounded legal synthesis service.
final geminiLegalServiceProvider = Provider<GeminiLegalService>(
  (ref) => GeminiLegalService(),
);

/// Manages persisted BYOK API key, jurisprudence endpoint URL, and app theme mode.
class SettingsNotifier extends AsyncNotifier<AppSettings> {
  @override
  Future<AppSettings> build() async {
    return ref.read(settingsServiceProvider).loadSettings();
  }

  Future<void> updateApiKey(String apiKey) async {
    final service = ref.read(settingsServiceProvider);
    await service.saveApiKey(apiKey);
    final current = state.value ?? const AppSettings();
    state = AsyncData(current.copyWith(geminiApiKey: apiKey.trim()));
  }

  Future<void> updateGeminiModel(String model) async {
    final service = ref.read(settingsServiceProvider);
    await service.saveGeminiModel(model);
    final current = state.value ?? const AppSettings();
    final cleaned = model.trim().isEmpty
        ? GeminiLegalService.modelName
        : model.trim();
    state = AsyncData(current.copyWith(geminiModel: cleaned));
  }

  Future<void> updateEndpointUrl(String url) async {
    final service = ref.read(settingsServiceProvider);
    await service.saveEndpointUrl(url);
    final current = state.value ?? const AppSettings();
    final cleaned =
        url.trim().isEmpty ? ScDataService.defaultLawPhilEndpoint : url.trim();
    state = AsyncData(current.copyWith(endpointUrl: cleaned));
  }

  Future<void> updateThemeMode(ThemeMode mode) async {
    final service = ref.read(settingsServiceProvider);
    await service.saveThemeMode(mode);
    final current = state.value ?? const AppSettings();
    state = AsyncData(current.copyWith(themeMode: mode));
  }

  Future<void> markSeeded(bool value) async {
    final service = ref.read(settingsServiceProvider);
    await service.markSeeded(value);
    final current = state.value ?? const AppSettings();
    state = AsyncData(current.copyWith(initialSeedDone: value));
  }
}

final settingsProvider = AsyncNotifierProvider<SettingsNotifier, AppSettings>(
  SettingsNotifier.new,
);

/// Immutable snapshot of the local jurisprudence library, filters, and hybrid search output.
class CaseLibraryState {
  const CaseLibraryState({
    this.results = const [],
    this.query = '',
    this.selectedSubject = LegalSubjects.all,
    this.minYear,
    this.maxYear,
    this.goodLawFilter,
    this.totalCachedCount = 0,
    this.availableYears = const [],
    this.searchEngineLabel = 'FTS5',
    this.isLoading = true,
    this.isSyncing = false,
    this.statusMessage,
    this.errorMessage,
  });

  final List<CaseSearchResult> results;
  final String query;
  final String selectedSubject;
  final int? minYear;
  final int? maxYear;
  final GoodLawStatus? goodLawFilter;
  final int totalCachedCount;
  final List<int> availableYears;
  final String searchEngineLabel;
  final bool isLoading;
  final bool isSyncing;
  final String? statusMessage;
  final String? errorMessage;

  bool get hasActiveFilters =>
      selectedSubject != LegalSubjects.all ||
      minYear != null ||
      maxYear != null ||
      goodLawFilter != null;

  CaseLibraryState copyWith({
    List<CaseSearchResult>? results,
    String? query,
    String? selectedSubject,
    int? Function()? minYear,
    int? Function()? maxYear,
    GoodLawStatus? Function()? goodLawFilter,
    int? totalCachedCount,
    List<int>? availableYears,
    String? searchEngineLabel,
    bool? isLoading,
    bool? isSyncing,
    String? Function()? statusMessage,
    String? Function()? errorMessage,
  }) {
    return CaseLibraryState(
      results: results ?? this.results,
      query: query ?? this.query,
      selectedSubject: selectedSubject ?? this.selectedSubject,
      minYear: minYear != null ? minYear() : this.minYear,
      maxYear: maxYear != null ? maxYear() : this.maxYear,
      goodLawFilter:
          goodLawFilter != null ? goodLawFilter() : this.goodLawFilter,
      totalCachedCount: totalCachedCount ?? this.totalCachedCount,
      availableYears: availableYears ?? this.availableYears,
      searchEngineLabel: searchEngineLabel ?? this.searchEngineLabel,
      isLoading: isLoading ?? this.isLoading,
      isSyncing: isSyncing ?? this.isSyncing,
      statusMessage:
          statusMessage != null ? statusMessage() : this.statusMessage,
      errorMessage:
          errorMessage != null ? errorMessage() : this.errorMessage,
    );
  }
}

/// Reactive state controller coordinating local SQLite indexing, offline
/// seeding, remote syncing, and metadata-filtered hybrid search.
///
/// Wraps all asynchronous storage and network calls in graceful error handling
/// so UI screens always transition out of loading states and surface actionable
/// recovery prompts instead of hanging.
class CaseLibraryNotifier extends Notifier<CaseLibraryState> {
  @override
  CaseLibraryState build() {
    // Deferring async DB bootstrap to a microtask so initial build stays synchronous.
    Future.microtask(_initializeLibrary);
    return const CaseLibraryState(isLoading: true);
  }

  Future<void> _initializeLibrary() async {
    try {
      final searchService = ref.read(hybridSearchServiceProvider);
      final dataService = ref.read(scDataServiceProvider);
      final settingsService = ref.read(settingsServiceProvider);

      final count = await searchService.getCaseCount();
      final settings = await settingsService.loadSettings();

      // Auto-seeding landmark Philippine Supreme Court decisions on first boot so offline study works immediately.
      if (count == 0 && !settings.initialSeedDone) {
        await searchService.upsertCases(dataService.getLandmarkFallbackCases());
        await settingsService.markSeeded(true);
      }

      await refreshResults();
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: () => 'Failed to initialize offline jurisprudence index: $e',
      );
    }
  }

  Future<void> refreshResults() async {
    state = state.copyWith(isLoading: true, errorMessage: () => null);
    try {
      final searchService = ref.read(hybridSearchServiceProvider);

      final results = await searchService.searchCases(
        query: state.query,
        subject: state.selectedSubject,
        minYear: state.minYear,
        maxYear: state.maxYear,
        goodLawStatus: state.goodLawFilter,
      );
      final total = await searchService.getCaseCount();
      final years = await searchService.getAvailableYears();

      state = state.copyWith(
        results: results,
        totalCachedCount: total,
        availableYears: years,
        searchEngineLabel: searchService.activeEngine.label,
        isLoading: false,
        errorMessage: () => null,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: () => 'Search failed: $e',
      );
    }
  }

  Future<void> setQuery(String query) async {
    state = state.copyWith(query: query);
    await refreshResults();
  }

  Future<void> setSubject(String subject) async {
    state = state.copyWith(selectedSubject: subject);
    await refreshResults();
  }

  Future<void> setMetadataFilters({
    int? minYear,
    int? maxYear,
    GoodLawStatus? goodLawFilter,
  }) async {
    state = state.copyWith(
      minYear: () => minYear,
      maxYear: () => maxYear,
      goodLawFilter: () => goodLawFilter,
    );
    await refreshResults();
  }

  Future<void> clearFilters() async {
    state = state.copyWith(
      selectedSubject: LegalSubjects.all,
      minYear: () => null,
      maxYear: () => null,
      goodLawFilter: () => null,
    );
    await refreshResults();
  }

  /// Syncs decisions from the configured public repository (or offline landmark pack) and caches them in SQLite.
  Future<String> syncFromSource({
    String query = '',
    String? subject,
  }) async {
    state = state.copyWith(isSyncing: true, statusMessage: () => null);
    try {
      final settings = await ref.read(settingsProvider.future);
      final dataService = ref.read(scDataServiceProvider);
      final searchService = ref.read(hybridSearchServiceProvider);

      final outcome = await dataService.syncDecisions(
        endpointUrl: settings.endpointUrl,
        query: query,
        subject: subject,
      );

      if (outcome.cases.isNotEmpty) {
        await searchService.upsertCases(outcome.cases);
      }

      await refreshResults();
      state = state.copyWith(
        isSyncing: false,
        statusMessage: () => outcome.message,
      );
      return outcome.message;
    } catch (e) {
      final errorMsg = 'Sync failed: $e';
      state = state.copyWith(
        isSyncing: false,
        statusMessage: () => errorMsg,
      );
      return errorMsg;
    }
  }

  /// Restores the full landmark Philippine Supreme Court dataset into SQLite.
  Future<int> syncLandmarkPack() async {
    state = state.copyWith(isSyncing: true);
    try {
      final dataService = ref.read(scDataServiceProvider);
      final searchService = ref.read(hybridSearchServiceProvider);

      final seeded = await searchService.upsertCases(
        dataService.getLandmarkFallbackCases(),
      );
      await ref.read(settingsProvider.notifier).markSeeded(true);
      await refreshResults();
      state = state.copyWith(
        isSyncing: false,
        statusMessage: () =>
            'Synced $seeded landmark Philippine Supreme Court decisions.',
      );
      return seeded;
    } catch (e) {
      state = state.copyWith(
        isSyncing: false,
        errorMessage: () => 'Failed to seed landmark cases: $e',
      );
      return 0;
    }
  }

  Future<void> saveCaseDigest(int caseId, String digestMarkdown) async {
    await ref
        .read(hybridSearchServiceProvider)
        .updateCaseDigest(caseId, digestMarkdown);
    await refreshResults();
  }

  Future<void> clearLocalCache() async {
    await ref.read(hybridSearchServiceProvider).clearAllCases();
    await refreshResults();
    state = state.copyWith(
      statusMessage: () => 'Local jurisprudence cache cleared.',
    );
  }
}

final caseLibraryProvider =
    NotifierProvider<CaseLibraryNotifier, CaseLibraryState>(
  CaseLibraryNotifier.new,
);

/// Controls the active bottom-navigation tab across the root app shell.
class NavIndexNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void setIndex(int index) => state = index;
}

final navIndexProvider = NotifierProvider<NavIndexNotifier, int>(
  NavIndexNotifier.new,
);
