import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';
import 'package:studyking/core/widgets/n77/n77_turn.dart';
import 'package:studyking/core/widgets/n77/n77_wipe.dart';

/// Four pages: the first is the one on the wall.
class _Pages extends StatefulWidget {
  const _Pages();

  @override
  State<_Pages> createState() => _PagesState();
}

class _PagesState extends State<_Pages> with TickerProviderStateMixin {
  late final N77Turn turn = N77Turn(this, page: 1, cover: 0);

  @override
  void dispose() {
    turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      for (var page = 0; page < 4; page++)
        Positioned.fill(
          child: N77Leaf(
            key: ValueKey(page),
            turn: turn,
            page: page,
            from: 0,
            wall: page == 0,
            child: Text('page $page'),
          ),
        ),
    ],
  );
}

Future<N77Turn> _open(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.city2077Theme(brightness: Brightness.dark),
      home: const _Pages(),
    ),
  );
  return tester.state<_PagesState>(find.byType(_Pages)).turn;
}

N77Wipe _wipe(WidgetTester tester, int page) => tester.widget(
  find.descendant(
    of: find.byKey(ValueKey(page)),
    matching: find.byType(N77Wipe),
  ),
);

void main() {
  testWidgets('one edge takes a page off and puts the next one on', (
    tester,
  ) async {
    final turn = await _open(tester);
    expect(turn.shown, {1});
    expect(turn.edgeOf(1), isNull, reason: 'it is all there');

    turn.go(3, null);
    await tester.pump();
    await tester.pump(N77Turn.wipe ~/ 2);
    expect(turn.shown, {1, 3});
    final old = _wipe(tester, 1), next = _wipe(tester, 3);
    expect(old.away, isTrue);
    expect(next.away, isFalse);
    expect(old.t, next.t, reason: 'one ends where the other begins');
    expect(old.t, inExclusiveRange(0, 1));
    expect(next.forward, isTrue);
    expect(next.style, isNotNull);
    expect(old.style, isNull, reason: 'one line of light is enough');

    await tester.pumpAndSettle();
    expect(turn.shown, {3});
    expect(_wipe(tester, 3).t, 1);

    turn.go(2, null);
    await tester.pump();
    await tester.pump(N77Turn.wipe ~/ 2);
    expect(_wipe(tester, 2).forward, isFalse, reason: 'back to one before');
    await tester.pumpAndSettle();
  });

  testWidgets('the edge turns round when the old page is wanted again', (
    tester,
  ) async {
    final turn = await _open(tester);
    turn.go(3, null);
    await tester.pump();
    await tester.pump(N77Turn.wipe * 0.4);
    final before = turn.edgeOf(3)!.t;
    turn.go(1, null);
    expect(turn.page, 1);
    expect(turn.edgeOf(1)!.t, closeTo(1 - before, 0.001), reason: 'no jump');
    expect(turn.edgeOf(1)!.away, isFalse);
    expect(turn.edgeOf(3)!.away, isTrue);
    await tester.pumpAndSettle();
    expect(turn.shown, {1});
  });

  testWidgets('a third page takes the place of one that has hardly come', (
    tester,
  ) async {
    final turn = await _open(tester);
    turn.go(2, null);
    await tester.pump();
    await tester.pump(N77Turn.wipe * 0.1);
    turn.go(3, null);
    expect(turn.shown, {1, 3});
    await tester.pump();
    await tester.pump(N77Turn.wipe * 0.5);
    turn.go(2, null);
    expect(turn.shown, {2, 3}, reason: 'this one was already there');
    await tester.pumpAndSettle();
    expect(turn.shown, {2});
  });

  testWidgets('to the wall a page goes with the sheet it lies on', (
    tester,
  ) async {
    final turn = await _open(tester);
    final stand = ValueNotifier<N77Stand?>((
      camera: 1,
      sheet: 1,
      end: 940,
      frame: Rect.zero,
    ));
    addTearDown(stand.dispose);
    turn
      ..stand = stand
      ..go(0, null);
    await tester.pump();
    await tester.pump(N77Turn.returning);
    expect(turn.shown, {0, 1}, reason: 'the sheet has not left yet');
    expect(turn.edgeOf(1), isNull, reason: 'nothing wipes it');
    stand.value = (camera: 0.2, sheet: 0, end: 940, frame: Rect.zero);
    expect(turn.shown, {0});
    await tester.pumpAndSettle();
  });

  testWidgets('without a room to move, or without a move, it is there', (
    tester,
  ) async {
    final turn = await _open(tester);
    turn.go(0, null);
    expect(turn.shown, {0});
    await tester.pumpAndSettle();
    expect(turn.edgeOf(0), isNull);

    turn.jump(2);
    expect(turn.shown, {2});
    expect(turn.edgeOf(2), isNull);
    expect(tester.hasRunningAnimations, isFalse);

    turn.cover = null;
    expect(turn.shown, {2});
    turn.cover = 2;
    expect(turn.shown, {2});
    expect(turn.edgeOf(2), isNull);
  });
}
