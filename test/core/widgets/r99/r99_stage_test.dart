import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/r99/r99_backdrop.dart';
import 'package:studyking/core/widgets/r99/r99_rewind.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';
import 'package:studyking/core/widgets/r99/r99_stage.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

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
    child: Text('taps $_taps'),
  );
}

Widget _app({
  required ThemeData theme,
  bool still = false,
  Widget child = const _Counter(),
}) => MaterialApp(
  theme: theme,
  themeAnimationStyle: AnimationStyle.noAnimation,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: still),
    child: R99Stage(clock: () => DateTime(2026, 12, 22, 20, 15), child: child!),
  ),
  home: Scaffold(body: Center(child: child)),
);

final _archive = AppTheme.archive1999Theme(brightness: Brightness.dark);

R99StageState _stage(WidgetTester tester) =>
    tester.state<R99StageState>(find.byType(R99Stage));

void main() {
  testWidgets('the regular theme gets no ground', (tester) async {
    await tester.pumpWidget(_app(theme: AppTheme.lightTheme()));

    expect(find.byType(R99Ground), findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('sends for the first picture before the room is there', (
    tester,
  ) async {
    imageCache.clear();
    final key = await AssetImage(
      R99Plate.home.asset(Brightness.dark),
    ).obtainKey(ImageConfiguration.empty);

    await tester.pumpWidget(_app(theme: AppTheme.lightTheme()));
    expect(imageCache.statusForKey(key).untracked, isTrue);

    await tester.pumpWidget(_app(theme: _archive));
    expect(find.byType(R99Room), findsNothing);
    expect(imageCache.statusForKey(key).tracked, isTrue);
  });

  testWidgets('changing the interface keeps the open page and its state', (
    tester,
  ) async {
    await tester.pumpWidget(_app(theme: AppTheme.lightTheme(), still: true));
    await tester.tap(find.byType(TextButton));
    await tester.pump();
    expect(find.text('taps 1'), findsOneWidget);

    await tester.pumpWidget(_app(theme: _archive, still: true));
    expect(find.byType(R99Ground), findsOneWidget);
    expect(find.text('taps 1'), findsOneWidget);

    await tester.pumpWidget(_app(theme: AppTheme.lightTheme(), still: true));
    expect(find.byType(R99Ground), findsNothing);
    expect(find.text('taps 1'), findsOneWidget);
  });

  testWidgets('the ground is painted once and does not keep the app busy', (
    tester,
  ) async {
    await tester.pumpWidget(_app(theme: _archive));
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('the rewind hands over once, under cover, then leaves', (
    tester,
  ) async {
    await tester.pumpWidget(_app(theme: AppTheme.lightTheme()));
    var covered = 0;
    _stage(tester).rewind(onCovered: () => covered++);
    await tester.pump();
    await tester.pump();
    expect(find.byType(R99Rewind), findsOneWidget);
    expect(covered, 0, reason: 'the old screen is still visible');

    await tester.pump(R99Rewind.length * 0.25);
    expect(covered, 1);

    await tester.pump(R99Rewind.length);
    await tester.pump();
    expect(find.byType(R99Rewind), findsNothing);
    expect(covered, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the rewind paints at every beat without an error', (
    tester,
  ) async {
    await tester.pumpWidget(_app(theme: AppTheme.lightTheme()));
    _stage(tester).rewind();
    await tester.pump();
    for (var i = 0; i < 50; i++) {
      await tester.pump(R99Rewind.length ~/ 49);
      expect(tester.takeException(), isNull);
    }
    await tester.pump();
    expect(find.byType(R99Rewind), findsNothing);
  });

  testWidgets('a tap skips ahead but still changes the interface', (
    tester,
  ) async {
    await tester.pumpWidget(_app(theme: AppTheme.lightTheme()));
    var covered = 0;
    _stage(tester).rewind(onCovered: () => covered++);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    await tester.tap(find.byType(R99Rewind));
    await tester.pump();
    expect(covered, 1);

    await tester.pump();
    await tester.pump(R99Rewind.length * 0.2);
    await tester.pump();
    expect(find.byType(R99Rewind), findsNothing);
    expect(find.text('taps 0'), findsOneWidget, reason: 'the page kept out');
  });

  testWidgets('without animations the change is immediate', (tester) async {
    await tester.pumpWidget(_app(theme: AppTheme.lightTheme(), still: true));
    var covered = 0;
    _stage(tester).rewind(onCovered: () => covered++);
    await tester.pump();

    expect(covered, 1);
    expect(find.byType(R99Rewind), findsNothing);
  });

  testWidgets('a second request during a rewind is applied at once', (
    tester,
  ) async {
    await tester.pumpWidget(_app(theme: AppTheme.lightTheme()));
    final calls = <String>[];
    _stage(tester)
      ..rewind(onCovered: () => calls.add('first'))
      ..rewind(onCovered: () => calls.add('second'));
    expect(calls, ['second']);

    await tester.pump();
    await tester.pump();
    await tester.pump(R99Rewind.length * 0.5);
    expect(calls, ['second', 'first']);
    await tester.pump(R99Rewind.length);
  });

  testWidgets('the rewind can be skipped by assistive technology', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(theme: AppTheme.lightTheme()));
    _stage(tester).rewind();
    await tester.pump();

    expect(
      tester.getSemantics(find.byType(R99Rewind)),
      isSemantics(label: 'Skip', isButton: true, hasTapAction: true),
    );
    await tester.pump(R99Rewind.length);
    handle.dispose();
  });
}
