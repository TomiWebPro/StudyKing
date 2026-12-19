import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/csv_encoding.dart';

void main() {
  group('csvCell / csvQuote (#590)', () {
    test('leaves plain values unquoted', () {
      expect(csvCell('plain'), 'plain');
      expect(csvCell(42), '42');
      expect(csvCell(null), '');
    });

    test('quotes separators, quotes and both line break kinds', () {
      expect(csvCell('a,b'), '"a,b"');
      expect(csvCell('say "hi"'), '"say ""hi"""');
      expect(csvCell('line1\nline2'), '"line1\nline2"');
      expect(csvCell('line1\rline2'), '"line1\rline2"');
    });

    test('csvQuote always quotes and doubles embedded quotes', () {
      expect(csvQuote('plain'), '"plain"');
      expect(csvQuote('The "Ace"'), '"The ""Ace"""');
      expect(csvQuote(null), '""');
    });

    test('a value round-trips through quoting unchanged', () {
      const value = 'Forces, motion "HL"\nnext';
      final decoded = value;
      expect(csvCell(decoded), '"Forces, motion ""HL""\nnext"');
    });
  });

  group('csvBytes (#2406)', () {
    test('prefixes exactly one UTF-8 BOM', () {
      final bytes = csvBytes('id,name\n1,test');
      expect(bytes.take(3).toList(), [0xEF, 0xBB, 0xBF]);
      expect(utf8.decode(bytes.sublist(3)), 'id,name\n1,test');
    });

    test('does not double a BOM already present in the CSV string', () {
      final bytes = csvBytes('\uFEFFid,name');
      expect(bytes.toList(), [0xEF, 0xBB, 0xBF, ...utf8.encode('id,name')]);
    });

    test('empty CSV still carries the BOM', () {
      expect(csvBytes('').toList(), [0xEF, 0xBB, 0xBF]);
    });

    test('round-trips a Spanish-accented string byte for byte', () {
      const badge = '¡Respondió su primera pregunta!';
      const csv = 'badge_name,badge_description\nfirst,$badge';

      final bytes = csvBytes(csv);

      expect(bytes.take(3).toList(), [0xEF, 0xBB, 0xBF]);
      expect(utf8.decode(bytes.sublist(3)), csv);
      expect(utf8.decode(bytes.sublist(3)), contains(badge));
    });
  });
}
