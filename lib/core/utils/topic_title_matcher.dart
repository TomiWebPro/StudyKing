import 'package:studyking/core/utils/string_extensions.dart';

/// True when [needle] occurs in [haystack] as a contiguous run of whole
/// tokens, ignoring case and punctuation.
///
/// Used only to match legacy stored topic titles (#682): a stored title such
/// as `Cell Biology` still matches the classified `biology`, while `AI` does
/// not match `said` and `Math` does not match `aftermath`. Raw substring
/// containment is deliberately not used - it cannot tell a whole word from a
/// fragment inside an unrelated word (#3304).
bool matchesTopicTitle(String haystack, String needle) {
  final haystackTokens = _topicTokens(haystack);
  final needleTokens = _topicTokens(needle);
  if (needleTokens.isEmpty || needleTokens.length > haystackTokens.length) {
    return false;
  }
  for (var start = 0;
      start + needleTokens.length <= haystackTokens.length;
      start++) {
    var matches = true;
    for (var offset = 0; offset < needleTokens.length; offset++) {
      if (haystackTokens[start + offset] != needleTokens[offset]) {
        matches = false;
        break;
      }
    }
    if (matches) return true;
  }
  return false;
}

/// Splits [text] into comparable tokens: case-folded runs of letters/digits,
/// so punctuation and separators never glue or split a word by accident.
List<String> _topicTokens(String text) => text
    .normalized
    .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
    .where((token) => token.isNotEmpty)
    .toList();
