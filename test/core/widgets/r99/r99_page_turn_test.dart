import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/n77/n77_turn.dart';
import 'package:studyking/core/widgets/r99/r99_page_turn.dart';

class _Counter extends StatefulWidget {
  const _Counter();

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int _taps = 0;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => setState(() => _taps++),
    child: Text('taps $_taps on ${R99PageTurn.pageOf(context)}'),
  );
}

Widget _page(int? page, {bool still = false, int? cover, bool city = false}) =>
    MaterialApp(
      theme: city
          ? AppTheme.city2077Theme(brightness: Brightness.dark)
          : AppTheme.archive1999Theme(brightness: Brightness.dark),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: Scaffold(
            body: R99PageTurn(
              page: page,
              cover: cover,
              child: const _Counter(),
            ),
          ),
        ),
      ),
    );

double _opacity(WidgetTester tester) => tester
    .widget<FadeTransition>(
      find.descendant(
        of: find.byType(R99PageTurn),
        matching: find.byType(FadeTransition),
      ),
    )
    .opacity
    .value;

Matrix4 _leaf(WidgetTester tester) => tester
    .widget<Transform>(
      find
          .descendant(
            of: find.byType(R99PageTurn),
            matching: find.byType(Transform),
          )
          .first,
    )
    .transform;

Set<int>? _shown(WidgetTester tester) =>
    R99PageTurn.shownOf(tester.element(find.byType(_Counter)));

void main() {
  group('in 2077', () {
    testWidgets('both pages are there until the edge has gone over them', (
      tester,
    ) async {
      await tester.pumpWidget(_page(1, city: true));
      await tester.tap(find.byType(TextButton));
      await tester.pumpAndSettle();
      expect(_shown(tester), {1});

      await tester.pumpWidget(_page(3, city: true));
      await tester.pump();
      await tester.pump(N77Turn.wipe ~/ 2);
      expect(_shown(tester), {1, 3});
      expect(_opacity(tester), 1, reason: 'nothing is faded here');
      expect(_leaf(tester).isIdentity(), isTrue, reason: 'or turned');

      await tester.pumpAndSettle();
      expect(_shown(tester), {3});
      expect(find.text('taps 1 on 3'), findsOneWidget);
    });

    testWidgets('without animations there is only the next one', (
      tester,
    ) async {
      await tester.pumpWidget(_page(1, city: true, still: true));
      await tester.pumpWidget(_page(3, city: true, still: true));
      expect(_shown(tester), {3});
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('the state of a page outlives a change of the interface', (
      tester,
    ) async {
      await tester.pumpWidget(_page(1, city: true));
      await tester.tap(find.byType(TextButton));
      await tester.pumpWidget(_page(1));
      await tester.pumpAndSettle();
      expect(find.text('taps 1 on 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('turns one page away and then the next one in', (tester) async {
    await tester.pumpWidget(_page(0));
    expect(_opacity(tester), 1, reason: 'the first page is simply there');
    await tester.tap(find.byType(TextButton));
    await tester.pumpAndSettle();

    await tester.pumpWidget(_page(1));
    await tester.pump();
    await tester.pump(R99PageTurn.out ~/ 3);
    expect(find.text('taps 1 on 0'), findsOneWidget, reason: 'on its way out');
    expect(_opacity(tester), inExclusiveRange(0, 1));
    expect(_leaf(tester).isIdentity(), isFalse);

    await tester.pump(R99PageTurn.out);
    expect(find.text('taps 1 on 1'), findsOneWidget);
    expect(_opacity(tester), lessThan(0.6));
    expect(_leaf(tester).isIdentity(), isFalse);

    await tester.pumpAndSettle();
    expect(_opacity(tester), 1);
    expect(_leaf(tester).isIdentity(), isTrue);
    expect(find.text('taps 1 on 1'), findsOneWidget);
  });

  testWidgets('waits for the camera on the way from the open room', (
    tester,
  ) async {
    await tester.pumpWidget(_page(0, cover: 0));
    await tester.pumpWidget(_page(2, cover: 0));
    await tester.pump();
    await tester.pump(R99PageTurn.out);
    expect(_opacity(tester), 0, reason: 'the old page is gone');
    await tester.pump(R99PageTurn.leaving - R99PageTurn.out * 1.5);
    expect(_opacity(tester), 0, reason: 'there is no ground yet');
    await tester.pumpAndSettle();
    expect(find.text('taps 0 on 2'), findsOneWidget);
    expect(_opacity(tester), 1);
  });

  testWidgets('a page that is wanted again comes back', (tester) async {
    await tester.pumpWidget(_page(0));
    await tester.pumpWidget(_page(1));
    await tester.pump();
    await tester.pump(R99PageTurn.out ~/ 2);
    await tester.pumpWidget(_page(0));
    await tester.pumpAndSettle();
    expect(find.text('taps 0 on 0'), findsOneWidget);
    expect(_opacity(tester), 1);
    expect(_leaf(tester).isIdentity(), isTrue);
  });

  testWidgets('a third page takes the place of the second', (tester) async {
    await tester.pumpWidget(_page(0));
    await tester.pumpWidget(_page(1));
    await tester.pump();
    await tester.pump(R99PageTurn.out ~/ 2);
    await tester.pumpWidget(_page(3));
    await tester.pumpAndSettle();
    expect(find.text('taps 0 on 3'), findsOneWidget);

    await tester.pumpWidget(_page(1));
    await tester.pump();
    await tester.pump(R99PageTurn.out * 2);
    await tester.pumpWidget(_page(2));
    await tester.pumpAndSettle();
    expect(find.text('taps 0 on 2'), findsOneWidget);
    expect(_opacity(tester), 1);
  });

  testWidgets('does nothing without animations or outside 1999', (
    tester,
  ) async {
    await tester.pumpWidget(_page(0, still: true));
    await tester.pumpWidget(_page(1, still: true));
    await tester.pump();
    expect(_opacity(tester), 1);
    expect(find.text('taps 0 on 1'), findsOneWidget);

    await tester.pumpWidget(_page(null));
    await tester.pump();
    expect(_opacity(tester), 1);
    expect(find.text('taps 0 on null'), findsOneWidget);
  });

  group('R99Place', () {
    late MediaQueryData media;
    late bool onSheet;
    Widget place({required bool cover, bool active = true}) => MediaQuery(
      data: const MediaQueryData(
        size: Size(800, 600),
        padding: EdgeInsets.only(top: 40),
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: R99Plan(
          active: active,
          aside: 300,
          band: 160,
          child: R99Place(
            cover: cover,
            child: Builder(
              builder: (context) {
                media = MediaQuery.of(context);
                onSheet = R99OnSheet.of(context);
                return const SizedBox.expand(key: ValueKey('page'));
              },
            ),
          ),
        ),
      ),
    );

    testWidgets('keeps a page clear of the figure and says how much is left', (
      tester,
    ) async {
      await tester.pumpWidget(place(cover: false));
      expect(
        tester.getRect(find.byKey(const ValueKey('page'))),
        const Rect.fromLTRB(300, 160, 800, 600),
      );
      expect(media.size, const Size(500, 440));
      expect(media.padding.top, 0, reason: 'the band has taken it');
      expect(onSheet, isTrue);
    });

    testWidgets('leaves the cover and the regular interface alone', (
      tester,
    ) async {
      for (final widget in [
        place(cover: true),
        place(cover: false, active: false),
      ]) {
        await tester.pumpWidget(widget);
        expect(
          tester.getRect(find.byKey(const ValueKey('page'))),
          const Rect.fromLTRB(0, 0, 800, 600),
        );
        expect(media.size, const Size(800, 600));
        expect(media.padding.top, 40);
        expect(onSheet, isFalse);
      }
    });
  });
}
