import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/utils/countdown.dart';
import 'package:studyking/core/widgets/r99/r99_marks.dart';
import 'package:studyking/core/widgets/r99/r99_nav.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/main.dart' show StudyKingShell;

Future<void> _pumpShell(
  WidgetTester tester,
  ThemeData theme, {
  Size size = const Size(1200, 800),
  Countdown? focusRemaining,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MediaQuery(
        data: MediaQueryData(size: size, disableAnimations: true),
        child: StudyKingShell(
          selectedIndex: 0,
          onSelected: (_) {},
          bodyContent: const SizedBox(),
          focusRemaining: focusRemaining,
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('navigation rail', () {
    testWidgets('is a column of diamonds under the wordmark in 1999', (tester) async {
      await _pumpShell(
        tester,
        AppTheme.archive1999Theme(brightness: Brightness.dark),
      );
      expect(find.byType(R99Rail), findsOneWidget);
      expect(find.byType(R99Wordmark), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final (size, shown) in const [
      (Size(1200, 800), '24:05'),
      (Size(390, 844), '25m'),
    ]) {
      testWidgets('tells what is left of a session at $size', (tester) async {
        final left = Countdown();
        addTearDown(left.dispose);
        await _pumpShell(
          tester,
          AppTheme.archive1999Theme(brightness: Brightness.dark),
          size: size,
          focusRemaining: left,
        );
        expect(find.text(shown), findsNothing);

        left.run(
          const Duration(minutes: 24, seconds: 5),
          whole: const Duration(minutes: 25),
        );
        await tester.pump();
        expect(find.text(shown), findsWidgets);

        left.stop();
        await tester.pump();
        expect(find.text(shown), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('is unchanged in the standard interface', (tester) async {
      await _pumpShell(tester, AppTheme.lightTheme());
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(R99Room), findsNothing);
      expect(find.byType(R99Rail), findsNothing);
      expect(find.byType(R99Wordmark), findsNothing);
    });
  });
}