import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/n77_shapes.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';

const N77Style _style = N77Style.night;

Widget _app(
  Widget child, {
  bool still = false,
  double width = 320,
  TextDirection direction = TextDirection.ltr,
}) => MaterialApp(
  theme: AppTheme.city2077Theme(brightness: Brightness.dark),
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: still),
      child: Directionality(
        textDirection: direction,
        child: Scaffold(
          body: Center(
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    ),
  ),
);

Finder _paintOf(Type type) => find
    .descendant(of: find.byType(type), matching: find.byType(CustomPaint))
    .first;

void main() {
  testWidgets('a heading is one for a screen reader, and has a line', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(const N77Heading(style: _style, title: 'Recent sessions')),
    );
    expect(tester.getSemantics(find.text('Recent sessions')).headingLevel, 2);
    expect(
      _paintOf(N77Heading),
      paints
        ..path()
        ..rect(),
    );
    semantics.dispose();
  });

  testWidgets('a heading as wide as the page has no line', (tester) async {
    await tester.pumpWidget(
      _app(const N77Heading(style: _style, title: 'Today'), width: 104),
    );
    expect(tester.takeException(), isNull);
    expect(_paintOf(N77Heading), isNot(paints..path()));
  });

  testWidgets('a figure gets smaller before it is cut off', (tester) async {
    await tester.pumpWidget(
      _app(
        const N77Figure(
          style: _style,
          value: '1,234,567,890',
          label: 'Tokens',
          unit: 'this week',
        ),
        width: 140,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byType(FittedBox)).width,
      lessThanOrEqualTo(140),
    );
  });

  group('a row', () {
    Widget row({VoidCallback? onTap, bool enabled = true}) => N77Row(
      style: _style,
      title: 'Quick Practice',
      subtitle: const Text('Questions: 2'),
      enabled: enabled,
      onTap: onTap,
    );

    testWidgets('opens something and says so', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_app(row(onTap: () => taps++)));
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      await tester.tap(find.text('Quick Practice'));
      expect(taps, 1);
    });

    testWidgets('points the other way where text does', (tester) async {
      await tester.pumpWidget(
        _app(row(onTap: () {}), direction: TextDirection.rtl),
      );
      expect(find.byIcon(Icons.chevron_left), findsOneWidget);
    });

    testWidgets('that cannot do it has no arrow, but can say why', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(_app(row(onTap: () => taps++, enabled: false)));
      expect(find.byIcon(Icons.chevron_right), findsNothing);
      await tester.tap(find.text('Quick Practice'));
      expect(taps, 1);
    });

    testWidgets('shows where the keyboard is', (tester) async {
      await tester.pumpWidget(_app(row(onTap: () {})));
      BorderSide side() =>
          (tester
                      .widget<Material>(
                        find.descendant(
                          of: find.byType(N77Row),
                          matching: find.byType(Material),
                        ),
                      )
                      .shape!
                  as N77CutBorder)
              .side;
      expect(side().color, _style.line);
      Focus.of(tester.element(find.text('Quick Practice'))).requestFocus();
      await tester.pump();
      await tester.pump();
      expect(side().color, _style.focus);
      expect(side().width, 2);
    });
  });

  testWidgets('the row the page is for has a key, which does the same', (
    tester,
  ) async {
    for (final (width, below) in [(600.0, false), (300.0, true)]) {
      var taps = 0;
      await tester.pumpWidget(
        _app(
          N77Row(
            style: _style,
            title: 'Spaced Repetition',
            subtitle: const Text('8 due'),
            action: 'Start',
            onTap: () => taps++,
          ),
          width: width,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.chevron_right), findsNothing);
      final key = tester.getRect(find.byType(FilledButton));
      final title = tester.getRect(find.text('Spaced Repetition'));
      expect(key.top > title.bottom, below, reason: '$width wide');
      await tester.tap(find.text('Start'));
      expect(taps, 1);
    }
  });

  testWidgets('small figures are told one by one', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        const N77Strip(
          style: _style,
          items: [('This Week', '25'), ('Subjects', '2')],
        ),
      ),
    );
    expect(find.bySemanticsLabel(RegExp(r'^This Week\s+25$')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^Subjects\s+2$')), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the main key is at the left, and as wide as a phone', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    for (final (window, width) in [(1200.0, N77Key.width), (375.0, 375.0)]) {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = Size(window, 800);
      await tester.pumpWidget(
        _app(
          N77Key(
            child: FilledButton(onPressed: () {}, child: const Text('Go')),
          ),
          width: math.min(window, 700),
        ),
      );
      final key = tester.getRect(find.byType(FilledButton));
      expect(key.width, width);
      expect(key.left, tester.getRect(find.byType(N77Key)).left);
    }
  });

  testWidgets('a key and a bar stay as wide as they are in other interfaces', (
    tester,
  ) async {
    const line = LinearProgressIndicator(value: 0.5);
    for (final (theme, city) in [
      (AppTheme.lightTheme(), false),
      (AppTheme.city2077Theme(brightness: Brightness.light), true),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  N77Bar.or(context, line),
                  N77Key.or(
                    context,
                    FilledButton(onPressed: () {}, child: const Text('Go')),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final bar = tester.getRect(find.byType(LinearProgressIndicator));
      final key = tester.getRect(find.byType(FilledButton));
      expect(bar.width, city ? lessThan(790) : 800);
      expect(key.width, city ? N77Key.width : 800);
    }
  });

  testWidgets('waiting moves, and rests where nothing may move', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const N77Pulse(color: Colors.cyan)));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpWidget(
      _app(const N77Pulse(color: Colors.cyan), still: true),
    );
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
    expect(
      _paintOf(N77Pulse),
      paints
        ..path()
        ..path()
        ..path()
        ..path(),
    );
  });

  testWidgets('the frame of a clock has one mark for each minute', (
    tester,
  ) async {
    Future<(int, int)> marks(double progress) async {
      await tester.pumpWidget(
        _app(
          AspectRatio(
            aspectRatio: 1,
            child: N77CountFrame(
              style: _style,
              progress: progress,
              color: _style.signal,
            ),
          ),
        ),
      );
      var gone = 0, left = 0;
      expect(
        _paintOf(N77CountFrame),
        paints..everything((method, arguments) {
          if (method == #drawPath) {
            (arguments.last as Paint).strokeWidth < 6 ? gone++ : left++;
          }
          return true;
        }),
      );
      return (gone, left);
    }

    expect(await marks(0), (0, 60));
    expect(await marks(0.25), (15, 45));
    expect(await marks(1), (60, 0));
  });

  testWidgets('a tally lights one mark for each right answer', (tester) async {
    Future<(int, int)> marks(int filled, int count) async {
      await tester.pumpWidget(
        _app(N77Tally(style: _style, filled: filled, count: count)),
      );
      var lit = 0, all = 0;
      expect(
        _paintOf(N77Tally),
        paints..everything((method, arguments) {
          if (method == #drawPath) {
            all++;
            if ((arguments.last as Paint).style == PaintingStyle.fill) lit++;
          }
          return true;
        }),
      );
      return (lit, all);
    }

    expect(await marks(7, 10), (7, 10));
    expect(await marks(100, 200), (30, N77Tally.most));

    await tester.pumpWidget(
      _app(const N77Tally(style: _style, filled: 0, count: 0)),
    );
    expect(
      find.descendant(
        of: find.byType(N77Tally),
        matching: find.byType(CustomPaint),
      ),
      findsNothing,
    );
  });
}
