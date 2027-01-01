import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/n77/n77_pointers.dart';

const List<N77Pointer> _pointers = [
  (
    at: (0.1, 0.8, 0.0),
    label: Offset(0.66, 0.3),
    value: '12.5h',
    name: 'Study',
    tag: null,
  ),
  (
    at: (0.0, 0.3, 0.0),
    label: Offset(0.7, 0.5),
    value: '80%',
    name: 'Accuracy',
    tag: 'accuracy',
  ),
];

Widget _app({bool still = false, bool small = false}) => MaterialApp(
  theme: AppTheme.city2077Theme(brightness: Brightness.dark),
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: still),
      child: Material(
        child: N77Pointers(
          small: small,
          style: N77Style.night,
          frame: const Rect.fromLTWH(0, 0, 1000, 600),
          pointers: _pointers,
        ),
      ),
    ),
  ),
);

void _window(WidgetTester tester) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = const Size(1000, 600);
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('labels are where they belong in the picture', (tester) async {
    _window(tester);
    await tester.pumpWidget(_app(still: true));
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
    final at = tester.getTopLeft(
      find.ancestor(of: find.text('12.5h'), matching: find.byType(ClipRect)),
    );
    expect(at, const Offset(660, 180));
    expect(find.text('Accuracy'), findsOneWidget);
  });

  testWidgets('a line goes out first, and then its label opens', (
    tester,
  ) async {
    _window(tester);
    await tester.pumpWidget(_app());
    await tester.pump();
    expect(find.text('12.5h'), findsNothing);
    await tester.pump(const Duration(milliseconds: 960));
    expect(find.text('12.5h'), findsOneWidget);
    expect(find.text('80%'), findsNothing, reason: 'one after the other');
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('80%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('on a phone a label is small and never leaves the screen', (
    tester,
  ) async {
    _window(tester);
    Finder plate(String value) =>
        find.ancestor(of: find.text(value), matching: find.byType(ClipRect));
    await tester.pumpWidget(_app(still: true));
    await tester.pump();
    final large = tester.getSize(plate('12.5h'));
    await tester.pumpWidget(_app(still: true, small: true));
    await tester.pump();
    expect(tester.getSize(plate('12.5h')).height, lessThan(large.height));
    expect(tester.getRect(plate('80%')).right, lessThanOrEqualTo(1000));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a figure and its name are one for a screen reader', (
    tester,
  ) async {
    _window(tester);
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_app(still: true));
    await tester.pump();
    expect(find.bySemanticsLabel(RegExp('12.5h\\s+Study')), findsOneWidget);
    semantics.dispose();
  });
}
