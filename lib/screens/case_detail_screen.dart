/// Detailed Supreme Court decision reader, grounded AI Digest synthesizer, and
/// ALAC Bar Exam issue spotter screen.
///
/// Responsibility: Renders three focused study tabs (`Full Text`, `AI Digest`,
/// and `ALAC Spotter`), handles client-side citation highlighting and
/// hypothetical input validation, and coordinates async Gemini 2.5 Flash calls
/// with local SQLite digest caching.
library;

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/legal_case.dart';
import '../providers/app_providers.dart';
import '../services/gemini_legal_service.dart';
import '../theme/app_theme.dart';
import 'socratic_quiz_screen.dart';

/// Tabbed study workspace for a single [LegalCase].
///
/// Maintains local screen state for reading typography, async AI loading flags,
/// and form controllers ([TextEditingController] disposed on screen teardown),
/// while persisting newly generated digests back into [caseLibraryProvider].
class CaseDetailScreen extends ConsumerStatefulWidget {
  const CaseDetailScreen({super.key, required this.legalCase});

  final LegalCase legalCase;

  @override
  ConsumerState<CaseDetailScreen> createState() => _CaseDetailScreenState();
}

class _CaseDetailScreenState extends ConsumerState<CaseDetailScreen> {
  late LegalCase _case;
  double _fontSize = 15.5;

  bool _isGeneratingDigest = false;
  String? _digestError;

  final TextEditingController _alacController = TextEditingController();
  bool _isRunningAlac = false;
  String? _alacOutput;
  String? _alacError;
  List<LegalCase> _alacRetrievedCases = const [];

  // Highlighting Philippine G.R. citations, constitutional articles, statutes, rules, and Latin maxims inside the decision reader.
  static final RegExp _citationPattern = RegExp(
    r'\b(?:G\.?\s*R\.?\s*Nos?\.?\s*(?:L-)?\d+(?:-\d+)?'
    r'|A\.?\s*M\.?\s*No\.?\s*[A-Z0-9\-]+'
    r'|R\.?\s*A\.?\s*No\.?\s*\d+'
    r'|P\.?\s*D\.?\s*No\.?\s*\d+'
    r'|Article\s+[IVX0-9]+(?:\(\d+\))?'
    r'|Section\s+\d+(?:\(\d+\))?'
    r'|Rule\s+\d+'
    r'|stare decisis|res judicata|locus standi|ratio decidendi'
    r'|estoppel by laches|void ab initio|sine qua non|animus lucrandi'
    r'|nulla poena sine lege|jura regalia|parens patriae'
    r'|semper praesumitur pro matrimonio|salus populi est suprema lex'
    r'|apoderamiento)\b',
    caseSensitive: false,
  );

  @override
  void initState() {
    super.initState();
    _case = widget.legalCase;
  }

  @override
  void dispose() {
    _alacController.dispose();
    super.dispose();
  }

  Future<void> _generateDigest() async {
    setState(() {
      _isGeneratingDigest = true;
      _digestError = null;
    });

    try {
      final settings = await ref.read(settingsProvider.future);
      final digest = await ref.read(geminiLegalServiceProvider).generateCaseDigest(
            apiKey: settings.geminiApiKey,
            legalCase: _case,
            model: settings.geminiModel,
          );

      if (_case.id != null) {
        await ref
            .read(caseLibraryProvider.notifier)
            .saveCaseDigest(_case.id!, digest);
      }

      if (mounted) {
        setState(() {
          _case = _case.copyWith(digestSummary: digest);
          _isGeneratingDigest = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isGeneratingDigest = false;
          _digestError = e.toString();
        });
      }
    }
  }

  Future<void> _runAlacAnalysis() async {
    final factPattern = _alacController.text.trim();
    if (factPattern.isEmpty) {
      setState(() => _alacError = 'Paste or type a hypothetical fact pattern first.');
      return;
    }

    setState(() {
      _isRunningAlac = true;
      _alacError = null;
    });

    try {
      final settings = await ref.read(settingsProvider.future);
      // Retrieving supplemental grounded cases via SQLite FTS5 + vector hybrid search alongside the active case.
      final hybridHits = await ref
          .read(hybridSearchServiceProvider)
          .searchCases(query: factPattern, limit: 3);

      final contextCases = <LegalCase>[_case];
      for (final hit in hybridHits) {
        if (hit.legalCase.grNumber != _case.grNumber) {
          contextCases.add(hit.legalCase);
        }
      }

      final analysis =
          await ref.read(geminiLegalServiceProvider).analyzeAlacIssueSpotter(
                apiKey: settings.geminiApiKey,
                factPattern: factPattern,
                retrievedCases: contextCases.take(3).toList(),
                model: settings.geminiModel,
              );

      if (mounted) {
        setState(() {
          _alacRetrievedCases = contextCases.take(3).toList();
          _alacOutput = analysis;
          _isRunningAlac = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isRunningAlac = false;
          _alacError = e.toString();
        });
      }
    }
  }

  String _sampleHypotheticalForSubject(String subject) {
    return switch (subject) {
      LegalSubjects.civil =>
        'Juan and Maria married in 2018. Since before their wedding, Juan chronically refused employment, gambled away household savings, and refused intimacy for over two years. Maria filed a petition for nullity under Article 36 without presenting a clinical psychiatrist to personally examine Juan. Should the court grant the petition?',
      LegalSubjects.criminal =>
        'X concealed three bottles of imported liquor inside a backpack inside a supermarket, walked past the cashier without paying, and was collared by a guard at the exit doors before stepping onto the street. The prosecutor charged X with consummated theft. X argues it is only frustrated theft. Decide.',
      LegalSubjects.remedial =>
        'Plaintiff filed a collection suit for a sum below the RTC jurisdictional threshold. Defendant filed an answer, participated in pre-trial and trial for 14 years, and appealed an adverse ruling. Only after losing on appeal did Defendant move to dismiss for lack of subject-matter jurisdiction. Will the motion prosper?',
      _ =>
        'A group of schoolchildren represented by their parents sued the DENR Secretary to cancel logging concessions threatening watersheds vital to future generations. The government moved to dismiss claiming petitioners lack legal standing and cancellation impairs existing timber contracts. Rule on the motion.',
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final statusColor =
        AppTheme.statusColor(_case.goodLawStatus, theme.brightness);

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _case.grNumber,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          actions: [
            TextButton.icon(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => SocraticQuizScreen(initialCase: _case),
                  ),
                );
              },
              icon: const Icon(Icons.school_outlined, size: 18),
              label: const Text('Recite'),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Full Text'),
              Tab(text: 'AI Digest'),
              Tab(text: 'ALAC Spotter'),
            ],
          ),
        ),
        body: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLow,
                border: Border(
                  bottom: BorderSide(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _case.title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _MetaBadge(
                        label: _case.goodLawStatus.label,
                        color: statusColor,
                      ),
                      _MetaBadge(
                        label: _case.subject,
                        color: colorScheme.primary,
                      ),
                      Text(
                        '${_case.decisionDate} · ${_case.ponente}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  if (_case.goodLawStatus == GoodLawStatus.modified ||
                      _case.goodLawStatus == GoodLawStatus.abandoned) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.warning_amber_rounded,
                              size: 16, color: statusColor),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Citator Alert: This ruling is marked "${_case.goodLawStatus.label}". Verify subsequent En Banc jurisprudence before citing.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: statusColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _buildFullTextTab(theme),
                  _buildDigestTab(theme),
                  _buildAlacTab(theme),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFullTextTab(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        if (_case.doctrines.isNotEmpty) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.gavel, size: 17, color: colorScheme.primary),
                      const SizedBox(width: 6),
                      Text(
                        'Key Doctrines Indexed',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _case.doctrines,
                    style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        Row(
          children: [
            Text(
              'Decision Text (Citations Highlighted)',
              style: theme.textTheme.labelLarge?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const Spacer(),
            IconButton(
              tooltip: 'Decrease text size',
              onPressed: _fontSize > 12.5
                  ? () => setState(() => _fontSize -= 1.0)
                  : null,
              icon: const Icon(Icons.text_decrease, size: 18),
            ),
            IconButton(
              tooltip: 'Increase text size',
              onPressed: _fontSize < 22.0
                  ? () => setState(() => _fontSize += 1.0)
                  : null,
              icon: const Icon(Icons.text_increase, size: 18),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SelectableText.rich(
              _buildHighlightedDecisionSpan(_case.fullText, theme),
            ),
          ),
        ),
      ],
    );
  }

  TextSpan _buildHighlightedDecisionSpan(String text, ThemeData theme) {
    final spans = <TextSpan>[];
    var cursor = 0;

    for (final match in _citationPattern.allMatches(text)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(0),
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.primary,
            backgroundColor:
                theme.colorScheme.primaryContainer.withValues(alpha: 0.48),
          ),
        ),
      );
      cursor = match.end;
    }

    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }

    return TextSpan(
      style: theme.textTheme.bodyMedium?.copyWith(
        fontSize: _fontSize,
        height: 1.62,
      ),
      children: spans,
    );
  }

  Widget _buildDigestTab(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    final settings = ref.watch(settingsProvider).value;
    final hasKey = settings?.hasApiKey ?? false;
    final activeModel = settings?.geminiModel ?? GeminiLegalService.modelName;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.auto_awesome, color: colorScheme.secondary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Strictly Grounded Case Digest ($activeModel)',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Extracts Facts, Issues, Ruling (Ratio Decidendi), and Doctrines strictly from this decision without fabricating citations. Saved automatically to SQLite for offline study.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _isGeneratingDigest ? null : _generateDigest,
                    icon: _isGeneratingDigest
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.summarize_outlined),
                    label: Text(
                      _case.hasDigest
                          ? 'Regenerate Case Digest'
                          : 'Generate Case Digest',
                    ),
                  ),
                ),
                if (!hasKey) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Tip: Add your Google AI Studio API key in Settings to enable Gemini AI synthesis.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (_digestError != null) ...[
          const SizedBox(height: 12),
          _ErrorBanner(message: _digestError!),
        ],
        const SizedBox(height: 12),
        if (_case.hasDigest)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: MarkdownBody(
                data: _case.digestSummary,
                selectable: true,
              ),
            ),
          )
        else if (!_isGeneratingDigest)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 12),
            child: Text(
              'No cached digest yet for ${_case.grNumber}. Tap "Generate Case Digest" above to synthesize a structured Bar-ready brief.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildAlacTab(ThemeData theme) {
    final colorScheme = theme.colorScheme;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'ALAC Issue Spotter (Bar Exam Mode)',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Paste a hypothetical fact pattern. Gemini pairs this case with top locally retrieved authorities to draft a grounded Answer, Legal Basis, Application, and Conclusion.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _alacController,
                  minLines: 4,
                  maxLines: 8,
                  decoration: const InputDecoration(
                    hintText: 'Paste a Philippine Bar Exam hypothetical fact pattern…',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.lightbulb_outline, size: 16),
                      label: const Text('Load Sample Hypothetical'),
                      onPressed: () {
                        _alacController.text =
                            _sampleHypotheticalForSubject(_case.subject);
                      },
                    ),
                    if (_alacController.text.isNotEmpty)
                      ActionChip(
                        avatar: const Icon(Icons.clear, size: 16),
                        label: const Text('Clear'),
                        onPressed: () {
                          _alacController.clear();
                          setState(() {});
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _isRunningAlac ? null : _runAlacAnalysis,
                    icon: _isRunningAlac
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.fact_check_outlined),
                    label: const Text('Analyze in ALAC Format'),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_alacError != null) ...[
          const SizedBox(height: 12),
          _ErrorBanner(message: _alacError!),
        ],
        if (_alacRetrievedCases.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Text(
                'Grounded in:',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              ..._alacRetrievedCases.map(
                (c) => Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text('${c.title} (${c.grNumber})'),
                ),
              ),
            ],
          ),
        ],
        if (_alacOutput != null) ...[
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: MarkdownBody(
                data: _alacOutput!,
                selectable: true,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _MetaBadge extends StatelessWidget {
  const _MetaBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, color: colorScheme.onErrorContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onErrorContainer,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
