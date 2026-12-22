import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/widgets/r99/r99_marks.dart';
import 'package:studyking/core/widgets/r99/r99_nav.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/main.dart' show StudyKingShell;

Future<void> _pumpShell(WidgetTester tester, ThemeData theme) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1200, 800);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MediaQuery(
        data: const MediaQueryData(
          size: Size(1200, 800),
          disableAnimations: true,
        ),
        child: StudyKingShell(
          selectedIndex: 0,
          onSelected: (_) {},
          bodyContent: const SizedBox(),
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

    testWidgets('is unchanged in the standard interface', (tester) async {
      await _pumpShell(tester, AppTheme.lightTheme());
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(R99Room), findsNothing);
      expect(find.byType(R99Rail), findsNothing);
      expect(find.byType(R99Wordmark), findsNothing);
    });
  });
}