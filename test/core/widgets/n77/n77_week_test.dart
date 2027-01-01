import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/n77/n77_week.dart';
import 'package:studyking/core/widgets/r99/r99_print.dart';

final List<R99RulerDay> _days = [
  for (final (index, label) in ['Sun', 'Mon', 'Tue', 'Wed'].indexed)
    R99RulerDay(number: '${20 + index}', label: label, active: index == 1),
];

Widget _week({
  double passed = 0.5,
  int today = 2,
  bool still = false,
  TextDirection direction = TextDirection.ltr,
}) => MediaQuery(
  data: MediaQueryData(disableAnimations: still),
  child: Directionality(
    textDirection: direction,
    child: Center(
      child: SizedBox(
        width: 400,
        child: N77Week(
          style: N77Style.night,
          days: _days,
          today: today,
          passed: passed,
        ),
      ),
    ),
  ),
);

/// Where the light of today stands at the foot of the bar.
double _light(WidgetTester tester) {
  double? at;
  expect(
    tester.renderObject(
      find.descendant(
        of: find.byType(N77Week),
        matching: find.byType(CustomPaint),
      ),
    ),
    paints..something((method, arguments) {
      if (method != #drawLine) return false;
      at = (arguments[1] as Offset).dx;
      return true;
    }),
  );
  return at!;
}

void main() {
  testWidgets('today fills up as it goes by, and does not jump', (
    tester,
  ) async {
    await tester.pumpWidget(_week(passed: 0.25));
    await tester.pumpAndSettle();
    expect(_light(tester), closeTo(225, 0.01));

    await tester.pumpWidget(_week(passed: 0.75));
    await tester.pump(const Duration(milliseconds: 50));
    expect(_light(tester), inExclusiveRange(225, 275));
    await tester.pumpAndSettle();
    expect(_light(tester), closeTo(275, 0.01));
  });

  testWidgets('without animations the light is there at once', (tester) async {
    await tester.pumpWidget(_week(passed: 0.25, still: true));
    await tester.pumpWidget(_week(passed: 0.75, still: true));
    await tester.pump();
    expect(_light(tester), closeTo(275, 0.01));
  });

  testWidgets('a day on which something was done has ink on light', (
    tester,
  ) async {
    await tester.pumpWidget(_week());
    Color? ink(String number) {
      Color? found;
      tester.widget<Text>(find.textContaining(number)).textSpan!.visitChildren((
        span,
      ) {
        found ??= span.style?.color;
        return found == null;
      });
      return found;
    }

    expect(ink('21'), N77Style.night.onSignal);
    expect(ink('20'), N77Style.night.text);
  });

  testWidgets('the days run the other way where text does', (tester) async {
    await tester.pumpWidget(_week(direction: TextDirection.rtl));
    final first = tester.getCenter(find.textContaining('20').first);
    final last = tester.getCenter(find.textContaining('23').first);
    expect(first.dx, greaterThan(last.dx));
    expect(tester.takeException(), isNull);
  });
}
