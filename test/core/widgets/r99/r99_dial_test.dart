import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_dial.dart';
import 'package:studyking/core/widgets/r99/r99_marks.dart';

void main() {
  group('DialTime', () {
    test('shows a quarter past nine in the evening', () {
      final time = DialTime.of(DateTime(2026, 12, 22, 21, 15));
      expect(time.hour * 12, closeTo(9.25, 1e-9));
      expect(time.minute % 1, closeTo(0.25, 1e-9));
    });

    test('both hands meet at twelve at noon and at midnight', () {
      for (final hour in [0, 12]) {
        final time = DialTime.of(DateTime(2026, 12, 22, hour));
        expect(time.hour, 0);
        expect(time.minute % 1, 0);
      }
    });
  });

  group('romanYear', () {
    test('writes the years that appear in the interface', () {
      expect(romanYear(1999), 'MCMXCIX');
      expect(romanYear(2026), 'MMXXVI');
      expect(romanYear(2044), 'MMXLIV');
    });
  });
}
