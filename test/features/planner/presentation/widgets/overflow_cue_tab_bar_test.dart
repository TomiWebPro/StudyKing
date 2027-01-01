import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/planner/presentation/widgets/overflow_cue_tab_bar.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    required double width,
    TextDirection direction = TextDirection.ltr,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: direction,
          child: DefaultTabController(
            length: 3,
            child: Scaffold(
              appBar: AppBar(
                bottom: const OverflowCueTabBar(
                  background: Colors.white,
                  tabBar: TabBar(
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    tabs: [
                      Tab(child: SizedBox(width: 120, child: Text('one'))),
                      Tab(child: SizedBox(width: 120, child: Text('two'))),
                      Tab(child: SizedBox(width: 120, child: Text('three'))),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final direction in TextDirection.values) {
    testWidgets('an overflowing strip offers to scroll ($direction)', (
      tester,
    ) async {
      await pump(tester, width: 320, direction: direction);
      expect(find.byKey(OverflowCueTabBar.endCueKey), findsOneWidget);
      expect(find.byKey(OverflowCueTabBar.startCueKey), findsNothing);

      for (var i = 0; i < 3; i++) {
        final next = find.byKey(OverflowCueTabBar.endCueKey);
        if (next.evaluate().isEmpty) break;
        await tester.tap(next);
        await tester.pumpAndSettle();
      }

      expect(find.byKey(OverflowCueTabBar.endCueKey), findsNothing);
      expect(find.byKey(OverflowCueTabBar.startCueKey), findsOneWidget);
      final last = tester.getRect(find.text('three'));
      expect(last.left, greaterThanOrEqualTo(0));
      expect(last.right, lessThanOrEqualTo(320));
    });
  }

  testWidgets('a strip that fits shows no cue', (tester) async {
    await pump(tester, width: 800);
    expect(find.byType(IconButton), findsNothing);
  });
}
