import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_marks.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/features/dashboard/presentation/widgets/archive_cover.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Future<void> _pump(
  WidgetTester tester, {
  OverallStats? stats,
  int dueReviews = 0,
  VoidCallback? onPractice,
  VoidCallback? onFocus,
  Size size = const Size(1200, 900),
  Locale locale = const Locale('en'),
  double textScale = 1,
  Brightness brightness = Brightness.dark,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      theme: AppTheme.archive1999Theme(brightness: brightness),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          disableAnimations: true,
          textScaler: TextScaler.linear(textScale),
        ),
        child: Scaffold(
          body: SingleChildScrollView(
            child: ArchiveCover(
              style: R99Style.forBrightness(brightness),
              stats: stats,
              dueReviews: dueReviews,
              onPractice: onPractice ?? () {},
              onFocus: onFocus ?? () {},
              clock: () => DateTime(2026, 12, 22, 21, 15),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a new student sees the date and actions but no figures', (
    tester,
  ) async {
    await _pump(tester, stats: const OverallStats());

    expect(find.text('22'), findsOneWidget);
    expect(find.text('TUESDAY'), findsOneWidget);
    expect(find.text('DECEMBER 2026'), findsOneWidget);
    expect(find.text('Accuracy'), findsNothing);
    expect(find.text('Study Time'), findsNothing);
    expect(find.textContaining('due'), findsNothing);
  });

  testWidgets('shows only the figures the student has', (tester) async {
    await _pump(
      tester,
      dueReviews: 3,
      stats: const OverallStats(
        totalAttempts: 40,
        correctAttempts: 34,
        accuracy: 85,
        totalStudyTimeHours: 12.5,
      ),
    );

    expect(find.text('85%'), findsOneWidget);
    expect(find.text('12.5h'), findsOneWidget);
    expect(find.text('3 reviews due'), findsOneWidget);
    expect(find.text('Topics'), findsNothing, reason: 'none studied yet');
  });

  testWidgets('its buttons start practice and focus', (tester) async {
    final opened = <String>[];
    await _pump(
      tester,
      onPractice: () => opened.add('practice'),
      onFocus: () => opened.add('focus'),
    );

    await tester.tap(find.byType(FilledButton));
    await tester.tap(find.byType(OutlinedButton));
    expect(opened, ['practice', 'focus']);
  });

  testWidgets('speaks Spanish with the locale\'s own date and decimals', (
    tester,
  ) async {
    await _pump(
      tester,
      locale: const Locale('es'),
      stats: const OverallStats(totalAttempts: 2, totalStudyTimeHours: 1.5),
    );

    expect(find.text('MARTES'), findsOneWidget);
    expect(find.text('Antes de que cese la lluvia'), findsOneWidget);
    expect(find.textContaining('1,5'), findsOneWidget);
  });

  testWidgets('the spine is set on narrow covers only', (tester) async {
    await _pump(tester, size: const Size(375, 900));
    expect(find.byType(R99Spine), findsOneWidget);

    await _pump(tester);
    expect(find.byType(R99Spine), findsNothing);
  });

  for (final (size, scale) in const [
    (Size(320, 1400), 1.0),
    (Size(320, 2400), 2.0),
    (Size(700, 1600), 2.0),
    (Size(1200, 1600), 2.0),
  ]) {
    testWidgets('fits ${size.width.toInt()}px at ${scale}x text', (
      tester,
    ) async {
      await _pump(
        tester,
        size: size,
        textScale: scale,
        brightness: Brightness.light,
        dueReviews: 12,
        stats: const OverallStats(
          totalAttempts: 400,
          accuracy: 100,
          totalStudyTimeHours: 1234.5,
          topicsStudied: 1200,
        ),
      );
      expect(tester.takeException(), isNull);
    });
  }
}
