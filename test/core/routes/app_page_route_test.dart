import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/timeouts.dart';
import 'package:studyking/core/routes/app_page_route.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/r99/r99_backdrop.dart';
import 'package:studyking/core/widgets/r99/r99_page_turn.dart';

final _archive = AppTheme.archive1999Theme(brightness: Brightness.dark);

final _navigator = GlobalKey<NavigatorState>();

/// A tab with its own first page, as the shell has it.
Widget _app(ThemeData theme, {bool still = false, bool sheet = false}) =>
    MaterialApp(
      navigatorKey: _navigator,
      theme: theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: R99OnSheet(active: sheet, child: child!),
      ),
      home: const Material(child: Text('first')),
    );

AppPageRoute _push(String text) {
  final route = AppPageRoute(page: Material(child: Text(text)));
  _navigator.currentState!.push<dynamic>(route);
  return route;
}

/// How much of [text] is to be seen through everything that fades it.
double _seen(WidgetTester tester, String text) => tester
    .widgetList<FadeTransition>(
      find.ancestor(of: find.text(text), matching: find.byType(FadeTransition)),
    )
    .fold(1, (seen, fade) => seen * fade.opacity.value);

bool _flat(WidgetTester tester, String text) => tester
    .widgetList<Transform>(
      find.ancestor(of: find.text(text), matching: find.byType(Transform)),
    )
    .every((leaf) => leaf.transform.isIdentity());

void main() {
  testWidgets('a page fades in over the one before it by default', (
    tester,
  ) async {
    await tester.pumpWidget(_app(AppTheme.lightTheme()));
    final route = _push('second');
    expect(route.transitionDuration, Timeouts.routeTransition);
    await tester.pump();
    await tester.pump(Timeouts.routeTransition * 0.5);

    expect(_seen(tester, 'second'), closeTo(0.5, 0.05));
    expect(_seen(tester, 'first'), 1);
    expect(_flat(tester, 'second'), isTrue);
    await tester.pumpAndSettle();
    expect(find.byType(R99Ground), findsNothing);
  });

  testWidgets('in 1999 pages turn and are never seen together', (tester) async {
    await tester.pumpWidget(_app(_archive));
    final route = _push('second');
    await tester.pump();

    var turned = false;
    const step = Duration(milliseconds: 20);
    for (var t = Duration.zero; t < route.transitionDuration; t += step) {
      await tester.pump(step);
      final below = find.text('first').evaluate().isEmpty
          ? 0.0
          : _seen(tester, 'first');
      expect(below * _seen(tester, 'second'), lessThan(0.02), reason: '$t');
      turned |= !_flat(tester, 'second');
    }
    expect(turned, isTrue);

    await tester.pumpAndSettle();
    expect(_seen(tester, 'second'), 1);
    expect(_flat(tester, 'second'), isTrue);

    _navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(_seen(tester, 'first'), 1);
    expect(_flat(tester, 'first'), isTrue);
  });

  testWidgets('a page brings its own wall unless it lies on a sheet', (
    tester,
  ) async {
    await tester.pumpWidget(_app(_archive));
    _push('over the room');
    await tester.pumpAndSettle();
    expect(find.byType(R99Ground), findsOneWidget);

    await tester.pumpWidget(_app(_archive, sheet: true));
    await tester.pumpAndSettle();
    expect(find.byType(R99Ground), findsNothing);
  });

  testWidgets('nothing turns without animations', (tester) async {
    await tester.pumpWidget(_app(_archive, still: true));
    _push('second');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(_flat(tester, 'second'), isTrue);
    expect(_seen(tester, 'second'), 1);
  });
}
