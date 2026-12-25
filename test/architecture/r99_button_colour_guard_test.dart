// In the 1999 interface a button is painted by `R99Press`, inside a shape that
// reaches further than the button to leave room for its shadow and its ring.
// A plain `backgroundColor` or `side` would fill or frame all of that room, so
// a button with colours of its own has to hand them over with `R99Press.on`.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Files that make the styles themselves.
const _makers = {
  'lib/core/theme/app_theme.dart',
  'lib/core/theme/n77_theme.dart',
  'lib/core/theme/r99_theme.dart',
  'lib/core/widgets/r99/r99_press.dart',
};

final _style = RegExp(
  r'\b(?:Filled|Elevated|Outlined|Icon|Text)Button\.styleFrom\(',
);
final _own = RegExp(r'\b(?:backgroundColor|side):');
final _handedOver = RegExp(
  r'R99Press\.on\(\s*\w+,\s*(?:outlined: true,\s*)?$',
);

/// What is between the bracket that opens before [start] and its partner.
String _arguments(String source, int start) {
  var depth = 1, end = start;
  while (depth > 0 && end < source.length) {
    final sign = source[end++];
    if (sign == '(') depth++;
    if (sign == ')') depth--;
  }
  return source.substring(start, end);
}

/// The lines on which a button keeps colours to itself.
List<int> _keptBack(String source) => [
  for (final match in _style.allMatches(source))
    if (_own.hasMatch(_arguments(source, match.end)) &&
        !_handedOver.hasMatch(source.substring(0, match.start)))
      '\n'.allMatches(source.substring(0, match.start)).length + 1,
];

void main() {
  test('buttons hand their own colours over to the 1999 interface', () {
    final found = <String>[
      for (final file
          in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.replaceAll(r'\', '/') case final path
            when path.endsWith('.dart') && !_makers.contains(path))
          for (final line in _keptBack(file.readAsStringSync())) '$path:$line',
    ];
    expect(found, isEmpty, reason: 'wrap the style in R99Press.on(context, …)');
  });

  test('the guard sees a colour that is kept back', () {
    expect(_keptBack('FilledButton.styleFrom(backgroundColor: red)'), [1]);
    expect(_keptBack('a\nOutlinedButton.styleFrom(side: line(1))'), [2]);
    expect(_keptBack('FilledButton.styleFrom(minimumSize: size)'), isEmpty);
    expect(
      _keptBack('R99Press.on(ctx, FilledButton.styleFrom(side: line))'),
      isEmpty,
    );
  });
}
