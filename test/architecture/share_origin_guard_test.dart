import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Offsets of the `ShareParams(` literals in [source] that name no
/// `sharePositionOrigin`. share_plus on iPad refuses to open without one.
List<int> _withoutOrigin(String source) {
  final missing = <int>[];
  for (final match in RegExp(r'\bShareParams\(').allMatches(source)) {
    var depth = 1;
    var end = match.end;
    while (end < source.length && depth > 0) {
      if (source[end] == '(') depth++;
      if (source[end] == ')') depth--;
      end++;
    }
    final literal = source.substring(match.end, end);
    if (!literal.contains('sharePositionOrigin:')) missing.add(match.start);
  }
  return missing;
}

void main() {
  test('the guard tells the two cases apart', () {
    expect(_withoutOrigin('ShareParams(files: [XFile(path)])'), [0]);
    expect(
      _withoutOrigin(
        'ShareParams(files: [XFile(path)], sharePositionOrigin: origin)',
      ),
      isEmpty,
    );
  });

  test('every ShareParams literal in lib anchors the share sheet (#4235)', () {
    final offenders = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          if (_withoutOrigin(file.readAsStringSync()).isNotEmpty) file.path,
    ];
    expect(offenders, isEmpty);
  });
}
