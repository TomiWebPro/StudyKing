import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/widgets/r99/r99_cover.dart';

void main() {
  testWidgets('knows the pages that lie over the cover', (tester) async {
    late R99CoverState cover;
    final tab = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        home: R99Cover(
          builder: (context, entered) => Column(
            children: [
              Text(entered ? 'reading' : 'cover'),
              Expanded(
                child: R99CoverTab(
                  active: true,
                  child: Builder(
                    builder: (context) {
                      cover = R99Cover.tabOf(context)!;
                      return Navigator(
                        key: tab,
                        observers: [cover.observer],
                        onGenerateRoute: (_) => MaterialPageRoute<void>(
                          builder: (_) => const Text('home'),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('cover'), findsOneWidget);
    expect(cover.isBare, isTrue, reason: 'the first page is the cover');

    MaterialPageRoute<void> page(String name) =>
        MaterialPageRoute<void>(builder: (_) => Text(name));
    final planner = page('planner'), lesson = page('lesson');
    tab.currentState!.push(planner);
    await tester.pumpAndSettle();
    expect(find.text('reading'), findsOneWidget);
    expect(cover.isNext(planner), isTrue);

    tab.currentState!.push(lesson);
    await tester.pumpAndSettle();
    expect(cover.holds(lesson), isTrue);
    expect(cover.isNext(lesson), isFalse);

    // A dialog is no page: the camera stays where it is.
    unawaited(
      showDialog<void>(
        context: tab.currentContext!,
        useRootNavigator: false,
        builder: (_) => const Text('sure?'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('sure?'), findsOneWidget);
    tab.currentState!.popUntil((route) => route == planner);
    await tester.pumpAndSettle();
    expect(find.text('reading'), findsOneWidget);

    final other = page('other');
    tab.currentState!.pushReplacement(other);
    await tester.pumpAndSettle();
    expect(cover.isNext(other), isTrue);
    expect(cover.holds(planner), isFalse);

    tab.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.text('cover'), findsOneWidget);
    expect(cover.isBare, isTrue);
  });

  testWidgets('belongs to one tab only', (tester) async {
    R99CoverState? inside, beside;
    await tester.pumpWidget(
      R99Cover(
        builder: (context, entered) => Column(
          children: [
            for (final active in [true, false])
              R99CoverTab(
                active: active,
                child: Builder(
                  builder: (context) {
                    final tab = R99Cover.tabOf(context);
                    active ? inside = tab : beside = tab;
                    return const SizedBox();
                  },
                ),
              ),
          ],
        ),
      ),
    );
    expect(inside, isNotNull);
    expect(beside, isNull);
  });
}
