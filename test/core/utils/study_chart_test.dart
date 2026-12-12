import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/study_chart.dart';

void main() {
  test('keeps blanks and escaped pipes in their columns', () {
    expect(tableCells(r'| a\|b || c |'), ['a|b', '', 'c']);
    expect(tableDivider(tableCells('| :--- | ---: |')), isTrue);
  });
  test(
    'parses irregular numerical samples without sorting or changing signs',
    () {
      final data = StudyChartData.parse(PlotKind.scatter, '', [
        ['t', 'a', 'b'],
        ['0', '-2', '1'],
        ['1', '-1.5', '2'],
        ['9', '0', '3'],
      ])!;
      expect(data.xValues, [0, 1, 9]);
      expect(data.rows[1], [-1.5, 2]);
    },
  );
  test('rejects uneven, non-finite, and missing values', () {
    for (final row in [
      ['a'],
      ['a', 'NaN'],
      ['a', 'Infinity'],
      ['a', ''],
      ['a', '1', '2'],
    ]) {
      expect(
        StudyChartData.parse(PlotKind.line, '', [
          ['t', 'y'],
          row,
        ]),
        isNull,
      );
    }
  });
}
