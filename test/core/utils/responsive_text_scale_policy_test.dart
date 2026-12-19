import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/responsive.dart';

void main() {
  group('TextScaleRole policy', () {
    test('caps are the documented role maxima', () {
      expect(TextScaleRole.icon.maxScaleFactor, 1.5);
      expect(TextScaleRole.label.maxScaleFactor, 1.35);
      expect(TextScaleRole.body.maxScaleFactor, 2.0);
    });

    testWidgets('scaleFor grows with text up to the role cap', (tester) async {
      final context = await _pumpContext(tester, scale: 2.0);

      expect(ResponsiveUtils.scaleFor(context, TextScaleRole.icon, 36), 54);
      expect(
        ResponsiveUtils.scaleFor(context, TextScaleRole.label, 14),
        closeTo(18.9, 1e-9),
      );
      expect(ResponsiveUtils.scaleFor(context, TextScaleRole.body, 16), 32);
    });

    testWidgets('scaleFor never shrinks below the 1.0x size', (tester) async {
      final context = await _pumpContext(tester, scale: 0.8);

      expect(ResponsiveUtils.scaleFor(context, TextScaleRole.icon, 36), 36);
    });

    testWidgets('iconSize delegates to the icon role', (tester) async {
      final context = await _pumpContext(tester, scale: 2.0);

      expect(
        ResponsiveUtils.iconSize(context, 24),
        ResponsiveUtils.scaleFor(context, TextScaleRole.icon, 24),
      );
      expect(ResponsiveUtils.iconSize(context, 24), 36);
    });

    testWidgets(
      'loadingSize keeps the breakpoint base and follows the icon cap',
      (tester) async {
        final phone = await _pumpContext(tester, scale: 1.0);
        expect(ResponsiveUtils.loadingSize(phone), 36);

        final phoneLarge = await _pumpContext(tester, scale: 2.0);
        expect(ResponsiveUtils.loadingSize(phoneLarge), 54);

        final desktop = await _pumpContext(
          tester,
          scale: 1.0,
          size: const Size(1200, 800),
        );
        expect(ResponsiveUtils.loadingSize(desktop), 48);

        final desktopLarge = await _pumpContext(
          tester,
          scale: 2.0,
          size: const Size(1200, 800),
        );
        expect(ResponsiveUtils.loadingSize(desktopLarge), 72);
      },
    );

    testWidgets('withTextScaleRole caps descendant text', (tester) async {
      late BuildContext captured;
      await tester.pumpWidget(
        _harness(
          scale: 2.0,
          child: ResponsiveUtils.withTextScaleRole(
            TextScaleRole.label,
            Builder(
              builder: (context) {
                captured = context;
                return const SizedBox();
              },
            ),
          ),
        ),
      );

      expect(MediaQuery.textScalerOf(captured).scale(10), closeTo(13.5, 1e-9));
    });
  });
}

Widget _harness({
  required double scale,
  Size size = const Size(375, 800),
  required Widget child,
}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
      child: Scaffold(body: child),
    ),
  );
}

Future<BuildContext> _pumpContext(
  WidgetTester tester, {
  required double scale,
  Size size = const Size(375, 800),
}) async {
  late BuildContext captured;
  await tester.pumpWidget(
    _harness(
      scale: scale,
      size: size,
      child: Builder(
        builder: (context) {
          captured = context;
          return const SizedBox();
        },
      ),
    ),
  );
  return captured;
}
