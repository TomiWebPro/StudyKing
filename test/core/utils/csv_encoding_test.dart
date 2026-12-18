import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/csv_encoding.dart';

void main() {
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
