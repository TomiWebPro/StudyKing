import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_print.dart';

Widget _app(Widget child, {bool still = true}) => MaterialApp(
  theme: AppTheme.archive1999Theme(brightness: Brightness.dark),
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: still),
      child: Scaffold(body: Center(child: child)),
    ),
  ),
);

void main() {
  testWidgets('the ticket says what it does and nothing of its print', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var used = 0;
    await tester.pumpWidget(
      _app(
        R99Ticket(
          style: R99Style.night,
          label: 'Start Practice',
          note: '3 reviews due',
          number: '0356',
          stamp: '22 . 12 . 26',
          onTap: () => used++,
        ),
      ),
    );

    expect(
      tester.getSemantics(find.byType(R99Ticket)),
      isSemantics(
        label: 'Start Practice\n3 reviews due',
        isButton: true,
        hasTapAction: true,
      ),
    );
    await tester.tap(find.byType(R99Ticket));
    expect(used, 1);
    handle.dispose();
  });

  testWidgets('a used ticket is torn and is whole again later', (tester) async {
    var used = 0;
    await tester.pumpWidget(
      _app(
        R99Ticket(
          style: R99Style.night,
          label: 'Start Practice',
          number: '0356',
          stamp: '22 . 12 . 26',
          onTap: () => used++,
        ),
        still: false,
      ),
    );
    await tester.tap(find.byType(R99Ticket));
    // A second tap on the way is the same ticket.
    await tester.tap(find.byType(R99Ticket));
    await tester.pump();
    expect(used, 0);
    await tester.pump(const Duration(milliseconds: 130));
    expect(used, 1, reason: 'the way is open when the stub is off');
    await tester.pumpAndSettle();
    expect(used, 1);

    await tester.tap(find.byType(R99Ticket));
    await tester.pumpAndSettle();
    expect(used, 2);
  });

  testWidgets('a poster title is read as one line', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        const R99PosterTitle(
          style: R99Style.night,
          text: 'Before the rain stops',
          size: 60,
          headingLevel: 1,
        ),
      ),
    );
    final node = tester.getSemantics(
      find.bySemanticsLabel('Before the rain stops'),
    );
    expect(node.headingLevel, 1);
    handle.dispose();
  });

  testWidgets('a star link is large enough and follows a tap', (tester) async {
    var opened = 0;
    await tester.pumpWidget(
      _app(
        R99StarLink(
          style: R99Style.night,
          label: 'Focus',
          onTap: () => opened++,
        ),
      ),
    );
    await tester.tap(find.text('Focus'));
    expect(opened, 1);
    expect(tester.getSize(find.byType(R99StarLink)).height, greaterThan(44));
  });

  testWidgets('lines arrive one after the other, or are simply there', (
    tester,
  ) async {
    const lines = Column(
      children: [
        R99Enter(order: 0, child: Text('first')),
        R99Enter(order: 4, child: Text('last')),
      ],
    );
    double opacity(String text) => tester
        .widget<Opacity>(
          find.ancestor(of: find.text(text), matching: find.byType(Opacity)),
        )
        .opacity;
    await tester.pumpWidget(_app(lines, still: false));
    // They wait for the light, which here is there after one frame.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(opacity('first'), greaterThan(0.5));
    expect(opacity('last'), 0);
    await tester.pumpAndSettle();
    expect(opacity('last'), 1);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(_app(lines));
    expect(find.byType(Opacity), findsNothing);
  });

  testWidgets('the week ruler shows all seven days', (tester) async {
    await tester.pumpWidget(
      _app(
        R99WeekRuler(
          style: R99Style.night,
          today: 2,
          days: [
            for (var i = 0; i < 7; i++)
              R99RulerDay(label: 'D$i', number: '${20 + i}', active: i == 1),
          ],
        ),
      ),
    );
    for (var i = 0; i < 7; i++) {
      expect(find.text('${20 + i}'), findsOneWidget);
    }
    expect(
      tester.widget<Text>(find.text('22')).style!.color,
      R99Style.night.accentText,
    );
  });

  testWidgets('the mark goes on with the day, and over midnight', (
    tester,
  ) async {
    Widget week(int today, double passed, {int first = 20}) => _app(
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 700,
          child: R99WeekRuler(
            style: R99Style.night,
            today: today,
            passed: passed,
            days: [
              for (var i = 0; i < 7; i++)
                R99RulerDay(
                  label: 'D$i',
                  number: '${first + i}',
                  active: false,
                ),
            ],
          ),
        ),
      ),
      still: false,
    );
    final ruler = find.descendant(
      of: find.byType(R99WeekRuler),
      matching: find.byType(CustomPaint),
    );
    // The mark is a ring with a dot in it.
    void marksAt(double x) => expect(
      tester.renderObject(ruler),
      paints
        ..circle(x: x)
        ..circle(x: x),
    );

    await tester.pumpWidget(week(2, 0));
    marksAt(200);
    await tester.pumpWidget(week(2, 0.5));
    await tester.pumpAndSettle();
    marksAt(250);
    await tester.pumpWidget(week(2, 0.99));
    await tester.pumpAndSettle();
    marksAt(299);
    // Midnight is no jump to the next number, but one more small step.
    await tester.pumpWidget(week(3, 0));
    await tester.pumpAndSettle();
    marksAt(300);

    // It never leaves the ruler, and in a new week it does not run back.
    await tester.pumpWidget(week(6, 0.999));
    await tester.pumpAndSettle();
    marksAt(692);
    await tester.pumpWidget(week(0, 0, first: 27));
    marksAt(8);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('the poster title follows the text size of the student (#4218)', (
    tester,
  ) async {
    Future<double> height(double scale, {double width = 343}) async {
      await tester.pumpWidget(
        _app(
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: const R99PosterTitle(
                  style: R99Style.night,
                  text: 'Rain',
                  size: 40,
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      return tester.getSize(find.text('Rain', findRichText: true)).height;
    }

    final heights = [
      for (final scale in [1.0, 1.5, 2.0]) await height(scale),
    ];
    expect(heights[1] / heights[0], closeTo(1.5, 0.05));
    expect(heights[2] / heights[0], closeTo(2, 0.05));
    // No word is broken: it grows as far as it stands on one line.
    expect(await height(2, width: 200), lessThan(heights[2]));
  });

  testWidgets('the week ruler follows it too, with initials where it is tight '
      '(#4242)', (tester) async {
    Future<void> show(double scale) => tester.pumpWidget(
      _app(
        SizedBox(
          width: 288,
          child: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: R99WeekRuler(
              style: R99Style.night,
              today: 2,
              days: [
                for (final (i, label) in const [
                  'Mon',
                  'Tue',
                  'Wed',
                  'Thu',
                  'Fri',
                  'Sat',
                  'Sun',
                ].indexed)
                  R99RulerDay(
                    label: label,
                    initial: label[0],
                    number: '${20 + i}',
                    active: false,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await show(1);
    expect(find.text('Wed'), findsOneWidget);
    final small = tester.getSize(find.text('22')).height;
    await show(2);
    expect(find.text('Wed'), findsNothing);
    expect(find.text('W'), findsOneWidget);
    expect(tester.getSize(find.text('22')).height, closeTo(small * 2, 2));
    expect(tester.takeException(), isNull);
  });
}
