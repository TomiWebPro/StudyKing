import 'package:studyking/core/utils/string_extensions.dart';

/// Result of attempting to parse a syllabus-switch intent from a user message.
class SyllabusSwitchResult {
  final bool matched;
  /// The requested syllabus title, or `null` when the student asked to view
  /// all syllabi (e.g. `/syllabus all`).
  final String? syllabusTitle;

  const SyllabusSwitchResult({required this.matched, this.syllabusTitle});
}

/// Parses tutor messages for an explicit intent to switch the active syllabus.
///
/// Supports two forms:
///  * A command: `/syllabus <title>`, `/switchsyllabus <title>`,
///    `/syllabus all` (or empty) to clear the selection.
///  * Natural language: "switch to Math syllabus", "change syllabus to
///    Algebra", "use Science syllabus", etc.
class SyllabusSwitchParser {
  static const List<String> _switchKeywords = [
    'switch',
    'change',
    'use',
    'select',
    'open',
    'go to',
  ];

  SyllabusSwitchParser._();

  static SyllabusSwitchResult parse(
    String message, {
    required List<String> availableTitles,
  }) {
    final normalized = message.normalized.trim();

    final commandResult = _parseCommand(normalized, availableTitles);
    if (commandResult.matched) return commandResult;

    return _parseNaturalLanguage(normalized, availableTitles);
  }

  static SyllabusSwitchResult _parseCommand(
    String normalized,
    List<String> availableTitles,
  ) {
    String rest = normalized;
    if (rest.startsWith('/switchsyllabus')) {
      rest = rest.substring('/switchsyllabus'.length);
    } else if (rest.startsWith('/syllabus')) {
      rest = rest.substring('/syllabus'.length);
    } else {
      return const SyllabusSwitchResult(matched: false);
    }

    rest = rest.replaceFirst(RegExp(r'^[\s:]+'), '');
    if (rest.isEmpty ||
        rest == 'all' ||
        rest == 'all syllabi' ||
        rest == '*') {
      return const SyllabusSwitchResult(matched: true, syllabusTitle: null);
    }

    final matchedTitle = _matchTitle(rest, availableTitles);
    if (matchedTitle != null) {
      return SyllabusSwitchResult(matched: true, syllabusTitle: matchedTitle);
    }
    // Command form but the title was not recognized.
    return const SyllabusSwitchResult(matched: false);
  }

  static SyllabusSwitchResult _parseNaturalLanguage(
    String normalized,
    List<String> availableTitles,
  ) {
    // Natural-language switches always require a known syllabus title to be
    // explicitly mentioned. This eliminates false positives such as:
    //   "this syllabus is hard, but let's continue" (mentions syllabus, no target)
    //   "I love science" (no switch intent, no title)
    //   "Can you open the Math syllabus for review?" (matches 'open' + syllabus;
    //     may be a viewing request rather than a switch — still matched when
    //     a known title is present.)

    final matchedTitle = _matchTitle(normalized, availableTitles);
    if (matchedTitle == null) {
      return const SyllabusSwitchResult(matched: false);
    }

    // Negated switches ("don't switch to Math", "do not change syllabus")
    // must never be treated as switch intent (#1746).
    if (_hasNegation(normalized)) {
      return const SyllabusSwitchResult(matched: false);
    }

    // There is a known title mentioned.  Confirm switch intent via one of:
    //   • Explicit verbs adjacent to the title: switch / change / select /
    //     use / open / go to
    //   • "[title] syllabus" / "[title] please" structured phrasing
    //
    // Verbs must match as whole words: raw substring matching would turn
    // "because" into "use", "reopened" into "open", and "exchange" into
    // "change", none of which express switch intent. A bare preposition
    // before the title ("question about Math", "help with Math") is a
    // mention, not a switch, so the old `to|with|for|about <title>`
    // pattern was dropped (#1746).
    if (_hasAdjacentSwitchVerb(normalized, matchedTitle)) {
      return SyllabusSwitchResult(matched: true, syllabusTitle: matchedTitle);
    }

    // Check for structured phrasing patterns:
    //   "Math syllabus", "[title] please"
    // NOTE: these are NOT raw strings — the ${...} interpolation must
    // execute to embed the (escaped) title into the pattern. The title
    // is escaped from its normalized form because the haystack
    // (`normalized`) is lowercased and RegExp is case-sensitive.
    final normalizedTitle = matchedTitle.normalized;
    final titleToken = _tokenPattern(normalizedTitle);
    final patterns = [
      RegExp('$titleToken\\s+(syllabus|subject|topic)'),
      RegExp('$titleToken\\s+(please|now|thanks)'),
    ];

    for (final pattern in patterns) {
      if (pattern.hasMatch(normalized)) {
        return SyllabusSwitchResult(matched: true, syllabusTitle: matchedTitle);
      }
    }

    // Title mentioned but no clear switch intent → do not match
    return const SyllabusSwitchResult(matched: false);
  }

  static String _escapedMatchPattern(String title) {
    // Escape regex special characters so title substrings don't break matching
    return title.replaceAllMapped(
      RegExp(r'[.*+?^(){}\[\]\\|\-\$]'),
      (m) => '\\${m.group(0)}',
    );
  }

  /// Regex fragment matching [title] as a standalone token sequence: it
  /// must not be preceded or followed by an ASCII letter or digit. This
  /// keeps "Math" from matching inside "Mathew" or "MathAdvanced", while
  /// titles containing punctuation (e.g. "C++", "Math 101 (Honors)")
  /// still match.
  static String _tokenPattern(String title) {
    return '(?<![a-z0-9])${_escapedMatchPattern(title)}(?![a-z0-9])';
  }

  /// Whether [text] contains an explicit negation of a switch intent:
  /// "don't switch", "do not switch", "stop switching", "not switching".
  /// Covers both the straight and curly apostrophe in "don't".
  static bool _hasNegation(String text) {
    if (text.contains('don\u2019t')) return true;
    return RegExp(r"\b(don't|dont|do not|not|stop|never)\b").hasMatch(text);
  }

  /// Whether a switch verb occurs adjacent to [title] in [text] — within
  /// [_maxWordsBetweenVerbAndTitle] intervening words, before or after the
  /// title ("switch to Math", "change syllabus to Math", "use Math").
  /// Verbs must match as whole words, not substrings of longer words.
  static const int _maxWordsBetweenVerbAndTitle = 4;

  static bool _hasAdjacentSwitchVerb(String text, String title) {
    final titleMatch =
        RegExp(_tokenPattern(title.normalized)).firstMatch(text);
    if (titleMatch == null) return false;
    for (final keyword in _switchKeywords) {
      final verbPattern = RegExp('\\b${_escapedMatchPattern(keyword)}\\b');
      for (final verbMatch in verbPattern.allMatches(text)) {
        final int between;
        if (verbMatch.end <= titleMatch.start) {
          between = _wordCount(text.substring(verbMatch.end, titleMatch.start));
        } else if (titleMatch.end <= verbMatch.start) {
          between = _wordCount(text.substring(titleMatch.end, verbMatch.start));
        } else {
          continue;
        }
        if (between <= _maxWordsBetweenVerbAndTitle) return true;
      }
    }
    return false;
  }

  static int _wordCount(String fragment) {
    return fragment
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .length;
  }

  static String? _matchTitle(String text, List<String> availableTitles) {
    // Match titles as standalone tokens (not inside longer words) and
    // prefer the longest match so "Math Advanced" wins over "Math" when
    // both are available syllabi and the student names the longer one.
    String? bestMatch;
    var bestLength = -1;
    for (final title in availableTitles) {
      final normalizedTitle = title.normalized;
      if (normalizedTitle.isEmpty) continue;
      if (!RegExp(_tokenPattern(normalizedTitle)).hasMatch(text)) continue;
      if (normalizedTitle.length > bestLength) {
        bestMatch = title;
        bestLength = normalizedTitle.length;
      }
    }
    return bestMatch;
  }
}
