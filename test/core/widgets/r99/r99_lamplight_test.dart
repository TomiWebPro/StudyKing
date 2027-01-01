import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_lamplight.dart';

void main() {
  Widget lamp({bool lit = true, bool still = false, bool shown = true}) =>
      MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: TickerMode(
          enabled: shown,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: R99Lamplight(lit: lit),
          ),
        ),
      );

  Finder picture() => find.descendant(
    of: find.byType(R99Lamplight),
    matching: find.byType(CustomPaint),
  );

  testWidgets('starts from the full lamp and breathes slowly', (tester) async {
    expect(R99Lamplight.breath(0), 0);
    var last = 0.0, most = 0.0;
    for (var i = 1; i < 1200; i++) {
      final now = R99Lamplight.breath(i / 15);
      expect(now, inInclusiveRange(0, 1));
      // No step that the eye could take for a flicker.
      expect((now - last).abs(), lessThan(0.035));
      last = now;
      if (now > most) most = now;
    }
    expect(most, greaterThan(0.85));

    await tester.pumpWidget(lamp());
    expect(picture(), paintsNothing);
    await tester.pump(const Duration(milliseconds: 3800));
    expect(picture(), paints..clipRect()..rect());
  });

  testWidgets('goes out by day without a jump', (tester) async {
    await tester.pumpWidget(lamp());
    await tester.pump(const Duration(milliseconds: 3800));
    await tester.pumpWidget(lamp(lit: false));
    await tester.pump(const Duration(milliseconds: 200));
    expect(picture(), paints..rect());
    await tester.pump(const Duration(seconds: 2));
    expect(picture(), paintsNothing);
    // Nothing is left that would wake the screen.
    await tester.pumpAndSettle();
  });

  testWidgets('rests out of sight and with reduced motion', (tester) async {
    await tester.pumpWidget(lamp(shown: false));
    await tester.pump(const Duration(seconds: 4));
    expect(picture(), paintsNothing);
    await tester.pumpWidget(lamp(still: true));
    await tester.pump(const Duration(seconds: 4));
    expect(picture(), paintsNothing);
    await tester.pumpAndSettle();
  });
}