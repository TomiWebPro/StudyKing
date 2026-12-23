import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_print.dart';

void main() {
  test('a day passes from midnight to midnight', () {
    double at(int hour, [int minute = 0, int second = 0]) =>
        R99WeekRuler.passedAt(DateTime(2026, 12, 22, hour, minute, second));
    expect(at(0), 0);
    expect(at(6), 0.25);
    expect(at(12), 0.5);
    expect(at(23, 59, 59), closeTo(1, 1e-4));
  });
}
