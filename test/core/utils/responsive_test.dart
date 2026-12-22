import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/responsive.dart';

/// Evaluates [query] against a screen [width] wide.
Future<T> _at<T>(
  WidgetTester tester,
  double width,
  T Function(BuildContext context) query,
) async {
  late T value;
  await tester.pumpWidget(MediaQuery(
    data: MediaQueryData(size: Size(width, 800)),
    child: Builder(builder: (context) {
      value = query(context);
      return const SizedBox();
    }),
  ));
  return value;
}

/// One width inside each breakpoint: xs, sm, md, lg.
const _widths = [400.0, 700.0, 1000.0, 1400.0];

void main() {
  group('ScreenBreakpoint', () {
    test('has one flag per breakpoint', () {
      for (final bp in ScreenBreakpoint.values) {
        expect(
          [bp.isXs, bp.isSm, bp.isMd, bp.isLg],
          [for (final other in ScreenBreakpoint.values) other == bp],
        );
      }
    });

    test('groups xs and sm as mobile, md and lg as tablet', () {
      expect(ScreenBreakpoint.values.map((bp) => bp.isMobile),
          [true, true, false, false]);
      expect(ScreenBreakpoint.values.map((bp) => bp.isTablet),
          [false, false, true, true]);
    });
  });

  group('ResponsiveUtils', () {
    testWidgets('breakpointOf switches exactly at each limit', (tester) async {
      const expected = [
        (400.0, ScreenBreakpoint.xs),
        (599.0, ScreenBreakpoint.xs),
        (600.0, ScreenBreakpoint.sm),
        (839.0, ScreenBreakpoint.sm),
        (840.0, ScreenBreakpoint.md),
        (1199.0, ScreenBreakpoint.md),
        (1200.0, ScreenBreakpoint.lg),
      ];
      for (final (width, breakpoint) in expected) {
        expect(await _at(tester, width, ResponsiveUtils.breakpointOf),
            breakpoint,
            reason: 'width $width');
      }
    });

    void valuesPerBreakpoint<T>(
      String name,
      T Function(BuildContext context) query,
      List<T> expected,
    ) {
      testWidgets('$name per breakpoint', (tester) async {
        for (var i = 0; i < _widths.length; i++) {
          expect(await _at(tester, _widths[i], query), expected[i],
              reason: 'width ${_widths[i]}');
        }
      });
    }

    valuesPerBreakpoint('screenPadding', ResponsiveUtils.screenPadding, const [
      EdgeInsets.all(12),
      EdgeInsets.all(16),
      EdgeInsets.all(24),
      EdgeInsets.all(32),
    ]);
    valuesPerBreakpoint('listPadding', ResponsiveUtils.listPadding, const [
      EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      EdgeInsets.symmetric(horizontal: 32, vertical: 16),
    ]);
    valuesPerBreakpoint('cardPadding', ResponsiveUtils.cardPadding, const [
      EdgeInsets.all(12),
      EdgeInsets.all(16),
      EdgeInsets.all(20),
      EdgeInsets.all(20),
    ]);
    valuesPerBreakpoint('gridCrossAxisCount',
        ResponsiveUtils.gridCrossAxisCount, const [2, 2, 4, 4]);
    valuesPerBreakpoint('horizontalSpacing', ResponsiveUtils.horizontalSpacing,
        const <double>[8, 12, 16, 20]);
    valuesPerBreakpoint('verticalSpacing', ResponsiveUtils.verticalSpacing,
        const <double>[8, 12, 16, 20]);
    valuesPerBreakpoint('emptyStateIconSize',
        ResponsiveUtils.emptyStateIconSize, const <double>[64, 80, 96, 96]);

    testWidgets('the context getters delegate to ResponsiveUtils',
        (tester) async {
      final values = await _at(
        tester,
        700,
        (context) => [
          context.breakpoint,
          context.screenPadding,
          context.listPadding,
          context.cardPadding,
        ],
      );

      expect(values, const [
        ScreenBreakpoint.sm,
        EdgeInsets.all(16),
        EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        EdgeInsets.all(16),
      ]);
    });

    testWidgets('ensureMinTouchTarget gives its child a 48dp box',
        (tester) async {
      await tester.pumpWidget(Center(
        child: ResponsiveUtils.ensureMinTouchTarget(
          child: const SizedBox(width: 10, height: 10),
          onTap: () {},
        ),
      ));

      expect(
        tester.getSize(find.byType(Semantics).first),
        const Size.square(ResponsiveUtils.minTouchTarget),
      );
    });

    testWidgets('loaderInTouchTarget sizes the indicator inside 48dp',
        (tester) async {
      final widget =
          ResponsiveUtils.loaderInTouchTarget(size: 24, strokeWidth: 3);

      expect((widget as SizedBox).width, ResponsiveUtils.minTouchTarget);
      expect(((widget.child! as Center).child! as SizedBox).width, 24);
    });
  });
}