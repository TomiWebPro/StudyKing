/// Converts assistant markdown into plain text suitable for text-to-speech.
///
/// Voice output should read the answer, not the markup (#3438). Left as-is,
/// a TTS engine spells out backtick fences, pipe tables, mermaid diagrams and
/// LaTeX commands (`\frac{1}{2}`). This keeps prose, headings, list items,
/// link labels and inline code content, renders simple math into words and
/// drops content that cannot be spoken usefully (fenced code, tables).
///
/// Limits: indented (4-space) code blocks and unfenced mermaid are kept, and
/// deeply nested LaTeX arguments fall back to their bare content.
library;

final RegExp _htmlComment = RegExp(r'<!--[\s\S]*?-->');
final RegExp _htmlTag = RegExp(r'</?[a-zA-Z][^>\n]*>');
final RegExp _displayMath = RegExp(r'\$\$([\s\S]*?)\$\$');
final RegExp _bracketMath = RegExp(r'\\\[([\s\S]*?)\\\]');
final RegExp _inlineDollarMath = RegExp(
  r'(?<!\\)\$(?!\s)([^$\n]*?)(?<!\s)(?<!\\)\$',
);
final RegExp _inlineParenMath = RegExp(r'\\\(([\s\S]*?)\\\)');
final RegExp _inlineCode = RegExp(r'`([^`\n]+)`');
final RegExp _image = RegExp(r'!\[[^\]]*\]\([^)]*\)');
final RegExp _link = RegExp(r'\[([^\]]+)\]\((?:[^()]|\([^()]*\))*\)');
final RegExp _referenceLink = RegExp(r'\[([^\]]+)\]\[[^\]]*\]');
final RegExp _footnote = RegExp(r'\[\^\d+\]');
final RegExp _heading = RegExp(r'^#{1,6}[ \t]+');
final RegExp _blockquote = RegExp(r'^[ \t]*>[ \t]?');
final RegExp _bullet = RegExp(r'^[ \t]*[-*+][ \t]+');
final RegExp _horizontalRule = RegExp(r'^[ \t]*([-*_])(?:[ \t]*\1){2,}[ \t]*$');
final RegExp _tableRow = RegExp(r'^[ \t]*\|.*\|[ \t]*$');
final RegExp _tableSeparator = RegExp(
  r'^[ \t]*\|?[ \t]*:?-{2,}:?[ \t]*(?:\|[ \t]*:?-{2,}:?[ \t]*)*\|?[ \t]*$',
);
final RegExp _escape = RegExp(r'\\([\\`*_{}\[\]()#+\-.!|>~$])');
final RegExp _whitespace = RegExp(r'[ \t]+');
final RegExp _blankLines = RegExp(r'\n{3,}');

/// Returns [markdown] as plain text for speech synthesis.
///
/// Fenced code blocks (including mermaid), tables and images are dropped;
/// headings, blockquotes and list markers are stripped; links keep their
/// label; LaTeX becomes a short spoken form. The result may be empty when
/// the input carries no speakable content.
String speechPlainText(String markdown) {
  if (markdown.trim().isEmpty) return '';

  final held = _HeldSpans();
  final fenceFilter = _KeptLines();
  var text = markdown
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n')
      .where(fenceFilter.addLine)
      .join('\n');

  // Inline code first: its content is verbatim and must survive every later
  // markdown pass (e.g. `List<int>` is code, not an HTML tag).
  text = text.replaceAllMapped(_inlineCode, (m) => held.hold(m[1]!));
  text = text.replaceAll(_htmlComment, ' ').replaceAll('<!--', ' ');

  // Math: block forms first, then inline forms.
  String speakMath(String tex) => held.hold(_speakMath(tex));
  text = text.replaceAllMapped(_displayMath, (m) => speakMath(m[1]!));
  text = text.replaceAllMapped(_bracketMath, (m) => speakMath(m[1]!));
  text = text.replaceAllMapped(_inlineDollarMath, (m) => speakMath(m[1]!));
  text = text.replaceAllMapped(_inlineParenMath, (m) => speakMath(m[1]!));

  // Remaining inline markdown.
  text = text
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&#39;', "'")
      .replaceAll('&quot;', '"')
      .replaceAll(_htmlTag, ' ')
      .replaceAll(_image, '')
      .replaceAllMapped(_referenceLink, (m) => m[1]!)
      .replaceAllMapped(_link, (m) => m[1]!)
      .replaceAll(_footnote, '')
      // Escaped characters are literal: park them so emphasis passes skip.
      .replaceAllMapped(_escape, (m) => held.hold(m[1]!))
      .replaceAll('**', '')
      .replaceAll('__', '')
      .replaceAll('~~', '')
      .replaceAll('*', '');
  // Underscores are only emphasis at word boundaries; interior ones belong
  // to identifiers such as `user_id`.
  text = text.replaceAllMapped(RegExp(r'(?<![\w])_|_(?![\w])'), (_) => '');

  // Line-level markdown.
  final kept = <String>[];
  for (final line in _withoutTableBlocks(text.split('\n'))) {
    if (_tableRow.hasMatch(line)) continue;
    if (_horizontalRule.hasMatch(line)) continue;
    var out = line;
    while (_blockquote.hasMatch(out)) {
      out = out.replaceFirst(_blockquote, '');
    }
    out = out.replaceFirst(_heading, '');
    out = out.replaceFirst(_bullet, '');
    kept.add(out.replaceAll(_whitespace, ' ').trim());
  }
  text = kept.join('\n');

  // A leftover pipe is table residue, not something a listener wants read.
  text = text
      .replaceAll('|', ', ')
      .replaceAll('`', '')
      .replaceAll(RegExp(r',(?: *,)+'), ',')
      .replaceAll(_whitespace, ' ');

  text = held.restore(text);
  text = text.replaceAll(_whitespace, ' ');
  return text.replaceAll(_blankLines, '\n\n').trim();
}

/// Drops table blocks: outer-pipe rows, and header/rows around a separator
/// line even when the table is written without outer pipes.
Iterable<String> _withoutTableBlocks(List<String> lines) sync* {
  var i = 0;
  while (i < lines.length) {
    final line = lines[i];
    final next = i + 1 < lines.length ? lines[i + 1] : null;
    final nextIsSeparator =
        next != null &&
        next.contains('|') &&
        _tableSeparator.hasMatch(next.trim());
    if (nextIsSeparator && line.contains('|')) {
      i += 2;
      while (i < lines.length &&
          lines[i].contains('|') &&
          lines[i].trim().isNotEmpty) {
        i++;
      }
      continue;
    }
    if (line.contains('|') && _tableSeparator.hasMatch(line.trim())) {
      i++;
      continue;
    }
    yield line;
    i++;
  }
}

/// Collects verbatim fragments behind placeholder tokens so later markdown
/// passes cannot touch them.
class _HeldSpans {
  final List<String> _spans = [];

  String hold(String value) {
    _spans.add(value);
    return '\u0000${_spans.length - 1}\u0000';
  }

  String restore(String text) {
    var out = text;
    // Reverse order: a span held later may itself contain an earlier token.
    for (var i = _spans.length - 1; i >= 0; i--) {
      out = out.replaceAll('\u0000$i\u0000', _spans[i]);
    }
    return out;
  }
}

/// Line filter that removes fenced code blocks, including unclosed fences
/// (everything after them is code) and fences inside blockquotes.
class _KeptLines {
  _KeptLines();

  static final RegExp _opening = RegExp(
    r'^[ \t]*(?:>[ \t]*)*(?:`{3,}|~{3,})[^`~]*$',
  );
  static final RegExp _run = RegExp(r'(`{3,}|~{3,})');

  String? _fenceChar;
  int _fenceLength = 0;

  bool addLine(String line) {
    if (_fenceChar == null) {
      final opening = _opening.firstMatch(line);
      if (opening == null) return true;
      final run = _run.firstMatch(opening.group(0)!)!.group(1)!;
      _fenceChar = run[0];
      _fenceLength = run.length;
      return false;
    }
    final closing = RegExp(
      '^[ \\t]*(?:>[ \\t]*)?${RegExp.escape(_fenceChar!)}{$_fenceLength,}[ \\t]*\$',
    );
    if (closing.hasMatch(line)) {
      _fenceChar = null;
      _fenceLength = 0;
    }
    return false;
  }
}

/// Spoken form of a LaTeX fragment: `\frac{1}{2}` -> "1 over 2".
///
/// Only the common constructs are translated; unknown commands are dropped
/// while their braced argument stays as plain text.
String _speakMath(String tex) {
  var s = tex;
  s = _rewriteCommand(
    s,
    RegExp(r'\\(?:d|t)?frac'),
    2,
    (args) => ' ${args[0]} over ${args[1]} ',
  );
  s = _rewriteCommand(
    s,
    RegExp(r'\\sqrt'),
    1,
    (args) => ' square root of ${args[0]} ',
  );

  // Longest first, and never inside a longer command (`\le` in `\left`).
  const words = <String, String>{
    r'\times': ' times ',
    r'\cdot': ' times ',
    r'\div': ' divided by ',
    r'\pm': ' plus or minus ',
    r'\mp': ' minus or plus ',
    r'\leq': ' less than or equal to ',
    r'\le': ' less than or equal to ',
    r'\geq': ' greater than or equal to ',
    r'\ge': ' greater than or equal to ',
    r'\neq': ' not equal to ',
    r'\ne': ' not equal to ',
    r'\approx': ' approximately ',
    r'\infty': ' infinity ',
    r'\pi': ' pi ',
    r'\theta': ' theta ',
    r'\alpha': ' alpha ',
    r'\beta': ' beta ',
    r'\gamma': ' gamma ',
    r'\delta': ' delta ',
    r'\lambda': ' lambda ',
    r'\mu': ' mu ',
    r'\sigma': ' sigma ',
    r'\omega': ' omega ',
    r'\sum': ' sum of ',
    r'\int': ' integral of ',
    r'\sin': ' sine ',
    r'\cos': ' cosine ',
    r'\tan': ' tangent ',
    r'\log': ' log ',
    r'\ln': ' natural log ',
    r'\exp': ' exponential ',
    r'\rightarrow': ' to ',
    r'\to': ' to ',
    r'\Rightarrow': ' implies ',
    r'\%': ' percent ',
    r'\degree': ' degrees ',
  };
  final keys = words.keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final key in keys) {
    s = s.replaceAllMapped(
      RegExp('${RegExp.escape(key)}(?![a-zA-Z])'),
      (_) => words[key]!,
    );
  }

  s = s.replaceAllMapped(RegExp(r'\^\{([^{}]*)\}'), (m) => _power(m[1]!));
  s = s.replaceAllMapped(RegExp(r'\^(\d+|\w)'), (m) => _power(m[1]!));
  s = s.replaceAllMapped(RegExp(r'_\{([^{}]*)\}'), (m) => ' sub ${m[1]} ');
  s = s.replaceAllMapped(RegExp(r'_(\w)'), (m) => ' sub ${m[1]} ');

  // Drop remaining commands but keep their braced arguments as plain text.
  s = s.replaceAll(RegExp(r'\\[a-zA-Z]+'), ' ');
  s = s.replaceAll(RegExp(r'\\[^a-zA-Z]'), ' ');
  s = s.replaceAll(RegExp(r'[{}]'), ' ');
  s = s.replaceAll('~', ' ');
  s = s.replaceAll('=', ' equals ');
  s = s.replaceAll(_whitespace, ' ');
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (!RegExp(r'[a-zA-Z0-9]').hasMatch(s)) return '';
  return ' $s ';
}

String _power(String exponent) {
  final e = exponent.trim();
  if (e == '2') return ' squared ';
  if (e == '3') return ' cubed ';
  return ' to the power of $e ';
}

/// Rewrites every [command] whose next [argCount] arguments are brace groups.
///
/// Arguments may nest (`\frac{\sqrt{2}}{2}`); commands that are not followed
/// by well-formed groups are left untouched for the generic cleanup.
String _rewriteCommand(
  String input,
  RegExp command,
  int argCount,
  String Function(List<String> args) build,
) {
  final out = StringBuffer();
  var i = 0;
  while (i < input.length) {
    final match = command.matchAsPrefix(input, i);
    if (match == null) {
      out.write(input[i]);
      i++;
      continue;
    }
    var j = match.end;
    final args = <String>[];
    var complete = true;
    for (var a = 0; a < argCount; a++) {
      while (j < input.length && input[j] == ' ') {
        j++;
      }
      final group = _bracedAt(input, j);
      if (group == null) {
        complete = false;
        break;
      }
      args.add(group.$1);
      j = group.$2;
    }
    if (!complete) {
      out.write(match[0]);
      i = match.end;
      continue;
    }
    out.write(build(args));
    i = j;
  }
  return out.toString();
}

/// Returns the content of the brace group starting at [start] and the index
/// just past its closing brace, or null when there is no balanced group.
(String, int)? _bracedAt(String s, int start) {
  if (start >= s.length || s[start] != '{') return null;
  var depth = 0;
  for (var i = start; i < s.length; i++) {
    if (s[i] == '{') depth++;
    if (s[i] == '}') {
      depth--;
      if (depth == 0) return (s.substring(start + 1, i), i + 1);
    }
  }
  return null;
}
