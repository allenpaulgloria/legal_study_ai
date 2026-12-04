/// Remote Philippine jurisprudence fetcher, multi-format parser, and offline
/// landmark archive.
///
/// Responsibility: Executes asynchronous HTTP requests against configurable
/// public legal endpoints, parses JSON, RSS/Atom XML, or LawPhil/SC E-Library
/// HTML responses into [LegalCase] records, and degrades gracefully to a
/// curated offline dataset when network requests fail or return no matches.
library;

import 'dart:convert';

import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import '../models/legal_case.dart';

/// Outcome returned when synchronizing decisions from a remote Philippine jurisprudence source or local fallback pack.
class SyncOutcome {
  const SyncOutcome({
    required this.cases,
    required this.fromRemote,
    required this.message,
  });

  final List<LegalCase> cases;
  final bool fromRemote;
  final String message;
}

/// Fetches and parses Philippine Supreme Court decisions from remote sources or
/// the bundled offline landmark archive.
///
/// Accepts an injectable [http.Client] to support deterministic unit testing
/// without hitting live network endpoints.
class ScDataService {
  ScDataService({http.Client? httpClient})
      : _httpClient = httpClient ?? http.Client();

  static const String defaultLawPhilEndpoint = 'https://lawphil.net/judjuris/';
  static const String defaultScElibraryEndpoint = 'https://elibrary.judiciary.gov.ph/';

  final http.Client _httpClient;

  /// Fetches decisions from the configured public endpoint (JSON API, RSS feed, or HTML decision page).
  /// Falls back gracefully to matching landmark cases when offline or when a remote HTML index yields no parsed decisions.
  Future<SyncOutcome> syncDecisions({
    required String endpointUrl,
    String query = '',
    String? subject,
    bool allowFallback = true,
  }) async {
    final trimmedUrl = endpointUrl.trim();
    final trimmedQuery = query.trim();

    if (trimmedUrl.isNotEmpty) {
      try {
        final targetUri = _buildTargetUri(trimmedUrl, trimmedQuery, subject);
        final response = await _httpClient
            .get(
              targetUri,
              headers: const {
                'Accept': 'application/json, application/rss+xml, text/html;q=0.9',
                'User-Agent': 'LegalStudyAI-PH/1.0 (Philippine Law Study Tool)',
              },
            )
            .timeout(const Duration(seconds: 12));

        if (response.statusCode >= 200 && response.statusCode < 300) {
          final parsed = parsePayload(
            response.body,
            contentType: response.headers['content-type'] ?? '',
            sourceUrl: targetUri.toString(),
            fallbackSubject: subject,
          );

          if (parsed.isNotEmpty) {
            return SyncOutcome(
              cases: parsed,
              fromRemote: true,
              message:
                  'Synced ${parsed.length} decision(s) from ${targetUri.host}.',
            );
          }
        }
      } catch (_) {
        // Handling offline mode or endpoint timeouts gracefully without crashing the study session.
      }
    }

    if (!allowFallback) {
      return const SyncOutcome(
        cases: [],
        fromRemote: false,
        message: 'No matching decisions returned by the configured endpoint.',
      );
    }

    final fallbackMatches = filterLandmarkCases(query: trimmedQuery, subject: subject);
    return SyncOutcome(
      cases: fallbackMatches,
      fromRemote: false,
      message: fallbackMatches.isEmpty
          ? 'Remote endpoint unavailable and no built-in landmark case matched "$trimmedQuery".'
          : 'Loaded ${fallbackMatches.length} landmark Philippine Supreme Court decision(s) from built-in offline archive.',
    );
  }

  /// Auto-detects JSON, RSS/Atom XML, or HTML jurisprudence payloads and parses them into [LegalCase] objects.
  List<LegalCase> parsePayload(
    String rawBody, {
    String contentType = '',
    String sourceUrl = '',
    String? fallbackSubject,
  }) {
    final trimmed = rawBody.trim();
    if (trimmed.isEmpty) return const [];

    final ct = contentType.toLowerCase();
    if (ct.contains('json') || trimmed.startsWith('{') || trimmed.startsWith('[')) {
      final jsonCases = parseJsonDecisions(trimmed, fallbackSubject: fallbackSubject);
      if (jsonCases.isNotEmpty) return jsonCases;
    }

    if (ct.contains('xml') ||
        ct.contains('rss') ||
        trimmed.contains('<rss') ||
        trimmed.contains('<feed')) {
      final rssCases = parseRssFeed(trimmed, fallbackSubject: fallbackSubject);
      if (rssCases.isNotEmpty) return rssCases;
    }

    final htmlCase = parseHtmlDecision(
      trimmed,
      sourceUrl: sourceUrl,
      fallbackSubject: fallbackSubject,
    );
    return htmlCase != null ? [htmlCase] : const [];
  }

  /// Parses structured JSON responses from custom public jurisprudence APIs.
  List<LegalCase> parseJsonDecisions(
    String jsonBody, {
    String? fallbackSubject,
  }) {
    try {
      final decoded = jsonDecode(jsonBody);
      final List<dynamic> items;
      if (decoded is List) {
        items = decoded;
      } else if (decoded is Map<String, dynamic>) {
        final nested = decoded['cases'] ?? decoded['results'] ?? decoded['data'];
        if (nested is List) {
          items = nested;
        } else if (decoded.containsKey('title') || decoded.containsKey('gr_number')) {
          items = [decoded];
        } else {
          return const [];
        }
      } else {
        return const [];
      }

      final parsed = <LegalCase>[];
      for (final raw in items) {
        if (raw is! Map<String, dynamic>) continue;
        final title = (raw['title'] ?? raw['case_title'] ?? '').toString().trim();
        final grNumber =
            (raw['gr_number'] ?? raw['grNumber'] ?? raw['docket'] ?? '')
                .toString()
                .trim();
        final fullText =
            (raw['full_text'] ?? raw['fullText'] ?? raw['body'] ?? raw['content'] ?? '')
                .toString()
                .trim();
        if (title.isEmpty && grNumber.isEmpty) continue;

        final decisionDate =
            (raw['decision_date'] ?? raw['date'] ?? 'Unknown Date').toString().trim();
        final year = _extractYear(
          raw['year']?.toString() ?? decisionDate,
        );
        final subject = (raw['subject'] as String?)?.trim().isNotEmpty == true
            ? (raw['subject'] as String).trim()
            : (fallbackSubject != null && fallbackSubject != LegalSubjects.all
                ? fallbackSubject
                : classifySubject('$title $fullText'));

        parsed.add(
          LegalCase(
            title: title.isEmpty ? grNumber : title,
            grNumber: grNumber.isEmpty ? 'Unnumbered Docket' : grNumber,
            decisionDate: decisionDate,
            year: year,
            ponente: (raw['ponente'] ?? 'Per Curiam').toString().trim(),
            subject: subject,
            fullText: fullText.isEmpty ? title : fullText,
            digestSummary: (raw['digest_summary'] ?? raw['digest'] ?? '').toString().trim(),
            doctrines: (raw['doctrines'] ?? '').toString().trim(),
            goodLawStatus: GoodLawStatus.fromString(
              (raw['good_law_status'] ?? raw['status'])?.toString(),
            ),
            sourceUrl: (raw['source_url'] ?? raw['url'] ?? '').toString().trim(),
            syncedAt: DateTime.now(),
          ),
        );
      }
      return parsed;
    } catch (_) {
      return const [];
    }
  }

  /// Parses RSS/Atom feeds publishing Supreme Court decisions.
  List<LegalCase> parseRssFeed(
    String xmlBody, {
    String? fallbackSubject,
  }) {
    final doc = html_parser.parse(xmlBody);
    final entries = [
      ...doc.querySelectorAll('item'),
      ...doc.querySelectorAll('entry'),
    ];
    final results = <LegalCase>[];

    for (final entry in entries) {
      final rawTitle = entry.querySelector('title')?.text.trim() ?? '';
      final rawDesc = entry.querySelector('description')?.text.trim() ??
          entry.querySelector('summary')?.text.trim() ??
          entry.querySelector('content')?.text.trim() ??
          '';
      final rawDate = entry.querySelector('pubdate')?.text.trim() ??
          entry.querySelector('published')?.text.trim() ??
          entry.querySelector('updated')?.text.trim() ??
          '';
      final rawLink = entry.querySelector('link')?.text.trim() ??
          entry.querySelector('link')?.attributes['href'] ??
          '';

      if (rawTitle.isEmpty && rawDesc.isEmpty) continue;
      final combined = '$rawTitle\n$rawDesc';
      final grNumber = extractGrNumber(combined) ?? 'SC Feed Entry';
      final cleanedDesc = html_parser.parseFragment(rawDesc).text?.trim() ?? rawDesc;

      results.add(
        LegalCase(
          title: rawTitle.isEmpty ? grNumber : rawTitle,
          grNumber: grNumber,
          decisionDate: rawDate.isEmpty ? 'Recent Decision' : rawDate,
          year: _extractYear('$rawDate $combined'),
          ponente: extractPonente(cleanedDesc) ?? 'Supreme Court En Banc',
          subject: (fallbackSubject != null && fallbackSubject != LegalSubjects.all)
              ? fallbackSubject
              : classifySubject(combined),
          fullText: cleanedDesc.isEmpty ? rawTitle : cleanedDesc,
          sourceUrl: rawLink,
          syncedAt: DateTime.now(),
        ),
      );
    }

    return results;
  }

  /// Parses HTML pages structured like LawPhil or the Supreme Court E-Library into a structured [LegalCase].
  LegalCase? parseHtmlDecision(
    String htmlBody, {
    String sourceUrl = '',
    String? fallbackSubject,
  }) {
    final doc = html_parser.parse(htmlBody);

    // Stripping non-content nodes before reading decision paragraphs.
    for (final junk in doc.querySelectorAll('script, style, nav, footer, noscript')) {
      junk.remove();
    }

    final rawText = (doc.body?.text ?? doc.documentElement?.text ?? '')
        .replaceAll('\r\n', '\n')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();

    if (rawText.length < 40) return null;

    final grNumber = extractGrNumber(rawText);
    if (grNumber == null) return null;

    final pageTitle = doc.querySelector('title')?.text.trim() ?? '';
    final headingTitle = doc.querySelector('h1, h2, h3')?.text.trim() ?? '';
    final title = _extractCaseTitle(rawText, pageTitle: pageTitle, heading: headingTitle);
    final decisionDate = extractDecisionDate(rawText) ?? 'Date Not Specified';
    final year = _extractYear(decisionDate);
    final ponente = extractPonente(rawText) ?? 'Per Curiam';

    final paragraphs = doc
        .querySelectorAll('p')
        .map((p) => p.text.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((p) => p.length > 20)
        .toList();
    final fullText = paragraphs.length >= 2 ? paragraphs.join('\n\n') : rawText;

    final subject = (fallbackSubject != null && fallbackSubject != LegalSubjects.all)
        ? fallbackSubject
        : classifySubject('$title\n$fullText');

    return LegalCase(
      title: title,
      grNumber: grNumber,
      decisionDate: decisionDate,
      year: year,
      ponente: ponente,
      subject: subject,
      fullText: fullText,
      sourceUrl: sourceUrl,
      syncedAt: DateTime.now(),
    );
  }

  static String? extractGrNumber(String text) {
    final match = RegExp(
      r'(?:G\.?\s*R\.?\s*Nos?\.?|A\.?\s*M\.?\s*No\.?)\s*(?:L-)?\d+(?:-\d+)?',
      caseSensitive: false,
    ).firstMatch(text);
    if (match == null) return null;
    return match.group(0)!.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String? extractDecisionDate(String text) {
    final match = RegExp(
      r'(January|February|March|April|May|June|July|August|September|October|November|December)\s+\d{1,2},\s+\d{4}',
      caseSensitive: false,
    ).firstMatch(text);
    return match?.group(0)?.trim();
  }

  static String? extractPonente(String text) {
    final explicit = RegExp(
      r'([A-Z][A-Z\-\s\.]{2,30}),\s*(?:C\.?\s*J\.?|J\.?)\s*:',
    ).firstMatch(text);
    if (explicit != null) {
      final rawName = explicit.group(1)!.trim();
      return '${_toTitleCase(rawName)}, J.';
    }
    final labelled = RegExp(
      r'Ponente\s*:\s*([^\n]+)',
      caseSensitive: false,
    ).firstMatch(text);
    return labelled?.group(1)?.trim();
  }

  static String classifySubject(String text) {
    final lower = text.toLowerCase();
    if (lower.contains('article 36') ||
        lower.contains('family code') ||
        lower.contains('civil code') ||
        lower.contains('psychological incapacity') ||
        lower.contains('regalian') ||
        lower.contains('acquisitive prescription')) {
      return LegalSubjects.civil;
    }
    if (lower.contains('revised penal code') ||
        lower.contains('parricide') ||
        lower.contains('homicide') ||
        lower.contains('battered woman') ||
        lower.contains('article 308') ||
        lower.contains('theft') ||
        lower.contains('self-defense')) {
      return LegalSubjects.criminal;
    }
    if (lower.contains('estoppel by laches') ||
        lower.contains('rules of court') ||
        lower.contains('rule 65') ||
        lower.contains('lack of jurisdiction') ||
        lower.contains('res judicata') ||
        lower.contains('certiorari')) {
      return LegalSubjects.remedial;
    }
    return LegalSubjects.constitutional;
  }

  Uri _buildTargetUri(String baseUrl, String query, String? subject) {
    final parsed = Uri.parse(baseUrl);
    if (query.isEmpty && (subject == null || subject == LegalSubjects.all)) {
      return parsed;
    }
    final qp = Map<String, String>.from(parsed.queryParameters);
    if (query.isNotEmpty) qp['q'] = query;
    if (subject != null && subject != LegalSubjects.all) qp['subject'] = subject;
    return parsed.replace(queryParameters: qp);
  }

  static String _extractCaseTitle(
    String rawText, {
    required String pageTitle,
    required String heading,
  }) {
    final versusMatch = RegExp(
      r'([A-Z][^\n]{2,80}\s+(?:v\.|vs\.|versus)\s+[^\n]{2,80})',
      caseSensitive: false,
    ).firstMatch(rawText);
    if (versusMatch != null) {
      return versusMatch.group(1)!.replaceAll(RegExp(r'\s+'), ' ').trim();
    }
    if (heading.isNotEmpty && heading.length < 140) return heading;
    if (pageTitle.isNotEmpty) return pageTitle;
    return 'Supreme Court Decision';
  }

  static int _extractYear(String source) {
    final match = RegExp(r'(19\d{2}|20\d{2})').firstMatch(source);
    return match != null ? int.parse(match.group(1)!) : DateTime.now().year;
  }

  static String _toTitleCase(String input) {
    return input
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
        .join(' ');
  }

  /// Filters the built-in landmark Philippine Supreme Court archive by keyword, G.R. number, or subject.
  List<LegalCase> filterLandmarkCases({String query = '', String? subject}) {
    final all = getLandmarkFallbackCases();
    final q = query.trim().toLowerCase();
    final normalizedQ = q.replaceAll(RegExp(r'[^a-z0-9]'), '');

    return all.where((c) {
      if (subject != null && subject != LegalSubjects.all && c.subject != subject) {
        return false;
      }
      if (q.isEmpty) return true;
      return c.title.toLowerCase().contains(q) ||
          c.grNumber.toLowerCase().contains(q) ||
          (normalizedQ.isNotEmpty && c.normalizedGrNumber.contains(normalizedQ)) ||
          c.doctrines.toLowerCase().contains(q) ||
          c.fullText.toLowerCase().contains(q);
    }).toList();
  }

  /// Provides an authentic, legally grounded starter pack of landmark Philippine Supreme Court decisions
  /// so offline hybrid search, citation highlighting, AI digests, ALAC analysis, and Socratic recitation work immediately.
  List<LegalCase> getLandmarkFallbackCases() {
    final now = DateTime.now();
    return [
      LegalCase(
        title: 'Oposa v. Factoran, Jr.',
        grNumber: 'G.R. No. 101083',
        decisionDate: 'July 30, 1993',
        year: 1993,
        ponente: 'Davide, Jr., J.',
        subject: LegalSubjects.constitutional,
        goodLawStatus: GoodLawStatus.goodLaw,
        sourceUrl: 'https://lawphil.net/judjuris/juri1993/jul1993/gr_101083_1993.html',
        doctrines:
            'Intergenerational Responsibility; Locus Standi of Minors; Right to a Balanced and Healthful Ecology under Section 16, Article II of the 1987 Constitution is self-executing; Timber License Agreements (TLAs) are mere privileges, not contracts protected by the Non-Impairment Clause.',
        fullText: '''
G.R. No. 101083 | July 30, 1993 | En Banc
JUAN ANTONIO, ANNA ROSARIO and JOSE ALFONSO, all surnamed OPOSA, minors, represented by their parents, petitioners, vs. THE HONORABLE FULGENCIO S. FACTORAN, JR., in his capacity as the Secretary of the Department of Environment and Natural Resources, respondent.

DAVIDE, JR., J.:

FACTS AND PROCEDURAL POSTURE:
Petitioners, all minors duly represented by their parents together with the Philippine Ecological Network, Inc., filed a taxpayers' class suit before the Regional Trial Court of Makati seeking to compel the Secretary of the DENR to cancel all existing Timber License Agreements (TLAs) in the country and to cease and desist from receiving, accepting, processing, renewing, or approving new TLAs. Petitioners asserted that they represent their generation as well as generations yet unborn, alleging that continued deforestation causes ecological tragedy, floods, droughts, and loss of biodiversity.

The trial court dismissed the complaint on the ground that it failed to state a valid cause of action, involved a political question beyond judicial review, and that cancelling TLAs would impair the obligation of contracts under Section 10, Article III of the 1987 Constitution.

ISSUES:
1. Whether petitioner minors have locus standi to file a class suit for themselves and on behalf of generations yet unborn.
2. Whether Section 16, Article II of the 1987 Constitution confers an enforceable legal right to a balanced and healthful ecology.
3. Whether the cancellation of TLAs violates the constitutional Non-Impairment Clause.

RULING:
The Supreme Court granted the petition and set aside the dismissal order.

First, on locus standi and intergenerational responsibility: Petitioners' personality to sue in behalf of the succeeding generations can only be based on the concept of intergenerational responsibility insofar as the right to a balanced and healthful ecology is concerned. Every generation has a responsibility to the next to preserve that rhythm and harmony for the full enjoyment of a balanced and healthful ecology.

Second, while the right to a balanced and healthful ecology is found under the Declaration of Principles and State Policies (Section 16, Article II) rather than the Bill of Rights, it does not follow that it is less important than any of the civil and political rights enumerated in Article III. Such a right belongs to a different category of rights altogether, for it concerns nothing less than self-preservation and self-perpetuation—rights assumed to exist from the inception of humankind. Correlative to this right is the duty to refrain from impairing the environment.

Third, the controversy is justiciable and not a political question. Under Section 1, Article VIII of the 1987 Constitution, judicial power includes the duty of the courts of justice to determine whether or not there has been a grave abuse of discretion amounting to lack or excess of jurisdiction on the part of any branch or instrumentality of the Government.

Fourth, all Timber License Agreements are not contracts within the purview of the Non-Impairment Clause; a TLA is merely a license or privilege granted by the State under the police power and may be validly revoked or rescinded whenever dictated by national interest and public welfare.
''',
        syncedAt: now,
      ),
      LegalCase(
        title: 'Tan-Andal v. Andal',
        grNumber: 'G.R. No. 196359',
        decisionDate: 'May 11, 2021',
        year: 2021,
        ponente: 'Leonen, J.',
        subject: LegalSubjects.civil,
        goodLawStatus: GoodLawStatus.goodLaw,
        sourceUrl: 'https://elibrary.judiciary.gov.ph/thebookshelf/showdocs/1/67375',
        doctrines:
            'Psychological Incapacity under Article 36 of the Family Code is a legal concept, not a medical one; Clear and Convincing Evidence standard; Juridical Antecedence, Gravity, and Legal Incurability; Abandonment of strict Molina medical root-cause requirement.',
        fullText: '''
G.R. No. 196359 | May 11, 2021 | En Banc
ROSANNA L. TAN-ANDAL, petitioner, vs. MARIO VICTOR M. ANDAL, respondent.

LEONEN, J.:

FACTS:
Rosanna Tan-Andal and Mario Victor Andal married in December 1995 and had a daughter, Ma. Samantha. Prior to and throughout their marriage, Mario exhibited chronic substance abuse, severe emotional immaturity, financial irresponsibility, paranoia, and repeated failure to hold employment or care for his child—even locking himself inside a room while smoking marijuana with his infant daughter present. After leaving the conjugal home in 2000, Rosanna petitioned the Regional Trial Court for declaration of nullity of marriage under Article 36 of the Family Code on the ground of Mario's psychological incapacity.

The RTC declared the marriage void ab initio based on testimonial evidence and the evaluation of psychiatrist Dr. Valentina del Fonso Garcia. However, the Court of Appeals reversed, holding that the psychiatrist did not personally examine Mario and thus failed to satisfy the strict guidelines set in Republic v. Molina (G.R. No. 108763).

ISSUE:
Whether psychological incapacity under Article 36 of the Family Code requires a clinical medical diagnosis and personal psychiatric examination of the respondent spouse, and what evidentiary standard governs nullity petitions.

RULING:
The Supreme Court En Banc reversed the Court of Appeals and declared the marriage void ab initio, emphatically clarifying and modifying the Molina guidelines.

First, the Court held that psychological incapacity is neither a mental incapacity nor a personality disorder that must be proven through expert opinion. It is a legal concept, not a medical concept. Ordinary witnesses who have been present in the life of the spouses before the latter contracted marriage may testify on behaviors that they have consistently observed from the supposedly incapacitated spouse.

Second, the plaintiff-spouse must prove the case by clear and convincing evidence—more than preponderance of evidence but less than proof beyond reasonable doubt—because of the constitutional presumption in favor of the validity of marriage.

Third, the Court redefined the three hallmarks of psychological incapacity:
1. Gravity: The incapacity must be caused by a genuinely serious psychic cause, not mere mild characterological peculiarities, mood changes, or occasional emotional outbursts.
2. Juridical Antecedence: The enduring aspects of a person's personality structure must exist prior to or at the time of the celebration of the marriage, even if manifested only after the wedding.
3. Incurability: Incurability must be understood in the legal sense, not the medical sense—meaning the incapacity is so enduring and persistent with respect to a specific partner that the inevitable result is the irreparable breakdown of the marriage.

Fourth, the Molina requirement requiring the Solicitor General to issue a certification stating reasons for agreement or opposition is dispensed with, as the Family Code and A.M. No. 02-11-10-SC already govern the State's participation.
''',
        syncedAt: now,
      ),
      LegalCase(
        title: 'Republic v. Court of Appeals and Molina',
        grNumber: 'G.R. No. 108763',
        decisionDate: 'February 13, 1997',
        year: 1997,
        ponente: 'Panganiban, J.',
        subject: LegalSubjects.civil,
        goodLawStatus: GoodLawStatus.modified,
        sourceUrl: 'https://lawphil.net/judjuris/juri1997/feb1997/gr_108763_1997.html',
        doctrines:
            'Historical Molina Guidelines for Article 36 Psychological Incapacity; Presumption of Validity of Marriage (semper praesumitur pro matrimonio); NOTE: Substantially modified by Tan-Andal v. Andal (G.R. No. 196359, May 11, 2021).',
        fullText: '''
G.R. No. 108763 | February 13, 1997 | En Banc
REPUBLIC OF THE PHILIPPINES, petitioner, vs. COURT OF APPEALS and RORIDEL OLAVIANO MOLINA, respondents.

PANGANIBAN, J.:

CITATOR NOTE: Modified by Tan-Andal v. Andal (G.R. No. 196359, May 11, 2021), which clarified that psychological incapacity is a legal rather than medical concept and eliminated the mandatory clinical root-cause and OSG certification requirements.

FACTS:
Roridel Olaviano married Reynaldo Molina in 1985. After a year, Reynaldo showed signs of immaturity and irresponsibility—spending more time with friends, depending on his parents for aid, and losing his job. Following bitter quarrels, Reynaldo left the family home and abandoned Roridel and their child. Roridel filed a petition for declaration of nullity of marriage under Article 36 of the Family Code. Both the RTC and the Court of Appeals declared the marriage void. The Republic appealed via the Solicitor General.

ISSUE:
Whether irreconcilable differences, conflicting personalities, and emotional immaturity suffice to establish psychological incapacity under Article 36 of the Family Code.

RULING:
The Supreme Court reversed the lower courts and upheld the validity of the marriage, applying the maxim semper praesumitur pro matrimonio (any doubt should be resolved in favor of the existence and continuation of the marriage).

The Court ruled that mere showing of irreconcilable differences and conflicting personalities in no wise constitutes psychological incapacity. It is not enough to prove that the parties failed to meet their responsibilities and duties as married persons; it is essential that they must be shown to be incapable of doing so due to some psychological, not physical, illness.

In this decision, the Court originally promulgated the eight Molina guidelines requiring: (1) burden of proof on plaintiff; (2) root cause medically or clinically identified and alleged in the complaint; (3) incapacity existing at the time of celebration; (4) permanent or incurable incapacity; (5) gravity sufficient to disable performance of essential marital obligations under Articles 68-71 and 220-225 of the Family Code; (6) non-compliance with essential marital obligations; (7) persuasive weight to National Appellate Matrimonial Tribunal interpretations; and (8) OSG certification. Subsequent jurisprudence in Tan-Andal v. Andal (G.R. No. 196359) later refined and softened these rigid clinical requirements.
''',
        syncedAt: now,
      ),
      LegalCase(
        title: 'Chi Ming Tsoi v. Court of Appeals',
        grNumber: 'G.R. No. 119190',
        decisionDate: 'January 16, 1997',
        year: 1997,
        ponente: 'Torres, Jr., J.',
        subject: LegalSubjects.civil,
        goodLawStatus: GoodLawStatus.goodLaw,
        sourceUrl: 'https://lawphil.net/judjuris/juri1997/jan1997/gr_119190_1997.html',
        doctrines:
            'Senseless and protracted refusal to consummate marriage through sexual intercourse constitutes psychological incapacity under Article 36 of the Family Code; Procreation and mutual love are essential marital obligations.',
        fullText: '''
G.R. No. 119190 | January 16, 1997 | Second Division
CHI MING TSOI, petitioner, vs. COURT OF APPEALS and GINA LAO-TSOI, respondents.

TORRES, JR., J.:

FACTS:
On May 22, 1988, Gina Lao married Chi Ming Tsoi at the Manila Cathedral. Contrary to Gina's expectations, from their wedding night until their separation on March 15, 1989—nearly ten months of sleeping in the same bed—there was never any sexual intercourse between them. Every time Gina attempted physical intimacy, Chi Ming Tsoi would turn away and go to sleep. Medical examination revealed that Gina remained a virgin while Chi Ming Tsoi had no physical impotency. Gina filed an action for declaration of nullity of marriage under Article 36 of the Family Code. Chi Ming Tsoi opposed, claiming it was Gina who avoided him and insisting he loved his wife.

ISSUE:
Whether a spouse's persistent, unjustified, and senseless refusal to have sexual intercourse with the other spouse throughout ten months of cohabitation constitutes psychological incapacity under Article 36 of the Family Code.

RULING:
The Supreme Court affirmed the nullity of the marriage.

One of the essential marital obligations under the Family Code is to procreate children based on the universal principle that procreation of children through sexual cooperation is the basic end of marriage. Constant non-fulfillment of this obligation will finally destroy the integrity or wholeness of the marriage.

While the law provides that the husband and the wife are obliged to live together, observe mutual love, respect and fidelity (Article 68, Family Code), the senseless and protracted refusal of one of the parties to fulfill the basic marital obligation of sexual intimacy is equivalent to psychological incapacity. An abnormal reluctance or unwillingness to consummate the marriage is indicative of a serious personality disorder that renders the spouse truly incognitive of the basic marital covenants.
''',
        syncedAt: now,
      ),
      LegalCase(
        title: 'People v. Genosa',
        grNumber: 'G.R. No. 135981',
        decisionDate: 'January 15, 2004',
        year: 2004,
        ponente: 'Panganiban, J.',
        subject: LegalSubjects.criminal,
        goodLawStatus: GoodLawStatus.goodLaw,
        sourceUrl: 'https://lawphil.net/judjuris/juri2004/jan2004/gr_135981_2004.html',
        doctrines:
            'Battered Woman Syndrome (BWS) recognized in Philippine jurisprudence; Cycle of Violence (Tension-Building, Acute Battering Incident, Tranquil Loving Phase); Self-Defense under Article 11(1) of the Revised Penal Code still requires imminent unlawful aggression; Mitigating circumstances under Article 13(9) and (10); Later codified in R.A. No. 9262 (Anti-VAWC Act).',
        fullText: '''
G.R. No. 135981 | January 15, 2004 | En Banc
PEOPLE OF THE PHILIPPINES, appellee, vs. MARIVIC GENOSA, appellant.

PANGANIBAN, J.:

FACTS:
Marivic Genosa was charged with parricide under Article 246 of the Revised Penal Code for killing her husband, Ben Genosa, while he was asleep in their home in Isabel, Leyte. Evidence showed that Ben had subjected Marivic to years of severe physical, verbal, and psychological abuse, even while she was eight months pregnant. On the night of the incident, Ben arrived home drunk, dragged Marivic, and threatened her with a bolo and a gun before falling asleep. Fearing for her life and her unborn child, Marivic struck Ben with a lead pipe and shot him with his own gun while he lay asleep.

The trial court convicted her of parricide and sentenced her to death. On automatic review, the defense invoked the Battered Woman Syndrome (BWS) as a justifying circumstance of self-defense.

ISSUES:
1. Whether Battered Woman Syndrome can be appreciated as complete self-defense under Article 11(1) of the Revised Penal Code in the absence of actual or imminent unlawful aggression at the exact moment of the killing.
2. What scientific phases characterize Battered Woman Syndrome, and what mitigating circumstances apply.

RULING:
The Supreme Court affirmed the conviction for parricide because unlawful aggression had already ceased when Ben fell asleep, but reduced the penalty drastically by appreciating two mitigating circumstances.

First, the Court formally recognized Battered Woman Syndrome in Philippine jurisprudence, defining a battered woman as one who is repeatedly subjected to forceful physical or psychological behavior by a man in order to coerce her to do something he wants her to do without concern for her rights. To be classified as a battered woman, the couple must go through the battering cycle at least twice. The Cycle of Violence consists of three distinct phases: (1) the Tension-Building Phase; (2) the Acute Battering Incident; and (3) the Tranquil, Loving (or Nonviolent) Phase.

Second, under Article 11(1) of the Revised Penal Code, unlawful aggression is the indispensable sine qua non of self-defense. Because Ben was already asleep and posed no actual or imminent physical threat at the precise moment Marivic killed him, complete self-defense could not be sustained under the law then in force (note: Congress subsequently enacted Section 26 of R.A. No. 9262, explicitly making scientifically proven BWS a valid defense notwithstanding the absence of any element of self-defense).

Third, the severe psychological paralysis caused by chronic battering diminished Marivic's willpower without completely depriving her of consciousness of her acts, warranting the mitigating circumstances analogous to illness diminishing exercise of willpower (Article 13(9)) and passion or obfuscation (Article 13(6) and (10)).
''',
        syncedAt: now,
      ),
      LegalCase(
        title: 'Valenzuela v. People',
        grNumber: 'G.R. No. 160188',
        decisionDate: 'June 21, 2007',
        year: 2007,
        ponente: 'Tinga, J.',
        subject: LegalSubjects.criminal,
        goodLawStatus: GoodLawStatus.goodLaw,
        sourceUrl: 'https://lawphil.net/judjuris/juri2007/jun2007/gr_160188_2007.html',
        doctrines:
            'There is NO crime of Frustrated Theft under Article 308 in relation to Article 6 of the Revised Penal Code; Theft is consummated the moment the offender gains unlawful taking (apoderamiento) with intent to gain, regardless of ability to freely dispose of the property; Overturned People v. Dino and People v. Flores.',
        fullText: '''
G.R. No. 160188 | June 21, 2007 | En Banc
ARISTOTEL VALENZUELA y NATIVIDAD, petitioner, vs. PEOPLE OF THE PHILIPPINES and HON. COURT OF APPEALS NINETEENTH DIVISION, respondents.

TINGA, J.:

FACTS:
Security guard Lorenzo Lago caught Aristotel Valenzuela and Jovy Calderon wheeling a pushcart loaded with cases of Tide detergent from the Super Sale Club supermarket in Quezon City into the open parking area without paying for them. Valenzuela had already loaded the boxes into a waiting taxi before Lago apprehended him inside the parking lot premises. The RTC convicted Valenzuela of consummated theft under Article 308 of the Revised Penal Code. On appeal, Valenzuela argued that because he was intercepted before leaving the supermarket premises and never had the opportunity to freely dispose of the stolen goods, he could only be convicted of frustrated theft under People v. Dino.

ISSUE:
Whether the crime of theft under the Revised Penal Code admits of a frustrated stage, or whether unlawful taking immediately consummates the felony.

RULING:
The Supreme Court En Banc affirmed Valenzuela's conviction for consummated theft and categorically declared that under the Revised Penal Code, there is no crime of frustrated theft.

Under Article 308 of the Revised Penal Code, the elements of theft are: (1) taking of personal property; (2) the property belongs to another; (3) the taking was done with intent to gain (animus lucrandi); (4) the taking was without the consent of the owner; and (5) the taking was accomplished without violence against or intimidation of persons nor force upon things.

Under Article 6 of the Revised Penal Code, a felony is consummated when all the elements necessary for its execution and accomplishment are present. Unlawful taking (apoderamiento) is deemed complete from the moment the offender gains possession of the thing, even if he has no opportunity to dispose of the same. The ability of the offender to freely dispose of the property stolen is NOT an element of theft under Article 308.

Consequently, theft can only be either attempted or consummated. Once unlawful taking is achieved, all acts of execution have produced the felony of theft as a consequence. Applying the rule of nulla poena sine lege and strict textual fidelity to the Revised Penal Code, the Court abandoned the frustrated theft rulings in People v. Dino and People v. Flores.
''',
        syncedAt: now,
      ),
      LegalCase(
        title: 'People v. Marti',
        grNumber: 'G.R. No. 81561',
        decisionDate: 'January 18, 1991',
        year: 1991,
        ponente: 'Bidin, J.',
        subject: LegalSubjects.constitutional,
        goodLawStatus: GoodLawStatus.goodLaw,
        sourceUrl: 'https://lawphil.net/judjuris/juri1991/jan1991/gr_81561_1991.html',
        doctrines:
            'The Bill of Rights (Section 2 and Section 3(2), Article III of the 1987 Constitution) governs the relationship between the individual and the State; Constitutional protection against unreasonable searches and seizures does NOT apply to searches conducted solely by private individuals without government participation.',
        fullText: '''
G.R. No. 81561 | January 18, 1991 | Third Division
PEOPLE OF THE PHILIPPINES, plaintiff-appellee, vs. ANDRE MARTI, accused-appellant.

BIDIN, J.:

FACTS:
Andre Marti and his common-law wife brought four gift-wrapped packages to Manila Packing and Export Forwarders, a private courier firm in Ermita, Manila, for shipment to Zurich, Switzerland. Following standard operating procedure for international shipments, the proprietor, Job Reyes, opened the boxes for final inspection before sealing them. Reyes noticed a peculiar odor emanating from cellophane wrappers inside dried gloves and took a sample to the NBI. NBI agents went to Reyes' office, where Reyes opened the boxes in their presence, revealing dried marijuana leaves weighing over two kilograms. Marti was arrested and convicted of violating the Dangerous Drugs Act.

On appeal, Marti contended that the marijuana was inadmissible under the exclusionary rule (Section 3(2), Article III of the 1987 Constitution) as the fruit of an unlawful warrantless search.

ISSUE:
Whether evidence obtained through a search conducted by a private individual without the intervention or instigation of state agents is inadmissible under the constitutional protection against unreasonable searches and seizures.

RULING:
The Supreme Court affirmed the conviction and ruled the seized marijuana admissible in evidence.

The constitutional proscription against unlawful searches and seizures under Section 2, Article III applies exclusively as a restraint directed against the government and its agencies tasked with law enforcement. It cannot be extended to acts committed by private individuals so as to bring them within the ambit of alleged unlawful intrusion by the government.

In the absence of governmental interference, the liberties guaranteed by the Constitution cannot be invoked against the State. Because Job Reyes acted strictly on his own initiative as a private courier proprietor following standard business protocol, and NBI agents merely observed what Reyes had already discovered and voluntarily presented, there was no state-sponsored search violating the Bill of Rights.
''',
        syncedAt: now,
      ),
      LegalCase(
        title: 'Tijam v. Sibonghanoy',
        grNumber: 'G.R. No. L-21450',
        decisionDate: 'April 15, 1968',
        year: 1968,
        ponente: 'Dizon, J.',
        subject: LegalSubjects.remedial,
        goodLawStatus: GoodLawStatus.goodLaw,
        sourceUrl: 'https://lawphil.net/judjuris/juri1968/apr1968/gr_l-21450_1968.html',
        doctrines:
            'Exception to the general rule that lack of jurisdiction over the subject matter may be raised at any stage; Estoppel by Laches bars a party from attacking a court\'s jurisdiction after actively participating in the proceedings for 15 years and raising the objection only after receiving an adverse judgment.',
        fullText: '''
G.R. No. L-21450 | April 15, 1968 | En Banc
SERAFIN TIJAM, ET AL., plaintiffs-appellees, vs. MAGDALENO SIBONGHANOY alias GAVINO SIBONGHANOY and LUCIA BAGUIO, defendants; MANILA SURETY AND FIDELITY CO., INC. (CEBU BRANCH), bonding company and defendant-appellant.

DIZON, J.:

FACTS:
In July 1948, spouses Serafin Tijam and Felicitas Tagalog sued spouses Sibonghanoy in the Court of First Instance (CFI) of Cebu to recover Php 1,908.00 plus legal interest. One month earlier, the Judiciary Act of 1948 (R.A. No. 296) had taken effect, placing original exclusive jurisdiction over civil claims not exceeding Php 2,000.00 in the inferior municipal courts rather than the CFI. Nevertheless, defendants and their bonding company, Manila Surety and Fidelity Co., Inc., never questioned the CFI's jurisdiction.

Manila Surety filed pleadings, sought extensions, appealed an adverse order of execution to the Court of Appeals, and litigated actively on the merits. Only in 1963—nearly fifteen (15) years after the action commenced and after the Court of Appeals affirmed judgment against it—did Manila Surety file a motion to dismiss alleging for the first time that the CFI lacked subject-matter jurisdiction.

ISSUE:
Whether a party is barred by estoppel by laches from assailing lack of jurisdiction over the subject matter after actively participating in proceedings for fifteen years and raising the issue only upon receiving an adverse ruling.

RULING:
The Supreme Court denied the motion to dismiss and affirmed judgment against Manila Surety.

While the general rule in Remedial Law is that jurisdiction over the subject matter is conferred by law and cannot be acquired by agreement or waiver—and thus lack thereof may be raised at any stage of the proceedings, even for the first time on appeal—this case calls for the equitable exception of estoppel by laches.

Laches, in a general sense, is failure or neglect, for an unreasonable and unexplained length of time, to do that which, by exercising due diligence, could or should have been done earlier. A party cannot invoke the jurisdiction of a court to secure affirmative relief against his opponent and, after obtaining or failing to obtain such relief, repudiate or question that same jurisdiction. It is neither fair nor consonant with public policy to allow a party to gamble on a favorable judgment and cry lack of jurisdiction only when it loses after fifteen years of litigation.
''',
        syncedAt: now,
      ),
      LegalCase(
        title: 'Belgica v. Ochoa, Jr.',
        grNumber: 'G.R. No. 208566',
        decisionDate: 'November 19, 2013',
        year: 2013,
        ponente: 'Perlas-Bernabe, J.',
        subject: LegalSubjects.constitutional,
        goodLawStatus: GoodLawStatus.goodLaw,
        sourceUrl: 'https://lawphil.net/judjuris/juri2013/nov2013/gr_208566_2013.html',
        doctrines:
            '2013 Priority Development Assistance Fund (PDAF / Pork Barrel System) declared unconstitutional; Violates Separation of Powers (post-enactment legislative intervention in budget execution), Non-Delegability of Legislative Power, and Presidential Line-Item Veto Power; Res judicata and stare decisis do not perpetuate unconstitutional doctrines.',
        fullText: '''
G.R. No. 208566 | November 19, 2013 | En Banc
GRECO ANTONIOUS BEDA B. BELGICA, JOSE M. VILLEGAS, JR., JOSE L. GONZALEZ, REUBEN M. ABANTE, and QUINTIN PAREDES SAN DIEGO, petitioners, vs. HONORABLE EXECUTIVE SECRETARY PAQUITO N. OCHOA, JR., ET AL., respondents.

PERLAS-BERNABE, J.:

FACTS:
Following the Napoles pork barrel controversy and Commission on Audit special reports exposing massive irregularities in the use of congressional discretionary funds, petitioners filed petitions for certiorari and prohibition under Rule 65 assailing the constitutionality of the 2013 Priority Development Assistance Fund (PDAF) Article in the General Appropriations Act and related presidential pork barrel provisions (Malampaya Funds and Presidential Social Fund).

Under the PDAF system, individual legislators were allocated lump-sum amounts and empowered to identify projects, modify allocations, and intervene in fund releases even after the General Appropriations Act had been enacted into law. Respondents invoked res judicata and stare decisis, citing earlier cases (Philconsa v. Enriquez and LAMP v. Secretary of Budget) that had upheld earlier pork barrel mechanisms.

ISSUES:
1. Whether the 2013 PDAF Article violates the constitutional principles of separation of powers, non-delegability of legislative power, and checks and balances.
2. Whether prior decisions bar judicial re-examination under stare decisis.

RULING:
The Supreme Court En Banc declared the 2013 PDAF Article and all similar informal pork barrel practices unconstitutional.

First, on Separation of Powers: The power of appropriation belongs to Congress, while the power of budget execution belongs exclusively to the Executive. Any post-enactment measure allowing individual legislators to intervene in project identification, fund release, or realignment encroaches upon executive execution and violates the principle of separation of powers.

Second, on Non-Delegability of Legislative Power: The power to appropriate must be exercised by Congress as a collegial body, not delegated to individual legislators who unilaterally determine how public funds are spent after enactment.

Third, on Checks and Balances: Lump-sum appropriations deprived the President of his constitutional power of item veto under Section 27(2), Article VI of the 1987 Constitution, because there were no specific discernible line items to veto at the time of enactment.

Fourth, stare decisis is not an inexorable command; the Court is duty-bound to abandon prior precedents when grave constitutional infirmities and supervening realities demonstrate that a system subverts accountability and separation of powers.
''',
        syncedAt: now,
      ),
      LegalCase(
        title: 'Marcos v. Manglapus',
        grNumber: 'G.R. No. 88211',
        decisionDate: 'September 15, 1989',
        year: 1989,
        ponente: 'Cortes, J.',
        subject: LegalSubjects.constitutional,
        goodLawStatus: GoodLawStatus.goodLaw,
        sourceUrl: 'https://lawphil.net/judjuris/juri1989/sep1989/gr_88211_1989.html',
        doctrines:
            'Residual Unenumerated Powers of the President under Article VII of the 1987 Constitution; Right to Return to One\'s Country is distinct from the Constitutional Right to Travel under Section 6, Article III; Salus populi est suprema lex.',
        fullText: '''
G.R. No. 88211 | September 15, 1989 | En Banc
FERDINAND E. MARCOS, IMELDA R. MARCOS, FERDINAND R. MARCOS, JR., IRENE M. ARANETA, IMEE M. MANOTOC, TOMAS MANOTOC, GREGORIO ARANETA, PACIFICO E. MARCOS, NICANOR YÑIGUEZ and PHILIPPINE CONSTITUTION ASSOCIATION (PHILCONSA), petitioners, vs. HONORABLE RAUL MANGLAPUS, in his capacity as Secretary of Foreign Affairs, ET AL., respondents.

CORTES, J.:

FACTS:
Deposed President Ferdinand E. Marcos and his family, living in exile in Honolulu, Hawaii after the 1986 EDSA Revolution, sought to return to the Philippines as Marcos' health deteriorated. President Corazon C. Aquino barred their return, citing grave threats to national stability, nascent democratic institutions, economic recovery, and ongoing coup attempts. Petitioners filed a petition for mandamus and prohibition invoking the constitutional right to travel under Section 6, Article III of the 1987 Constitution and international human rights instruments.

ISSUE:
Whether the President has the constitutional power to bar the return of former President Marcos and his family to the Philippines in the interest of national security and public safety.

RULING:
Voting 8-7, the Supreme Court En Banc dismissed the petition and upheld the President's action.

First, the Court distinguished between the right to travel (liberty of abode and changing the same, and the right to leave the country) explicitly protected under Section 6, Article III of the 1987 Constitution, and the right to return to one's country, which is treated distinctly in international law (Universal Declaration of Human Rights and ICCPR) and is not absolute.

Second, executive power under Section 1, Article VII of the 1987 Constitution is not limited to the powers specifically enumerated in the Constitution. The President possesses residual unenumerated powers necessary to protect and promote the general welfare, preserve the State, and safeguard the people—powers implicit in her duty as Chief Executive and protector of peace and order (salus populi est suprema lex).

Third, under Section 1, Article VIII, the Court did not treat the issue as a pure political question; instead, it reviewed whether the President committed grave abuse of discretion and found sufficient factual basis supporting her assessment of national security threats.
''',
        syncedAt: now,
      ),
      LegalCase(
        title: 'Heirs of Mario Malabanan v. Republic',
        grNumber: 'G.R. No. 179987',
        decisionDate: 'April 29, 2009',
        year: 2009,
        ponente: 'Tinga, J.',
        subject: LegalSubjects.civil,
        goodLawStatus: GoodLawStatus.goodLaw,
        sourceUrl: 'https://lawphil.net/judjuris/juri2009/apr2009/gr_179987_2009.html',
        doctrines:
            'Regalian Doctrine (Jura Regalia); Land Registration under Section 14(1) vs Section 14(2) of P.D. No. 1529; Classification as alienable and disposable land of the public domain suffices at the time of filing for Section 14(1), whereas acquisitive prescription under Section 14(2) requires express declaration that the land is patrimonial property under Article 422 of the Civil Code.',
        fullText: '''
G.R. No. 179987 | April 29, 2009 | En Banc (Resolution on MR: September 3, 2013)
HEIRS OF MARIO MALABANAN (represented by Sally A. Malabanan), petitioners, vs. REPUBLIC OF THE PHILIPPINES, respondent.

TINGA, J.:

FACTS:
Mario Malabanan filed an application for original registration of title over a 71,324-square-meter parcel of land in Silang, Cavite under Presidential Decree No. 1529 (Property Registration Decree). He presented a CENRO certification stating that the land was verified to be within the alienable and disposable zone as of March 15, 1982. The RTC granted the application, but the Court of Appeals reversed, holding that under Section 14(1) of P.D. No. 1529, possession prior to the 1982 classification could not be counted toward the statutory requirement of possession since June 12, 1945 or earlier.

ISSUES:
1. Under Section 14(1) of P.D. No. 1529, must the land already be classified as alienable and disposable on or before June 12, 1945?
2. When may public domain land be acquired through acquisitive prescription under Section 14(2) of P.D. No. 1529 and the Civil Code?

RULING:
The Supreme Court En Banc denied the petition for lack of sufficient proof of possession since June 12, 1945 or express patrimonial conversion, while laying down definitive rules reconciling the Regalian Doctrine (jura regalia), P.D. No. 1529, and the Civil Code:

1. Under Section 14(1) of P.D. No. 1529, it is sufficient that the land is already declared alienable and disposable agricultural land of the public domain at the time the application for registration is filed. It need NOT have been classified as alienable and disposable on June 12, 1945, provided the applicant and predecessors-in-interest have been in open, continuous, exclusive, and notorious possession under a bona fide claim of ownership since June 12, 1945 or earlier.

2. Under Section 14(2) of P.D. No. 1529, acquisitive prescription under the Civil Code applies ONLY to patrimonial property of the State, NOT merely alienable and disposable lands of the public domain. Under Article 422 of the Civil Code, there must be an express declaration by the State (through law or presidential proclamation) that the public dominion property is no longer intended for public service or the development of national wealth, thereby converting it into patrimonial property before the prescriptive period can even begin to run.
''',
        syncedAt: now,
      ),
      LegalCase(
        title: 'Estrada v. Escritor',
        grNumber: 'A.M. No. P-02-1651',
        decisionDate: 'June 22, 2006',
        year: 2006,
        ponente: 'Puno, J.',
        subject: LegalSubjects.constitutional,
        goodLawStatus: GoodLawStatus.goodLaw,
        sourceUrl: 'https://lawphil.net/judjuris/juri2006/jun2006/am_p-02-1651_2006.html',
        doctrines:
            'Benevolent Neutrality / Accommodation approach to Religious Freedom under Section 5, Article III of the 1987 Constitution; Compelling State Interest test applied to free exercise claims; Religious exemption granted from administrative liability for disgraceful and immoral conduct.',
        fullText: '''
A.M. No. P-02-1651 | June 22, 2006 | En Banc (Initial Decision: August 4, 2003)
ALEJANDRO ESTRADA, complainant, vs. SOLEDAD S. ESCRITOR, respondent.

PUNO, J.:

FACTS:
Alejandro Estrada filed a sworn administrative complaint against Soledad Escritor, a court interpreter at RTC Branch 253 of Las Piñas City, charging her with disgraceful and immoral conduct for living with Luciano Quilapio, Jr. without the benefit of marriage for over twenty years and having a child with him while Quilapio was still legally married to another woman.

Escritor did not deny the arrangement but invoked her constitutional right to religious freedom under Section 5, Article III of the 1987 Constitution. As a devout member of the Jehovah's Witnesses, she and Quilapio had executed a "Declaration of Pledging Faithfulness" approved by their congregation elders after ten years of cohabitation, which their religious community recognizes as a binding and morally upright marital union.

ISSUE:
Whether respondent Escritor's sincere religious belief exempts her from administrative liability for disgraceful and immoral conduct under the Free Exercise Clause of the 1987 Constitution.

RULING:
The Supreme Court En Banc dismissed the administrative complaint and adopted the Benevolent Neutrality / Accommodation doctrine as the constitutional framework governing religion clauses in the Philippines.

Benevolent neutrality recognizes that government must pursue its secular goals and interests, but at the same time strives to uphold religious liberty to the greatest extent possible within flexible constitutional limits. Under this framework, when a facially neutral secular rule burdens a sincere religious practice, the State must satisfy the Compelling State Interest test by showing: (1) a compelling state interest of the highest order; and (2) that the State has used the least intrusive means possible to achieve that objective.

Applying this test, the Office of the Solicitor General failed to demonstrate a compelling state interest sufficient to override Escritor's sincere religious convictions or prove that her congregation-sanctioned union undermined public trust in the judiciary. Accordingly, Escritor was entitled to a religious accommodation exempting her from administrative sanction.
''',
        syncedAt: now,
      ),
    ];
  }
}
