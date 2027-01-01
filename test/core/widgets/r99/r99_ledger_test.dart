import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/metric_card.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';
import 'package:studyking/core/widgets/r99/r99_print.dart';

const _style = R99Style.night;

Widget _app(
  Widget child, {
  ThemeData? theme,
  double textScale = 1,
  TextDirection direction = TextDirection.ltr,
  bool still = true,
}) => MaterialApp(
  theme: theme ?? AppTheme.archive1999Theme(brightness: Brightness.dark),
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: still,
        textScaler: TextScaler.linear(textScale),
      ),
      child: Directionality(
        textDirection: direction,
        child: Scaffold(body: child),
      ),
    ),
  ),
);

void main() {
  group('R99LedgerRow', () {
    testWidgets('is numbered and opens its entry', (tester) async {
      var opened = 0;
      await tester.pumpWidget(
        _app(
          R99LedgerRow(
            style: _style,
            order: 3,
            title: 'Physics',
            subtitle: const Text('12 sessions'),
            cloth: Colors.blue,
            onTap: () => opened++,
          ),
        ),
      );

      expect(find.text('03/'), findsOneWidget);
      expect(find.byType(R99Spine), findsOneWidget);
      expect(find.byType(R99Chevrons), findsOneWidget);
      await tester.tap(find.text('Physics'));
      expect(opened, 1);
      expect(
        tester.getSize(find.byType(R99LedgerRow)).height,
        greaterThanOrEqualTo(48),
      );
    });

    testWidgets('a plain fact promises no page behind it', (tester) async {
      await tester.pumpWidget(
        _app(
          const R99LedgerRow(
            style: _style,
            title: 'Total',
            trailing: Text('10'),
            dense: true,
          ),
        ),
      );

      expect(find.byType(R99Chevrons), findsNothing);
      // The figure ends where the line ends.
      expect(
        tester.getRect(find.text('10')).right,
        tester.getRect(find.byType(R99LedgerRow)).right,
      );
    });

    testWidgets('keeps its number out of the spoken label', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        _app(
          R99LedgerRow(style: _style, order: 1, title: 'Physics', onTap: () {}),
        ),
      );
      expect(
        tester.getSemantics(find.text('Physics')).label,
        isNot(contains('01')),
      );
      handle.dispose();
    });

    for (final direction in TextDirection.values) {
      testWidgets('fits 320px at double text size, ${direction.name}', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 700);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          _app(
            textScale: 2,
            direction: direction,
            SingleChildScrollView(
              child: R99LedgerRow(
                style: _style,
                order: 12,
                icon: Icons.schedule,
                title: 'Repaso espaciado de temas anteriores',
                subtitle: const Text('Sin repasos programados para hoy'),
                trailing: const Text('99'),
                onTap: () {},
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        // The name gets the width; its ornaments give way.
        expect(find.text('12/'), findsNothing);
        expect(find.byIcon(Icons.schedule), findsNothing);
      });
    }
  });

  group('R99Figure', () {
    testWidgets('takes the place of a metric card', (tester) async {
      final handle = tester.ensureSemantics();
      const card = MetricCard(
        icon: Icons.timer,
        value: '12.5',
        unit: 'h',
        label: 'Study Time',
        accent: Colors.blue,
      );
      await tester.pumpWidget(_app(card));

      expect(find.byType(R99Figure), findsOneWidget);
      expect(find.byIcon(Icons.timer), findsNothing);
      expect(
        tester.getSemantics(find.byType(MetricCard)).label,
        'Study Time 12.5h',
      );

      await tester.pumpWidget(_app(card, theme: AppTheme.lightTheme()));
      await tester.pumpAndSettle();
      expect(find.byType(R99Figure), findsNothing);
      expect(find.byIcon(Icons.timer), findsOneWidget);
      handle.dispose();
    });

    testWidgets('shrinks a value that is too long instead of cutting it', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          const Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 90,
              child: R99Figure(
                style: _style,
                value: '1.234.567 preguntas',
                label: 'Total',
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(find.textContaining('1.234.567')).width,
        lessThanOrEqualTo(90),
      );
    });
  });

  testWidgets('a stamp and a count ring speak through their neighbours', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        const Row(
          children: [
            R99Stamp(style: _style, value: '7/10', date: '22 . 12 . 26'),
            SizedBox.square(
              dimension: 200,
              child: R99CountRing(
                style: _style,
                progress: 1.4,
                color: Colors.red,
                child: Center(child: Text('16:00')),
              ),
            ),
          ],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('7/10'), findsOneWidget);
    expect(find.bySemanticsLabel('7/10'), findsNothing);
    expect(find.bySemanticsLabel('16:00'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the stamp comes down after the page and then rests', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        still: false,
        const R99Stamp(style: _style, value: '7/10', date: '22 . 12 . 26'),
      ),
    );
    double opacity() => tester
        .widget<Opacity>(
          find.descendant(
            of: find.byType(R99Stamp),
            matching: find.byType(Opacity),
          ),
        )
        .opacity;
    await tester.pump(const Duration(milliseconds: 200));
    expect(opacity(), 0);
    await tester.pumpAndSettle();
    expect(opacity(), 1);
  });
}
