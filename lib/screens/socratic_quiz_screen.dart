/// Interactive Socratic recitation simulator screen.
///
/// Responsibility: Drives a live professor-student dialogue grounded in a
/// selected decision or Bar subject via [SocraticRecitationSession], managing
/// chat timeline state, auto-scrolling, and BYOK API-key guidance.
library;

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/legal_case.dart';
import '../providers/app_providers.dart';
import '../services/gemini_legal_service.dart';

/// Interactive Socratic recitation drill view supporting single-case or
/// subject-wide sessions.
///
/// Can be opened either as a root tab or pushed directly from
/// [CaseDetailScreen] with an [initialCase]. Properly disposes its input and
/// scroll controllers during widget teardown.
class SocraticQuizScreen extends ConsumerStatefulWidget {
  const SocraticQuizScreen({super.key, this.initialCase});

  final LegalCase? initialCase;

  @override
  ConsumerState<SocraticQuizScreen> createState() => _SocraticQuizScreenState();
}

class _SocraticQuizScreenState extends ConsumerState<SocraticQuizScreen> {
  final TextEditingController _answerController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  bool _subjectMode = false;
  LegalCase? _selectedCase;
  String _selectedSubject = LegalSubjects.constitutional;

  SocraticRecitationSession? _session;
  final List<SocraticMessage> _messages = [];
  bool _isThinking = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedCase = widget.initialCase;
  }

  @override
  void dispose() {
    _answerController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _startRecitation(List<LegalCase> availableCases) async {
    final focusCases = _subjectMode
        ? availableCases.where((c) => c.subject == _selectedSubject).toList()
        : (_selectedCase != null
            ? [_selectedCase!]
            : (availableCases.isNotEmpty ? [availableCases.first] : <LegalCase>[]));

    if (focusCases.isEmpty) {
      setState(() {
        _error = 'No synced cases available for the selected topic. Sync cases first.';
      });
      return;
    }

    final topicLabel = _subjectMode
        ? '$_selectedSubject (${focusCases.length} synced case(s))'
        : '${focusCases.first.title} (${focusCases.first.grNumber})';

    setState(() {
      _isThinking = true;
      _error = null;
      _messages.clear();
    });

    try {
      final settings = await ref.read(settingsProvider.future);
      final session = ref.read(geminiLegalServiceProvider).createSocraticSession(
            apiKey: settings.geminiApiKey,
            focusCases: focusCases,
            topicLabel: topicLabel,
            model: settings.geminiModel,
          );
      final opening = await session.openingQuestion();
      if (!mounted) return;
      setState(() {
        _session = session;
        _messages.add(
          SocraticMessage(
            isProfessor: true,
            content: opening,
            timestamp: DateTime.now(),
            stage: _extractStage(opening),
          ),
        );
        _isThinking = false;
      });
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isThinking = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _submitAnswer() async {
    final text = _answerController.text.trim();
    if (text.isEmpty || _session == null || _isThinking) return;

    _answerController.clear();
    setState(() {
      _messages.add(
        SocraticMessage(
          isProfessor: false,
          content: text,
          timestamp: DateTime.now(),
        ),
      );
      _isThinking = true;
      _error = null;
    });
    _scrollToBottom();

    try {
      final reply = await _session!.submitAnswer(text);
      if (!mounted) return;
      setState(() {
        _messages.add(
          SocraticMessage(
            isProfessor: true,
            content: reply,
            timestamp: DateTime.now(),
            stage: _extractStage(reply),
          ),
        );
        _isThinking = false;
      });
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isThinking = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _triggerQuickAction({required bool reveal}) async {
    if (_session == null || _isThinking) return;
    setState(() {
      _messages.add(
        SocraticMessage(
          isProfessor: false,
          content: reveal
              ? 'I pass, Professor. Please reveal the ruling and proceed.'
              : 'May I request a Socratic hint, Professor?',
          timestamp: DateTime.now(),
        ),
      );
      _isThinking = true;
      _error = null;
    });
    _scrollToBottom();

    try {
      final reply = reveal
          ? await _session!.revealAndAdvance()
          : await _session!.requestHint();
      if (!mounted) return;
      setState(() {
        _messages.add(
          SocraticMessage(
            isProfessor: true,
            content: reply,
            timestamp: DateTime.now(),
            stage: _extractStage(reply),
          ),
        );
        _isThinking = false;
      });
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isThinking = false;
        _error = e.toString();
      });
    }
  }

  String? _extractStage(String text) {
    final match = RegExp(r'\[Stage:\s*([^\]]+)\]', caseSensitive: false)
        .firstMatch(text);
    return match?.group(1)?.trim();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final libraryState = ref.watch(caseLibraryProvider);
    final settings = ref.watch(settingsProvider).value;
    final availableCases = libraryState.results.map((r) => r.legalCase).toList();

    // Defaulting selection to the first cached case if none was passed in.
    if (_selectedCase == null && availableCases.isNotEmpty) {
      _selectedCase = availableCases.first;
    }

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Socratic Recitation',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          if (_session != null)
            IconButton(
              tooltip: 'Reset Recitation',
              onPressed: _isThinking
                  ? null
                  : () {
                      setState(() {
                        _session = null;
                        _messages.clear();
                        _error = null;
                      });
                    },
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: Column(
        children: [
          if (settings != null && !settings.hasApiKey)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(Icons.key_outlined,
                      color: colorScheme.onSecondaryContainer),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Configure your Gemini API key in Settings to start live Socratic recitations.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                  if (widget.initialCase == null)
                    TextButton(
                      onPressed: () =>
                          ref.read(navIndexProvider.notifier).setIndex(2),
                      child: const Text('Settings'),
                    ),
                ],
              ),
            ),
          _buildTopicSelector(theme, availableCases),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _error!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ),
          Expanded(
            child: _messages.isEmpty
                ? _buildEmptyState(theme, availableCases)
                : ListView.separated(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    itemCount: _messages.length + (_isThinking ? 1 : 0),
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      if (index == _messages.length) {
                        return const Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: EdgeInsets.all(8),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                ),
                                SizedBox(width: 10),
                                Text('Professor is evaluating your answer…'),
                              ],
                            ),
                          ),
                        );
                      }
                      return _RecitationBubble(message: _messages[index]);
                    },
                  ),
          ),
          if (_session != null) _buildInputBar(theme),
        ],
      ),
    );
  }

  Widget _buildTopicSelector(ThemeData theme, List<LegalCase> availableCases) {
    final colorScheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 6),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Case Drill')),
                  ButtonSegment(value: true, label: Text('Subject Drill')),
                ],
                selected: {_subjectMode},
                onSelectionChanged: (selection) {
                  setState(() {
                    _subjectMode = selection.first;
                    _session = null;
                    _messages.clear();
                  });
                },
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: _isThinking || availableCases.isEmpty
                    ? null
                    : () => _startRecitation(availableCases),
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: Text(_session == null ? 'Begin' : 'Restart'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_subjectMode)
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: LegalSubjects.coreSubjects.map((subject) {
                return ChoiceChip(
                  label: Text(subject),
                  selected: _selectedSubject == subject,
                  onSelected: (_) {
                    setState(() {
                      _selectedSubject = subject;
                      _session = null;
                      _messages.clear();
                    });
                  },
                );
              }).toList(),
            )
          else if (availableCases.isNotEmpty)
            InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Recitation Case',
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  isExpanded: true,
                  value: availableCases.any(
                          (c) => c.grNumber == _selectedCase?.grNumber)
                      ? _selectedCase!.grNumber
                      : availableCases.first.grNumber,
                  items: availableCases
                      .map(
                        (c) => DropdownMenuItem<String>(
                          value: c.grNumber,
                          child: Text(
                            '${c.title} (${c.grNumber})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (gr) {
                    if (gr == null) return;
                    final chosen = availableCases.firstWhere(
                      (c) => c.grNumber == gr,
                    );
                    setState(() {
                      _selectedCase = chosen;
                      _session = null;
                      _messages.clear();
                    });
                  },
                ),
              ),
            )
          else
            Text(
              'No synced cases found. Open Jurisprudence and sync cases first.',
              style: theme.textTheme.bodySmall,
            ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(ThemeData theme, List<LegalCase> availableCases) {
    final colorScheme = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.record_voice_over_outlined,
                size: 52, color: colorScheme.primary),
            const SizedBox(height: 12),
            Text(
              'Law School Recitation Simulator',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Gemini acts as a strict Philippine law professor—grilling you one question at a time on facts, procedural posture, issue, ruling, and doctrine, grading each answer strictly against the actual Supreme Court decision.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: _isThinking || availableCases.isEmpty
                  ? null
                  : () => _startRecitation(availableCases),
              icon: const Icon(Icons.gavel),
              label: const Text('Call Me to Recite'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInputBar(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        decoration: BoxDecoration(
          color: colorScheme.surface,
          border: Border(
            top: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                ActionChip(
                  avatar: const Icon(Icons.tips_and_updates_outlined, size: 16),
                  label: const Text('Hint'),
                  onPressed:
                      _isThinking ? null : () => _triggerQuickAction(reveal: false),
                ),
                const SizedBox(width: 8),
                ActionChip(
                  avatar: const Icon(Icons.fast_forward_outlined, size: 16),
                  label: const Text('Pass & Reveal Ruling'),
                  onPressed:
                      _isThinking ? null : () => _triggerQuickAction(reveal: true),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: _answerController,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _submitAnswer(),
                    decoration: const InputDecoration(
                      hintText: 'State your answer, Counsel…',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _isThinking ? null : _submitAnswer,
                  icon: const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RecitationBubble extends StatelessWidget {
  const _RecitationBubble({required this.message});

  final SocraticMessage message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isProf = message.isProfessor;

    return Align(
      alignment: isProf ? Alignment.centerLeft : Alignment.centerRight,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.86,
        ),
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: isProf
                ? colorScheme.surfaceContainerHigh
                : colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isProf ? Icons.gavel_rounded : Icons.person_outline,
                    size: 14,
                    color: isProf
                        ? colorScheme.primary
                        : colorScheme.onPrimaryContainer,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    isProf ? 'Professor' : 'Counsel (You)',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: isProf
                          ? colorScheme.primary
                          : colorScheme.onPrimaryContainer,
                    ),
                  ),
                  if (isProf && message.stage != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        message.stage!,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 10,
                          color: colorScheme.onSecondaryContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              if (isProf)
                MarkdownBody(
                  data: message.content,
                  selectable: true,
                )
              else
                SelectableText(
                  message.content,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
