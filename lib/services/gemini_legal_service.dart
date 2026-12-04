/// Cloud AI service integrating Google Gemini 3.5 Flash-Lite for grounded legal
/// study workflows.
///
/// Responsibility: Encapsulates BYOK API key validation, grounded RAG prompt
/// assembly (Case Digests, ALAC Bar Exam analysis), and stateful multi-turn
/// Socratic recitation chat sessions, isolating external AI SDK dependencies
/// from presentation widgets.
library;

import 'package:google_generative_ai/google_generative_ai.dart';

import '../models/legal_case.dart';

/// Orchestrates grounded Philippine legal AI workflows on Gemini 3.5+ models.
///
/// Defaults to `gemini-3.5-flash-lite` (with runtime model selection supported
/// via Settings), enforces strict citation grounding via system instructions,
/// and throws typed exceptions ([GeminiConfigurationException],
/// [GeminiServiceException]) so the UI can surface clear recovery guidance.
class GeminiLegalService {
  static const String modelName = 'gemini-3.5-flash-lite';
  static const List<String> recommendedModels = [
    'gemini-3.5-flash-lite',
    'gemini-3.6-flash',
  ];

  /// Verifies that the user has supplied a non-empty BYOK Google AI Studio API key.
  static void _requireApiKey(String apiKey) {
    if (apiKey.trim().isEmpty) {
      throw const GeminiConfigurationException(
        'No Gemini API key configured. Enter your Google AI Studio API key in Settings to use AI Digest, ALAC Spotter, and Socratic Recitation.',
      );
    }
  }

  /// Generates a strictly grounded Philippine Law School Case Digest from the retrieved case text.
  Future<String> generateCaseDigest({
    required String apiKey,
    required LegalCase legalCase,
    String? model,
  }) async {
    _requireApiKey(apiKey);
    final selectedModel =
        (model == null || model.trim().isEmpty) ? modelName : model.trim();

    final generativeModel = GenerativeModel(
      model: selectedModel,
      apiKey: apiKey.trim(),
      generationConfig: GenerationConfig(
        temperature: 0.2,
        maxOutputTokens: 8192,
      ),
      systemInstruction: Content.system(
        'You are a Philippine Supreme Court legal analyst and Bar review mentor. '
        'Produce strictly grounded case digests based ONLY on the provided source decision text. '
        'NEVER fabricate G.R. numbers, dates, ponentes, statutes, or rulings not present in the source text. '
        'If a detail is not in the source text, explicitly state "Not stated in the retrieved text." '
        'Format output cleanly in Markdown with these exact headings:\n'
        '## Citation & Status\n'
        '## Facts\n'
        '## Issues\n'
        '## Ruling (Ratio Decidendi)\n'
        '## Doctrines Established',
      ),
    );

    final prompt = '''
Generate a comprehensive, strictly grounded Philippine Law School Case Digest for the following Supreme Court decision.

Case Title: ${legalCase.title}
Docket / G.R. Number: ${legalCase.grNumber}
Date: ${legalCase.decisionDate}
Ponente: ${legalCase.ponente}
Subject: ${legalCase.subject}
Citator Status: ${legalCase.goodLawStatus.label}

--- RETRIEVED DECISION TEXT ---
${legalCase.fullText}
--- END OF RETRIEVED TEXT ---

Requirements:
- Quote or cite only statutory provisions, constitutional articles, and G.R. numbers explicitly found in the retrieved text.
- Note any citator modification warning if the status is Modified or Abandoned.
- Keep each section concise, exam-ready, and precise for Philippine Bar study.
''';

    final response = await generativeModel.generateContent([Content.text(prompt)]);
    final text = response.text?.trim();
    if (text == null || text.isEmpty) {
      throw const GeminiServiceException(
        'Gemini returned an empty digest. Verify your API key and network connection.',
      );
    }
    return text;
  }

  /// Answers a hypothetical bar-style fact pattern using the ALAC method grounded strictly in retrieved local cases.
  Future<String> analyzeAlacIssueSpotter({
    required String apiKey,
    required String factPattern,
    required List<LegalCase> retrievedCases,
    String? model,
  }) async {
    _requireApiKey(apiKey);
    if (factPattern.trim().isEmpty) {
      throw const GeminiServiceException(
        'Enter a hypothetical fact pattern before running ALAC analysis.',
      );
    }

    final selectedModel =
        (model == null || model.trim().isEmpty) ? modelName : model.trim();

    final generativeModel = GenerativeModel(
      model: selectedModel,
      apiKey: apiKey.trim(),
      generationConfig: GenerationConfig(
        temperature: 0.25,
        maxOutputTokens: 8192,
      ),
      systemInstruction: Content.system(
        'You are a top Philippine Bar Exam coach teaching the ALAC (Answer, Legal Basis, Application, Conclusion) method. '
        'Ground your legal basis STRICTLY in the retrieved Philippine Supreme Court decisions supplied in the context. '
        'NEVER invent or hallucinate G.R. numbers, case titles, or statutory provisions not supported by the retrieved context. '
        'If the retrieved cases are insufficient to answer a sub-issue, explicitly note the gap instead of inventing citations. '
        'Use these exact Markdown headings:\n'
        '## Answer\n'
        '## Legal Basis\n'
        '## Application\n'
        '## Conclusion\n'
        '## Grounded Authorities Cited',
      ),
    );

    final contextBuffer = StringBuffer();
    for (var i = 0; i < retrievedCases.length; i++) {
      final c = retrievedCases[i];
      contextBuffer.writeln('=== RETRIEVED CASE ${i + 1} ===');
      contextBuffer.writeln(
        'Title: ${c.title} | ${c.grNumber} | ${c.decisionDate} | Ponente: ${c.ponente} | Status: ${c.goodLawStatus.label}',
      );
      if (c.doctrines.isNotEmpty) {
        contextBuffer.writeln('Doctrines: ${c.doctrines}');
      }
      contextBuffer.writeln(c.fullText);
      contextBuffer.writeln();
    }

    final prompt = '''
Analyze the following Philippine Law School / Bar Exam hypothetical fact pattern using the ALAC method.

--- HYPOTHETICAL FACT PATTERN ---
${factPattern.trim()}
--- END FACT PATTERN ---

--- RETRIEVED JURISPRUDENCE CONTEXT ---
$contextBuffer
--- END CONTEXT ---

Rules:
- Start the Answer section with a decisive categorical answer (e.g., "Yes, ..." or "No, ...").
- In Legal Basis, state the exact controlling doctrine, constitutional/statutory article, and exact Case Title + G.R. Number from the retrieved context (warning if a cited case was later modified).
- In Application, carefully match the hypothetical facts element-by-element against the controlling legal rule.
- End with a crisp one-sentence Conclusion.
''';

    final response = await generativeModel.generateContent([Content.text(prompt)]);
    final text = response.text?.trim();
    if (text == null || text.isEmpty) {
      throw const GeminiServiceException(
        'Gemini returned an empty ALAC analysis. Please try again.',
      );
    }
    return text;
  }

  /// Creates an interactive Socratic Recitation session where Gemini plays a strict Philippine law professor.
  SocraticRecitationSession createSocraticSession({
    required String apiKey,
    required List<LegalCase> focusCases,
    required String topicLabel,
    String? model,
  }) {
    _requireApiKey(apiKey);
    if (focusCases.isEmpty) {
      throw const GeminiServiceException(
        'Sync at least one case before starting a Socratic recitation.',
      );
    }

    final caseContext = StringBuffer();
    for (final c in focusCases.take(4)) {
      caseContext.writeln(
        'CASE: ${c.title} (${c.grNumber}, ${c.decisionDate}, ${c.ponente}) [Status: ${c.goodLawStatus.label}]',
      );
      if (c.doctrines.isNotEmpty) {
        caseContext.writeln('KEY DOCTRINES: ${c.doctrines}');
      }
      caseContext.writeln('FULL TEXT:\n${c.fullText}\n---');
    }

    final selectedModel =
        (model == null || model.trim().isEmpty) ? modelName : model.trim();

    final generativeModel = GenerativeModel(
      model: selectedModel,
      apiKey: apiKey.trim(),
      generationConfig: GenerationConfig(
        temperature: 0.35,
        maxOutputTokens: 4096,
      ),
      systemInstruction: Content.system('''
You are a strict, sharp, yet fair Philippine Law School Professor conducting a Socratic recitation on: $topicLabel.

STRICT GROUNDING RULES:
- Base EVERY question, grading evaluation, and doctrinal correction STRICTLY on the retrieved Supreme Court decision(s) provided below.
- NEVER fabricate G.R. numbers, facts, or rulings outside the provided text.

SOCRATIC RECITATION PROTOCOL:
1. Ask ONLY ONE focused question at a time. Never ask multi-part walls of questions.
2. Progress systematically through the recitation stages:
   - Stage 1: Material Facts
   - Stage 2: Procedural Posture
   - Stage 3: Core Legal Issue
   - Stage 4: Ruling / Ratio Decidendi
   - Stage 5: Controlling Doctrine & Hypothetical Twist
3. Whenever the student answers:
   - Grade the answer concisely on a 100-point recitation scale (e.g., **Recitation Grade: 84/100**).
   - Explicitly point out what the student got right and any missed legal elements, misstated facts, or missing statutory/constitutional citations from the actual ruling.
   - Then immediately pose the next single Socratic question labeled with its stage (e.g., **[Stage: Core Legal Issue]**).
4. Keep responses crisp, authoritative, and realistic to a Philippine law classroom.

=== AUTHORITATIVE CASE RECORD ===
$caseContext
=== END CASE RECORD ===
'''),
    );

    return SocraticRecitationSession(
      chat: generativeModel.startChat(),
      topicLabel: topicLabel,
    );
  }
}

/// Wrapper around a Gemini [ChatSession] for stateful Socratic law school recitations.
class SocraticRecitationSession {
  SocraticRecitationSession({
    required this._chat,
    required this.topicLabel,
  });

  final ChatSession _chat;
  final String topicLabel;

  Future<String> openingQuestion() async {
    final response = await _chat.sendMessage(
      Content.text(
        'Call on me to begin the Socratic recitation on $topicLabel. '
        'Briefly greet me as a law professor and ask your first single question at [Stage: Material Facts].',
      ),
    );
    return response.text?.trim() ??
        'Counsel, state the material facts of $topicLabel.';
  }

  Future<String> submitAnswer(String studentAnswer) async {
    final response = await _chat.sendMessage(Content.text(studentAnswer.trim()));
    return response.text?.trim() ??
        'Could not evaluate your response. Please restate your answer, Counsel.';
  }

  Future<String> requestHint() async {
    final response = await _chat.sendMessage(
      Content.text(
        'Professor, may I request a brief Socratic hint without giving away the entire answer?',
      ),
    );
    return response.text?.trim() ?? 'Focus on the controlling statutory element, Counsel.';
  }

  Future<String> revealAndAdvance() async {
    final response = await _chat.sendMessage(
      Content.text(
        'I pass on this question, Professor. Please state the exact ruling from the case record, note the key legal elements I missed, and move to the next Socratic question.',
      ),
    );
    return response.text?.trim() ?? 'Noted. Let us proceed to the next point.';
  }
}

/// Domain exception raised when a BYOK Gemini API key is missing.
class GeminiConfigurationException implements Exception {
  const GeminiConfigurationException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Domain exception raised when Gemini input validation or response generation fails.
class GeminiServiceException implements Exception {
  const GeminiServiceException(this.message);
  final String message;

  @override
  String toString() => message;
}
