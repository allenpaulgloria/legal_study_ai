/// Immutable domain models for Philippine jurisprudence, hybrid search results,
/// and Socratic recitation sessions.
///
/// Responsibility: Defines the pure data layer with explicit SQLite map
/// serialization ([LegalCase.toDbMap] / [LegalCase.fromDbMap]) and citator
/// status normalization, enforcing Separation of Concerns between data schemas
/// and UI widgets.
library;

/// Standard Philippine Bar exam subjects supported for filtering and syncing.
class LegalSubjects {
  static const String all = 'All';
  static const String constitutional = 'Constitutional Law';
  static const String civil = 'Civil Law';
  static const String criminal = 'Criminal Law';
  static const String remedial = 'Remedial Law';
  static const String commercial = 'Commercial Law';
  static const String labor = 'Labor Law';

  static const List<String> filterOptions = [
    all,
    constitutional,
    civil,
    criminal,
    remedial,
    commercial,
    labor,
  ];

  static const List<String> coreSubjects = [
    constitutional,
    civil,
    criminal,
    remedial,
  ];
}

/// Doctrinal validity indicator mirroring Philippine citator status checks.
enum GoodLawStatus {
  goodLaw('Good Law'),
  modified('Modified'),
  abandoned('Abandoned'),
  caution('Cited with Caution');

  const GoodLawStatus(this.label);

  final String label;

  static GoodLawStatus fromString(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    for (final status in values) {
      if (status.name.toLowerCase() == normalized ||
          status.label.toLowerCase() == normalized) {
        return status;
      }
    }
    if (normalized.contains('abandon') || normalized.contains('overturn')) {
      return GoodLawStatus.abandoned;
    }
    if (normalized.contains('modif') || normalized.contains('qualif')) {
      return GoodLawStatus.modified;
    }
    if (normalized.contains('caution') || normalized.contains('distinguish')) {
      return GoodLawStatus.caution;
    }
    return GoodLawStatus.goodLaw;
  }
}

/// Immutable representation of a Philippine Supreme Court decision cached in SQLite.
class LegalCase {
  const LegalCase({
    this.id,
    required this.title,
    required this.grNumber,
    required this.decisionDate,
    required this.year,
    required this.ponente,
    required this.subject,
    required this.fullText,
    this.digestSummary = '',
    this.doctrines = '',
    this.goodLawStatus = GoodLawStatus.goodLaw,
    this.sourceUrl = '',
    this.syncedAt,
  });

  final int? id;
  final String title;
  final String grNumber;
  final String decisionDate;
  final int year;
  final String ponente;
  final String subject;
  final String fullText;
  final String digestSummary;
  final String doctrines;
  final GoodLawStatus goodLawStatus;
  final String sourceUrl;
  final DateTime? syncedAt;

  // Generating a normalized G.R. key so exact citation lookups ignore punctuation differences.
  String get normalizedGrNumber =>
      grNumber.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  bool get hasDigest => digestSummary.trim().isNotEmpty;

  LegalCase copyWith({
    int? id,
    String? title,
    String? grNumber,
    String? decisionDate,
    int? year,
    String? ponente,
    String? subject,
    String? fullText,
    String? digestSummary,
    String? doctrines,
    GoodLawStatus? goodLawStatus,
    String? sourceUrl,
    DateTime? syncedAt,
  }) {
    return LegalCase(
      id: id ?? this.id,
      title: title ?? this.title,
      grNumber: grNumber ?? this.grNumber,
      decisionDate: decisionDate ?? this.decisionDate,
      year: year ?? this.year,
      ponente: ponente ?? this.ponente,
      subject: subject ?? this.subject,
      fullText: fullText ?? this.fullText,
      digestSummary: digestSummary ?? this.digestSummary,
      doctrines: doctrines ?? this.doctrines,
      goodLawStatus: goodLawStatus ?? this.goodLawStatus,
      sourceUrl: sourceUrl ?? this.sourceUrl,
      syncedAt: syncedAt ?? this.syncedAt,
    );
  }

  /// Serializes this decision into a SQLite column map for local persistence.
  ///
  /// When [vectorJson] is supplied, the precomputed local semantic vector is
  /// stored alongside structured metadata for offline cosine similarity search.
  Map<String, Object?> toDbMap({String? vectorJson}) {
    return {
      if (id != null) 'id': id,
      'title': title,
      'gr_number': grNumber,
      'normalized_gr': normalizedGrNumber,
      'decision_date': decisionDate,
      'year': year,
      'ponente': ponente,
      'subject': subject,
      'full_text': fullText,
      'digest_summary': digestSummary,
      'doctrines': doctrines,
      'good_law_status': goodLawStatus.label,
      'source_url': sourceUrl,
      'synced_at': (syncedAt ?? DateTime.now()).toIso8601String(),
      'vector_json': ?vectorJson,
    };
  }

  /// Deserializes a SQLite row [map] into an immutable [LegalCase] instance.
  ///
  /// Supplies safe defaults for nullable or legacy columns to prevent runtime
  /// cast exceptions during schema migrations.
  factory LegalCase.fromDbMap(Map<String, Object?> map) {
    return LegalCase(
      id: map['id'] as int?,
      title: (map['title'] as String?) ?? '',
      grNumber: (map['gr_number'] as String?) ?? '',
      decisionDate: (map['decision_date'] as String?) ?? '',
      year: (map['year'] as int?) ?? 0,
      ponente: (map['ponente'] as String?) ?? 'Per Curiam',
      subject: (map['subject'] as String?) ?? LegalSubjects.constitutional,
      fullText: (map['full_text'] as String?) ?? '',
      digestSummary: (map['digest_summary'] as String?) ?? '',
      doctrines: (map['doctrines'] as String?) ?? '',
      goodLawStatus: GoodLawStatus.fromString(map['good_law_status'] as String?),
      sourceUrl: (map['source_url'] as String?) ?? '',
      syncedAt: map['synced_at'] is String
          ? DateTime.tryParse(map['synced_at'] as String)
          : null,
    );
  }
}

/// Ranked result emitted by the SQLite FTS5 + local vector hybrid search engine.
class CaseSearchResult {
  const CaseSearchResult({
    required this.legalCase,
    required this.relevanceScore,
    this.ftsScore = 0,
    this.semanticScore = 0,
    this.exactCitationMatch = false,
    this.snippet,
  });

  final LegalCase legalCase;
  final double relevanceScore;
  final double ftsScore;
  final double semanticScore;
  final bool exactCitationMatch;
  final String? snippet;
}

/// Single conversational exchange during a Socratic recitation drill.
class SocraticMessage {
  const SocraticMessage({
    required this.isProfessor,
    required this.content,
    required this.timestamp,
    this.stage,
  });

  final bool isProfessor;
  final String content;
  final DateTime timestamp;
  final String? stage;
}
