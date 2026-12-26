// Unit tests for the raw-text top-level key scanner used by
// scripts/validate_arb_no_duplicates.dart (#2663). The scanner must be
// indentation-agnostic, count only root-object keys (brace depth 1) and
// ignore braces that appear inside string values.

import 'package:flutter_test/flutter_test.dart';

import '../../scripts/validate_arb_no_duplicates.dart';

void main() {
  group('countTopLevelKeys', () {
    test('counts keys regardless of indentation', () {
      const content = '{\n'
          '  "twoSpaces": "a",\n'
          '   "threeSpaces": "b",\n'
          '    "fourSpaces": "c"\n'
          '}\n';

      expect(
        countTopLevelKeys(content).keys,
        unorderedEquals(['twoSpaces', 'threeSpaces', 'fourSpaces']),
      );
    });

    test('ignores nested metadata fields', () {
      const content = '{\n'
          '  "greeting": "Hi",\n'
          '  "@greeting": {\n'
          '    "description": "Salutation",\n'
          '    "placeholders": {\n'
          '      "count": { "type": "int" }\n'
          '    }\n'
          '  }\n'
          '}\n';

      expect(countTopLevelKeys(content).keys, unorderedEquals(['greeting']));
    });

    test('ignores braces inside string values', () {
      const content = '{\n'
          '  "plural": "You have {count, plural, =1{one item} other{{count} items}}",\n'
          '  "after": "still top level"\n'
          '}\n';

      expect(
        countTopLevelKeys(content).keys,
        unorderedEquals(['plural', 'after']),
      );
    });

    test('unbalanced brace inside a value does not hide later keys', () {
      const content = '{\n'
          '  "opening": "press { to start",\n'
          '  "closing": "and } to stop",\n'
          '  "last": "done"\n'
          '}\n';

      expect(
        countTopLevelKeys(content).keys,
        unorderedEquals(['opening', 'closing', 'last']),
      );
    });

    test('counts duplicate top-level keys', () {
      const content = '{\n'
          '  "dup": "first",\n'
          '    "dup": "second"\n'
          '}\n';

      expect(countTopLevelKeys(content)['dup'], 2);
    });

    test('escaped quotes do not end the string early', () {
      const content = '{\n'
          '  "quoted": "say \\"hi\\" {",\n'
          '  "next": "ok"\n'
          '}\n';

      expect(
        countTopLevelKeys(content).keys,
        unorderedEquals(['quoted', 'next']),
      );
    });

    test('skips @ metadata keys at the top level', () {
      const content = '{\n'
          '  "@@locale": "en",\n'
          '  "real": "value",\n'
          '  "@real": { "description": "d" }\n'
          '}\n';

      expect(countTopLevelKeys(content).keys, unorderedEquals(['real']));
    });
  });
}
