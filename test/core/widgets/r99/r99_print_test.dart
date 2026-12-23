import 'package:flutter/material.dart';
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
}
