/// Primary jurisprudence search, filtering, and synchronization screen.
///
/// Responsibility: Presents debounced hybrid search, subject/year/citator
/// metadata filters, remote sync bottom sheets, and ranked decision cards while
/// delegating all indexing and network execution to [caseLibraryProvider].
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/legal_case.dart';
import '../providers/app_providers.dart';
import '../theme/app_theme.dart';
import 'case_detail_screen.dart';

/// Main jurisprudence library and hybrid search view.
///
/// Manages ephemeral UI lifecycle resources (search [TextEditingController] and
/// input debounce [Timer]) while observing [caseLibraryProvider] for reactive
/// list updates, loading indicators, and error recovery states.
class HomeSearchScreen extends ConsumerStatefulWidget {
  const HomeSearchScreen({super.key});

  @override
  ConsumerState<HomeSearchScreen> createState() => _HomeSearchScreenState();
}

class _HomeSearchScreenState extends ConsumerState<HomeSearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;

  static const List<String> _quickSearchSuggestions = [
    'G.R. No. 101083',
    'Article 36',
    'estoppel by laches',
    'battered woman',
    'pork barrel',
    'frustrated theft',
  ];

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), () {
      ref.read(caseLibraryProvider.notifier).setQuery(value);
    });
    setState(() {});
  }

  Future<void> _openSyncSheet() async {
    final queryController = TextEditingController();
    var selectedSubject = LegalSubjects.all;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
            return Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 24 + bottomInset),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Sync Philippine Jurisprudence',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Fetch decisions by G.R. number, doctrine keyword, or Bar subject from your configured public legal endpoint and cache them locally in SQLite FTS5.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: queryController,
                    decoration: const InputDecoration(
                      labelText: 'G.R. Number or Keyword (optional)',
                      hintText: 'e.g., G.R. No. 101083, psychological incapacity',
                      prefixIcon: Icon(Icons.travel_explore),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Subject Scope',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      LegalSubjects.all,
                      ...LegalSubjects.coreSubjects,
                    ].map((subject) {
                      return ChoiceChip(
                        label: Text(subject),
                        selected: selectedSubject == subject,
                        onSelected: (_) =>
                            setModalState(() => selectedSubject = subject),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () async {
                            Navigator.of(sheetContext).pop();
                            final msg = await ref
                                .read(caseLibraryProvider.notifier)
                                .syncFromSource(
                                  query: queryController.text,
                                  subject: selectedSubject,
                                );
                            if (mounted) {
                              ScaffoldMessenger.of(this.context).showSnackBar(
                                SnackBar(content: Text(msg)),
                              );
                            }
                          },
                          icon: const Icon(Icons.cloud_download_outlined),
                          label: const Text('Sync Decisions'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    queryController.dispose();
  }

  Future<void> _openFilterSheet(CaseLibraryState libraryState) async {
    int? minYear = libraryState.minYear;
    int? maxYear = libraryState.maxYear;
    GoodLawStatus? status = libraryState.goodLawFilter;

    final minController = TextEditingController(text: minYear?.toString() ?? '');
    final maxController = TextEditingController(text: maxYear?.toString() ?? '');

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
            return Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 24 + bottomInset),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Filter Decisions',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: minController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'From Year',
                            hintText: '1965',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: maxController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'To Year',
                            hintText: '2026',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Citator Good-Law Status',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('Any Status'),
                        selected: status == null,
                        onSelected: (_) => setModalState(() => status = null),
                      ),
                      ...GoodLawStatus.values.map(
                        (s) => ChoiceChip(
                          label: Text(s.label),
                          selected: status == s,
                          onSelected: (_) => setModalState(() => status = s),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          ref.read(caseLibraryProvider.notifier).clearFilters();
                        },
                        child: const Text('Reset All'),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: () {
                          final parsedMin = int.tryParse(minController.text.trim());
                          final parsedMax = int.tryParse(maxController.text.trim());
                          Navigator.of(sheetContext).pop();
                          ref
                              .read(caseLibraryProvider.notifier)
                              .setMetadataFilters(
                                minYear: parsedMin,
                                maxYear: parsedMax,
                                goodLawFilter: status,
                              );
                        },
                        child: const Text('Apply Filters'),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    minController.dispose();
    maxController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final libraryState = ref.watch(caseLibraryProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Legal Study AI · PH',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 19),
            ),
            Text(
              '${libraryState.totalCachedCount} offline decision(s) · ${libraryState.searchEngineLabel} + Vector',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Filter by year or citator status',
            onPressed: () => _openFilterSheet(libraryState),
            icon: Badge(
              isLabelVisible: libraryState.minYear != null ||
                  libraryState.maxYear != null ||
                  libraryState.goodLawFilter != null,
              child: const Icon(Icons.filter_list),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: FilledButton.tonalIcon(
              onPressed: libraryState.isSyncing ? null : _openSyncSheet,
              icon: libraryState.isSyncing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync, size: 18),
              label: const Text('Sync'),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
            child: TextField(
              controller: _searchController,
              onChanged: _onSearchChanged,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search G.R. No., statute, Latin maxim, or concept…',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        onPressed: () {
                          _searchController.clear();
                          ref.read(caseLibraryProvider.notifier).setQuery('');
                          setState(() {});
                        },
                        icon: const Icon(Icons.close),
                      )
                    : null,
              ),
            ),
          ),
          SizedBox(
            height: 40,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              itemCount: LegalSubjects.filterOptions.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final subject = LegalSubjects.filterOptions[index];
                final isSelected = libraryState.selectedSubject == subject;
                return FilterChip(
                  label: Text(subject),
                  selected: isSelected,
                  onSelected: (_) =>
                      ref.read(caseLibraryProvider.notifier).setSubject(subject),
                );
              },
            ),
          ),
          if (_searchController.text.isEmpty && libraryState.totalCachedCount > 0)
            SizedBox(
              height: 42,
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                scrollDirection: Axis.horizontal,
                itemCount: _quickSearchSuggestions.length,
                separatorBuilder: (_, _) => const SizedBox(width: 6),
                itemBuilder: (context, index) {
                  final term = _quickSearchSuggestions[index];
                  return ActionChip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.search, size: 14),
                    label: Text(term),
                    onPressed: () {
                      _searchController.text = term;
                      ref.read(caseLibraryProvider.notifier).setQuery(term);
                      setState(() {});
                    },
                  );
                },
              ),
            ),
          if (libraryState.minYear != null ||
              libraryState.maxYear != null ||
              libraryState.goodLawFilter != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  Icon(Icons.tune, size: 16, color: colorScheme.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _activeFilterSummary(libraryState),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () =>
                        ref.read(caseLibraryProvider.notifier).clearFilters(),
                    child: const Text('Clear'),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Expanded(
            child: _buildResultsList(libraryState),
          ),
        ],
      ),
    );
  }

  String _activeFilterSummary(CaseLibraryState state) {
    final parts = <String>[];
    if (state.minYear != null || state.maxYear != null) {
      parts.add('Years: ${state.minYear ?? 'Any'}–${state.maxYear ?? 'Present'}');
    }
    if (state.goodLawFilter != null) {
      parts.add('Status: ${state.goodLawFilter!.label}');
    }
    return parts.join(' · ');
  }

  Widget _buildResultsList(CaseLibraryState state) {
    if (state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: 48,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(height: 12),
              Text(
                state.errorMessage!,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () =>
                    ref.read(caseLibraryProvider.notifier).syncLandmarkPack(),
                icon: const Icon(Icons.refresh),
                label: const Text('Retry & Load Landmark Cases'),
              ),
            ],
          ),
        ),
      );
    }

    if (state.results.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.menu_book_outlined,
                size: 52,
                color: Theme.of(context).colorScheme.outline,
              ),
              const SizedBox(height: 12),
              Text(
                state.query.isEmpty
                    ? 'No decisions match your current filters.'
                    : 'No offline hits for "${state.query}".',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                'Try another G.R. number, doctrine, or tap Sync to fetch decisions.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _openSyncSheet,
                icon: const Icon(Icons.sync),
                label: const Text('Sync Decisions'),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => ref.read(caseLibraryProvider.notifier).refreshResults(),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemCount: state.results.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final hit = state.results[index];
          return _CaseCard(
            result: hit,
            isSearchActive: state.query.trim().isNotEmpty,
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => CaseDetailScreen(legalCase: hit.legalCase),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _CaseCard extends StatelessWidget {
  const _CaseCard({
    required this.result,
    required this.isSearchActive,
    required this.onTap,
  });

  final CaseSearchResult result;
  final bool isSearchActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final legalCase = result.legalCase;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final statusColor =
        AppTheme.statusColor(legalCase.goodLawStatus, theme.brightness);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      legalCase.grNumber,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colorScheme.onPrimaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      legalCase.goodLawStatus.label,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (legalCase.hasDigest)
                    Tooltip(
                      message: 'AI Digest cached offline',
                      child: Icon(
                        Icons.auto_awesome,
                        size: 16,
                        color: colorScheme.secondary,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                legalCase.title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${legalCase.subject} · ${legalCase.decisionDate} · ${legalCase.ponente}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              if (isSearchActive && (result.snippet ?? '').isNotEmpty) ...[
                const SizedBox(height: 8),
                _HighlightedSnippet(snippet: result.snippet!),
              ] else if (legalCase.doctrines.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  legalCase.doctrines,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurface.withValues(alpha: 0.85),
                  ),
                ),
              ],
              if (isSearchActive) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (result.exactCitationMatch)
                      _MetricTag(
                        label: 'Exact Citation',
                        color: colorScheme.primary,
                      )
                    else if (result.ftsScore > 0 && result.semanticScore > 0.12)
                      _MetricTag(
                        label: 'Hybrid FTS5 + Concept',
                        color: colorScheme.tertiary,
                      )
                    else if (result.semanticScore >= 0.12)
                      _MetricTag(
                        label: 'Conceptual Match',
                        color: colorScheme.secondary,
                      )
                    else
                      _MetricTag(
                        label: 'FTS5 Keyword Hit',
                        color: colorScheme.primary,
                      ),
                    const Spacer(),
                    Text(
                      'Score ${(result.relevanceScore * 100).clamp(1, 100).round()}%',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MetricTag extends StatelessWidget {
  const _MetricTag({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: color.withValues(alpha: 0.45)),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}

// Rendering SQLite FTS5 «highlighted» tokens cleanly inside search result previews.
class _HighlightedSnippet extends StatelessWidget {
  const _HighlightedSnippet({required this.snippet});

  final String snippet;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spans = <TextSpan>[];
    final pattern = RegExp(r'«([^»]+)»');
    var cursor = 0;

    for (final match in pattern.allMatches(snippet)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: snippet.substring(cursor, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(1),
          style: TextStyle(
            fontWeight: FontWeight.w700,
            backgroundColor: theme.colorScheme.secondaryContainer,
            color: theme.colorScheme.onSecondaryContainer,
          ),
        ),
      );
      cursor = match.end;
    }

    if (cursor < snippet.length) {
      spans.add(TextSpan(text: snippet.substring(cursor)));
    }

    return RichText(
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      text: TextSpan(
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurface.withValues(alpha: 0.85),
          height: 1.4,
        ),
        children: spans,
      ),
    );
  }
}
