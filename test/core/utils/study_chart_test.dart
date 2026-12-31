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

  test("axis ticks are round, even and contain the data (#4264)", () {
    final axis = ChartAxis.nice(0, 4);
    expect(axis.ticks, [0, 1, 2, 3, 4]);
    expect(ChartAxis.nice(1.5, 4).ticks, [1, 2, 3, 4]);
    expect(ChartAxis.nice(-7, 13).ticks, [-10, -5, 0, 5, 10, 15]);
    expect(ChartAxis.nice(5, 5).ticks.first, lessThan(5));
    expect(ChartAxis.nice(0, 1).format(0.25, "es"), "0,25");
    final tiny = ChartAxis.nice(0, 2e-6);
    expect(tiny.ticks.last, greaterThanOrEqualTo(2e-6));
    final huge = ChartAxis.nice(-1e100, 1e100);
    expect(huge.low, lessThanOrEqualTo(-1e100));
    expect(huge.high, greaterThanOrEqualTo(1e100));
  });
}
