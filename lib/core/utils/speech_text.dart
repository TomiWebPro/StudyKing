/// Converts assistant markdown into plain text suitable for text-to-speech.
///
/// Voice output should read the answer, not the markup (#3438). Left as-is,
/// a TTS engine spells out backtick fences, pipe tables, mermaid diagrams and
/// LaTeX commands (`\frac{1}{2}`). This keeps prose, headings, list items,
/// link labels and inline code content, renders simple math into words and
/// drops content that cannot be spoken usefully (fenced code, tables).
library;

final RegExp _fencedCode = RegExp(
  r'^[ \t]*(?:`{3,}|~{3,})[^\n]*\n[\s\S]*?^[ \t]*(?:`{3,}|~{3,})[ \t]*$',
  multiLine: true,
);
final RegExp _unclosedFence = RegExp(
  r'^[ \t]*(?:`{3,}|~{3,})[^\n]*$[\s\S]*',
  multiLine: true,
);
final RegExp _htmlComment = RegExp(r'<!--[\s\S]*?-->');
final RegExp _htmlTag = RegExp(r'</?[a-zA-Z][^>\n]*>');
final RegExp _displayMath = RegExp(r'\$\$([\s\S]*?)\$\$');
final RegExp _bracketMath = RegExp(r'\\\[([\s\S]*?)\\\]');
final RegExp _inlineDollarMath = RegExp(r'\$(?!\s)([^$\n]*?)(?<!\s)\$');
final RegExp _inlineParenMath = RegExp(r'\\\(([\s\S]*?)\\\)');
final RegExp _image = RegExp(r'!\[[^\]]*\]\([^)]*\)');
final RegExp _link = RegExp(r'\[([^\]]+)\]\([^)]*\)');
final RegExp _inlineCode = RegExp(r'`([^`\n]+)`');
final RegExp _heading = RegExp(r'^#{1,6}[ \t]+');
final RegExp _blockquote = RegExp(r'^[ \t]*>[ \t]?');
final RegExp _bullet = RegExp(r'^[ \t]*[-*+][ \t]+');
final RegExp _horizontalRule = RegExp(r'^[ \t]*([-*_])(?:[ \t]*\1){2,}[ \t]*$');
final RegExp _tableRow = RegExp(r'^[ \t]*\|.*\|[ \t]*$');
final RegExp _tableSeparator = RegExp(
  r'^[ \t]*\|?[ \t:|-]*-[ \t:|-]*\|[ \t:|-]*$',
);
final RegExp _escape = RegExp(r'\\([\\`*_{}\[\]()#+\-.!|>~])');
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

  var text = markdown.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

  // Code first: nothing inside a fence should be interpreted as markup.
  text = text.replaceAll(_fencedCode, '\n');
  text = text.replaceAll(_unclosedFence, '\n');
  text = text.replaceAll(_htmlComment, ' ');
  text = text.replaceAll(_htmlTag, ' ');

  // Math: block forms first, then inline forms.
  text = text.replaceAllMapped(_displayMath, (m) => _speakMath(m[1]!));
  text = text.replaceAllMapped(_bracketMath, (m) => _speakMath(m[1]!));
  text = text.replaceAllMapped(_inlineDollarMath, (m) => _speakMath(m[1]!));
  text = text.replaceAllMapped(_inlineParenMath, (m) => _speakMath(m[1]!));

  // Inline markdown.
  text = text.replaceAll(_image, '');
  text = text.replaceAllMapped(_link, (m) => m[1]!);
  text = text.replaceAllMapped(_inlineCode, (m) => m[1]!);
  text = text.replaceAll('**', '').replaceAll('__', '');
  text = text.replaceAll('~~', '');
  text = text.replaceAll('*', '');
  // Underscores are only emphasis at word boundaries; interior ones belong
  // to identifiers such as `user_id`.
  text = text.replaceAllMapped(RegExp(r'(?<![\w])_|_(?![\w])'), (_) => '');
  text = text.replaceAllMapped(_escape, (m) => m[1]!);
  text = text
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&#39;', "'")
      .replaceAll('&quot;', '"');

  // Line-level markdown.
  final kept = <String>[];
  for (final line in text.split('\n')) {
    if (_tableRow.hasMatch(line) || _tableSeparator.hasMatch(line)) continue;
    if (_horizontalRule.hasMatch(line)) continue;
    var out = line;
    while (_blockquote.hasMatch(out)) {
      out = out.replaceFirst(_blockquote, '');
    }
    out = out.replaceFirst(_heading, '');
    out = out.replaceFirst(_bullet, '');
    out = out.replaceAll(_whitespace, ' ').trim();
    kept.add(out);
  }
  text = kept.join('\n');

  // A leftover pipe is table residue, not something a listener wants read.
  text = text.replaceAll('|', ', ').replaceAll('`', '');
  text = text
      .replaceAll(RegExp(r',(?: *,)+'), ',')
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .replaceAll(_blankLines, '\n\n')
      .trim();
  return text;
}

/// Spoken form of a LaTeX fragment: `\frac{1}{2}` -> "1 over 2".
///
/// Only the common constructs are translated; unknown commands are dropped
/// while their braced argument stays as plain text.
String _speakMath(String tex) {
  var s = tex;
  final fraction = RegExp(r'\\(?:d|t)?frac\s*\{([^{}]*)\}\s*\{([^{}]*)\}');
  s = s.replaceAllMapped(fraction, (m) => ' ${m[1]} over ${m[2]} ');
  s = s.replaceAllMapped(
    RegExp(r'\\sqrt\s*\{([^{}]*)\}'),
    (m) => ' square root of ${m[1]} ',
  );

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
    r'\rightarrow': ' to ',
    r'\to': ' to ',
    r'\Rightarrow': ' implies ',
    r'\%': ' percent ',
    r'\degree': ' degrees ',
  };
  for (final entry in words.entries) {
    s = s.replaceAll(entry.key, entry.value);
  }

  s = s.replaceAllMapped(RegExp(r'\^\{([^{}]*)\}'), (m) => _power(m[1]!));
  s = s.replaceAllMapped(RegExp(r'\^(\w)'), (m) => _power(m[1]!));
  s = s.replaceAllMapped(RegExp(r'_\{([^{}]*)\}'), (m) => ' sub ${m[1]} ');
  s = s.replaceAllMapped(RegExp(r'_(\w)'), (m) => ' sub ${m[1]} ');

  // Drop remaining commands but keep their braced arguments as plain text.
  s = s.replaceAll(RegExp(r'\\[a-zA-Z]+'), ' ');
  s = s.replaceAll(RegExp(r'\\[^a-zA-Z]'), ' ');
  s = s.replaceAll(RegExp(r'[{}]'), ' ');
  s = s.replaceAll('~', ' ');
  s = s.replaceAll(_whitespace, ' ');
  s = s.replaceAll('=', ' equals ');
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
