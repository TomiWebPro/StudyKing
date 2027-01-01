import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/n77/n77_wipe.dart';

class _Counter extends StatefulWidget {
  const _Counter();

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int _taps = 0;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => setState(() => _taps++),
    child: Text('taps $_taps', textDirection: TextDirection.ltr),
  );
}

Widget _wipe(
  double t, {
  bool forward = true,
  bool away = false,
  double slide = N77Wipe.shift,
  double? end,
}) => Center(
  child: SizedBox(
    width: 400,
    height: 300,
    child: N77Wipe(
      style: N77Style.night,
      t: t,
      forward: forward,
      away: away,
      slide: slide,
      end: end,
      child: const _Counter(),
    ),
  ),
);

/// Whether the page shows [at] this place of it.
bool _shows(WidgetTester tester, Offset at) {
  final clip = tester.widget<ClipPath>(find.byType(ClipPath));
  return clip.clipBehavior == Clip.none ||
      clip.clipper!.getClip(const Size(400, 300)).contains(at);
}

void main() {
  const left = Offset(4, 150), right = Offset(396, 150);

  testWidgets('a page comes from the side the edge starts at', (tester) async {
    await tester.pumpWidget(_wipe(0.5));
    expect(_shows(tester, left), isTrue);
    expect(_shows(tester, right), isFalse);

    await tester.pumpWidget(_wipe(0.5, forward: false));
    expect(_shows(tester, left), isFalse);
    expect(_shows(tester, right), isTrue);
  });

  testWidgets('a page that goes is taken off in the same way', (tester) async {
    await tester.pumpWidget(_wipe(0.5, away: true));
    expect(_shows(tester, left), isFalse);
    expect(_shows(tester, right), isTrue);
  });

  testWidgets('two pages keep apart at the light', (tester) async {
    Future<double> edge({required bool away}) async {
      await tester.pumpWidget(_wipe(0.5, away: away));
      return [for (var x = 0.0; x < 400; x++) x]
          .where((x) => _shows(tester, Offset(x, 150)))
          .reduce(away ? math.min : math.max);
    }

    final comes = await edge(away: false), goes = await edge(away: true);
    expect(goes - comes, closeTo(2 * N77Wipe.gap, 2));
  });

  testWidgets('the line does not leave the sheet', (tester) async {
    for (final end in [null, 180.0]) {
      await tester.pumpWidget(_wipe(0.5, end: end));
      expect(
        find.descendant(
          of: find.byType(N77Wipe),
          matching: find.byType(CustomPaint),
        ),
        paints
          ..clipRect(rect: Rect.fromLTRB(0, 0, 400, end ?? 300))
          ..line()
          ..line(),
      );
    }
  });

  testWidgets('at the ends it is all there, or nothing of it', (tester) async {
    for (final (t, away, shown) in [
      (0.0, false, false),
      (1.0, false, true),
      (0.0, true, true),
      (1.0, true, false),
    ]) {
      await tester.pumpWidget(_wipe(t, away: away));
      expect(_shows(tester, left), shown, reason: 't $t, away $away');
      expect(_shows(tester, right), shown, reason: 't $t, away $away');
    }
  });

  testWidgets('the page slides the last bit and keeps its state', (
    tester,
  ) async {
    await tester.pumpWidget(_wipe(1));
    final rest = tester.getTopLeft(find.byType(_Counter));
    await tester.tap(find.byType(_Counter));

    await tester.pumpWidget(_wipe(0.75));
    expect(
      tester.getTopLeft(find.byType(_Counter)).dx,
      closeTo(rest.dx - N77Wipe.shift / 4, 1e-6),
    );
    expect(find.text('taps 1'), findsOneWidget);

    await tester.pumpWidget(_wipe(0.75, slide: 0));
    expect(tester.getTopLeft(find.byType(_Counter)), rest);
  });
}
