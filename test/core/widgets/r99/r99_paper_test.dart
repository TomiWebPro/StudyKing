import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/dialog_utils.dart';
import 'package:studyking/core/widgets/r99/r99_paper.dart';
import 'package:studyking/core/widgets/snackbar_utils.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _app(Widget child, {ThemeData? theme, bool still = true}) => MaterialApp(
  theme: theme ?? AppTheme.archive1999Theme(brightness: Brightness.dark),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: still),
    child: child!,
  ),
  home: Scaffold(body: child),
);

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

void main() {
  testWidgets('paper is printed in ink by day and by night', (tester) async {
    for (final brightness in Brightness.values) {
      late ThemeData theme;
      late Color text;
      await tester.pumpWidget(
        _app(
          theme: AppTheme.archive1999Theme(
            brightness: brightness,
            fontSize: 20,
            largeTouchTargets: true,
          ),
          R99Paper(
            child: Builder(
              builder: (context) {
                theme = Theme.of(context);
                text = DefaultTextStyle.of(context).style.color!;
                return const Text('ink');
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(theme.brightness, Brightness.light, reason: brightness.name);
      expect(theme.extension<R99Style>(), R99Style.paperDay);
      expect(text.computeLuminance(), lessThan(0.05));
      // The reader's own settings hold on paper as well.
      expect(theme.textTheme.bodyLarge!.fontSize, 20);
      expect(
        theme.extension<AppTouchTargetsExtension>()!.largeTouchTargets,
        isTrue,
      );
    }
  });

  group('a confirmation', () {
    Future<List<bool>> ask(
      WidgetTester tester, {
      bool still = true,
      ThemeData? theme,
    }) async {
      final answers = <bool>[];
      await tester.pumpWidget(
        _app(
          still: still,
          theme: theme,
          Builder(
            builder: (context) => TextButton(
              onPressed: () async => answers.add(
                await showConfirmationDialog(
                  context,
                  title: 'Delete it?',
                  message: 'This cannot be undone.',
                  destructive: true,
                ),
              ),
              child: const Text('ask'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('ask'));
      await tester.pumpAndSettle();
      return answers;
    }

    testWidgets('is a band of paper across the page', (tester) async {
      final answers = await ask(tester, still: false);

      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.getSize(find.byType(R99Paper)).width, 800);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(answers, [true]);
      expect(find.byType(R99Notice), findsNothing);
    });

    testWidgets('means no when it is cancelled or dismissed', (tester) async {
      var answers = await ask(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(answers, [false]);

      answers = await ask(tester);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(answers, [false]);
    });

    testWidgets('announces its title as a dialog does', (tester) async {
      final handle = tester.ensureSemantics();
      await ask(tester);
      expect(
        find.semantics.byPredicate(
          (node) =>
              node.label == 'Delete it?' && node.flagsCollection.namesRoute,
        ),
        findsOne,
      );
      expect(find.bySemanticsLabel('NOTICE'), findsNothing);
      handle.dispose();
    });

    testWidgets('fits a small phone with large text', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 480);
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await ask(tester);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Delete'));
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
    });

    testWidgets('stays a dialog in the regular interface', (tester) async {
      await ask(tester, theme: AppTheme.lightTheme());
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.byType(R99Notice), findsNothing);
    });
  });

  testWidgets('messages share one strip and differ by their mark', (
    tester,
  ) async {
    for (final (show, icon) in [
      (showSuccessSnackBar, Icons.check),
      (showErrorSnackBar, Icons.error_outline),
      (showInfoSnackBar, Icons.info_outline),
    ]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => show(context, 'message'),
              child: const Text('show'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('show'));
      await tester.pumpAndSettle();
      expect(find.text('message'), findsOneWidget);
      expect(find.byIcon(icon), findsOneWidget);
    }
  });

  group('R99FadeThrough', () {
    double opacity(WidgetTester tester) => tester
        .widget<FadeTransition>(
          find.descendant(
            of: find.byType(R99FadeThrough),
            matching: find.byType(FadeTransition),
          ),
        )
        .opacity
        .value;

    Widget page(Object? page, {bool still = false}) => _app(
      still: still,
      R99FadeThrough(page: page, child: const _Counter()),
    );

    testWidgets('fades the next page in and keeps what is in it', (
      tester,
    ) async {
      await tester.pumpWidget(page(0));
      expect(opacity(tester), 1, reason: 'the first page is simply there');
      await tester.tap(find.byType(TextButton));
      await tester.pumpAndSettle();

      await tester.pumpWidget(page(1));
      await tester.pump(const Duration(milliseconds: 20));
      expect(opacity(tester), lessThan(0.6));
      await tester.pumpAndSettle();
      expect(opacity(tester), 1);
      expect(find.text('taps 1'), findsOneWidget);
    });

    testWidgets('does nothing without animations or outside 1999', (
      tester,
    ) async {
      await tester.pumpWidget(page(0, still: true));
      await tester.pumpWidget(page(1, still: true));
      await tester.pump(const Duration(milliseconds: 20));
      expect(opacity(tester), 1);

      await tester.pumpWidget(page(null));
      await tester.pump(const Duration(milliseconds: 20));
      expect(opacity(tester), 1);
    });
  });
}
