import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/n77/n77_carry.dart';

/// Two pages with the same figure in different places.
class _Pages extends StatefulWidget {
  const _Pages({this.other = 'due'});

  final Object? other;

  @override
  State<_Pages> createState() => _PagesState();
}

class _PagesState extends State<_Pages> with SingleTickerProviderStateMixin {
  late final N77Carry carry = N77Carry(this);

  @override
  void dispose() {
    carry.dispose();
    super.dispose();
  }

  Widget _page(int page, Object? tag, Offset at, String value) => N77CarryPage(
    carry: carry,
    page: page,
    child: Stack(
      children: [
        Positioned(
          left: at.dx,
          top: at.dy,
          child: N77Token(key: ValueKey(page), tag: tag, child: Text(value)),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: N77CarryPainter(carry),
    child: Stack(
      children: [
        _page(0, 'due', const Offset(20, 20), '8'),
        _page(1, widget.other, const Offset(400, 300), '8 due'),
      ],
    ),
  );
}

Future<_PagesState> _open(WidgetTester tester, {Object? other = 'due'}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.city2077Theme(brightness: Brightness.dark),
      home: _Pages(other: other),
    ),
  );
  return tester.state(find.byType(_Pages));
}

double _seen(WidgetTester tester, int page) => tester
    .widget<Opacity>(
      find.descendant(
        of: find.byKey(ValueKey(page)),
        matching: find.byType(Opacity),
      ),
    )
    .opacity;

class _Carrier extends StatefulWidget {
  const _Carrier({
    required this.pages,
    required this.onCarry,
    this.off = Offset.zero,
  });

  /// How far the second page is from its place.
  final Offset off;
  final List<Widget> pages;
  final ValueChanged<N77Carry> onCarry;

  @override
  State<_Carrier> createState() => _CarrierState();
}

class _CarrierState extends State<_Carrier>
    with SingleTickerProviderStateMixin {
  late final N77Carry carry = N77Carry(this);

  @override
  void initState() {
    super.initState();
    widget.onCarry(carry);
  }

  @override
  void dispose() {
    carry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      for (final (index, page) in widget.pages.indexed)
        Transform.translate(
          offset: index == 1 ? widget.off : Offset.zero,
          child: N77CarryPage(
            carry: carry,
            page: index,
            child: Stack(children: [page]),
          ),
        ),
    ],
  );
}

/// Notes where words are written.
class _Letters extends TestRecordingCanvas {
  Iterable<Offset> get at sync* {
    final moved = [Offset.zero];
    var now = Offset.zero;
    var scale = 1.0;
    final scales = [1.0];
    for (final call in invocations) {
      final RecordedInvocation(:invocation) = call;
      switch (invocation.memberName) {
        case #save || #saveLayer:
          moved.add(now);
          scales.add(scale);
        case #restore:
          now = moved.removeLast();
          scale = scales.removeLast();
        case #translate:
          now +=
              Offset(
                (invocation.positionalArguments[0] as num).toDouble(),
                (invocation.positionalArguments[1] as num).toDouble(),
              ) *
              scale;
        case #scale:
          scale *= (invocation.positionalArguments[0] as num).toDouble();
        case #drawParagraph:
          yield now + (invocation.positionalArguments[1] as Offset) * scale;
      }
    }
  }
}

void main() {
  testWidgets('what is on both pages goes from one to the other', (
    tester,
  ) async {
    final pages = await _open(tester);
    final box = tester.renderObject<RenderBox>(find.byType(_Pages));
    pages.carry.start(0, 1, box);
    await tester.pump();
    expect(pages.carry.isEmpty, isFalse);
    expect(_seen(tester, 0), 0, reason: 'it is under way');
    expect(_seen(tester, 1), 0);
    await tester.pump(N77Carry.way ~/ 2);
    expect(tester.takeException(), isNull);

    // Wanted back before it is there.
    pages.carry.start(1, 0, box);
    await tester.pump(N77Carry.way ~/ 2);
    expect(pages.carry.isEmpty, isFalse);

    await tester.pumpAndSettle();
    expect(pages.carry.isEmpty, isTrue);
    expect(_seen(tester, 0), 1);
    expect(_seen(tester, 1), 1);
  });

  testWidgets('a word keeps its place from the edge of its plate', (
    tester,
  ) async {
    // On the second page the same label is much wider than its word.
    Widget page(int page, Rect at, {required bool wide}) => Positioned.fromRect(
      rect: at,
      child: N77Token(
        key: ValueKey(page),
        tag: 'plate',
        child: Row(
          children: [
            if (wide)
              const Expanded(
                child: Text('Accuracy', style: TextStyle(fontSize: 12)),
              )
            else
              const Text('Accuracy', style: TextStyle(fontSize: 12)),
          ],
        ),
      ),
    );
    late N77Carry carry;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.city2077Theme(brightness: Brightness.dark),
        home: _Carrier(
          onCarry: (made) => carry = made,
          pages: [
            page(0, const Rect.fromLTWH(20, 20, 120, 40), wide: false),
            page(1, const Rect.fromLTWH(20, 220, 400, 40), wide: true),
          ],
        ),
      ),
    );
    carry.start(0, 1, tester.renderObject<RenderBox>(find.byType(_Carrier)));
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await tester.pump(N77Carry.way ~/ 8);
      final canvas = _Letters();
      N77CarryPainter(carry).paint(canvas, const Size(800, 600));
      expect(canvas.at.single.dx, closeTo(20, 1), reason: 'step $i');
      expect(canvas.at.single.dy, inExclusiveRange(20, 240));
    }
    await tester.pumpAndSettle();
    expect(carry.isEmpty, isTrue);
  });

  testWidgets(
    'it goes along with a sheet from the side, and waits for one from '
    'below',
    (tester) async {
      for (final off in [const Offset(200, 0), const Offset(0, 300)]) {
        late N77Carry carry;
        Widget page(int page, double top) => Positioned(
          left: 20,
          top: top,
          child: N77Token(
            key: ValueKey(page),
            tag: 'act',
            child: const Text('Start', style: TextStyle(fontSize: 12)),
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(off),
            theme: AppTheme.city2077Theme(brightness: Brightness.dark),
            home: _Carrier(
              off: off,
              onCarry: (made) => carry = made,
              pages: [page(0, 100), page(1, 114)],
            ),
          ),
        );
        carry.start(
          0,
          1,
          tester.renderObject<RenderBox>(find.byType(_Carrier)),
        );
        await tester.pump();
        var right = 0.0;
        for (var i = 0; i < 6; i++) {
          await tester.pump(N77Carry.way ~/ 8);
          final canvas = _Letters();
          N77CarryPainter(carry).paint(canvas, const Size(800, 600));
          expect(canvas.at.single.dy, inInclusiveRange(99, 115));
          right = canvas.at.single.dx;
        }
        expect(right, off.dx > 0 ? greaterThan(150) : closeTo(20, 1));
        await tester.pumpAndSettle();
        expect(carry.isEmpty, isTrue);
      }
    },
  );

  testWidgets('what is on one page only stays where it is', (tester) async {
    for (final other in ['streak', null]) {
      final pages = await _open(tester, other: other);
      final box = tester.renderObject<RenderBox>(find.byType(_Pages));
      pages.carry.start(0, 1, box);
      await tester.pump();
      expect(pages.carry.isEmpty, isTrue);
      expect(_seen(tester, 0), 1);
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('can be broken off, and nothing is missing then', (tester) async {
    final pages = await _open(tester);
    pages.carry.start(
      0,
      1,
      tester.renderObject<RenderBox>(find.byType(_Pages)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    pages.carry.clear();
    await tester.pump();
    expect(_seen(tester, 0), 1);
    expect(_seen(tester, 1), 1);
    expect(tester.hasRunningAnimations, isFalse);
  });
}
