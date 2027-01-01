import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_print.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/features/dashboard/presentation/widgets/archive_cover.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Future<void> _pump(
  WidgetTester tester, {
  OverallStats? stats,
  int dueReviews = 0,
  Set<DateTime> activeDays = const {},
  VoidCallback? onPractice,
  List<(String, VoidCallback)>? links,
  Size size = const Size(1200, 900),
  Locale locale = const Locale('en'),
  double textScale = 1,
  Brightness brightness = Brightness.dark,
  DateTime Function()? clock,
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
              activeDays: activeDays,
              onPractice: onPractice ?? () {},
              links: links ?? [('Focus', () {}), ('Flashcards', () {})],
              clock: clock ?? () => DateTime(2026, 12, 22, 21, 15),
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

    // Once as the date and once on the week ruler.
    expect(find.text('22'), findsNWidgets(2));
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

  testWidgets('its ticket starts practice and its links open their pages', (
    tester,
  ) async {
    final opened = <String>[];
    await _pump(
      tester,
      onPractice: () => opened.add('practice'),
      links: [
        ('Focus', () => opened.add('focus')),
        ('Study Planner', () => opened.add('planner')),
      ],
    );

    await tester.tap(find.byType(R99Ticket));
    await tester.tap(find.text('Focus'));
    await tester.tap(find.text('Study Planner'));
    expect(opened, ['practice', 'focus', 'planner']);
  });

  testWidgets('the ruler shows the week the locale knows, and the days used', (
    tester,
  ) async {
    await _pump(tester, activeDays: {DateTime(2026, 12, 21, 23, 50)});
    var ruler = tester.widget<R99WeekRuler>(find.byType(R99WeekRuler));
    expect(ruler.days.first.number, '20', reason: 'a US week starts on Sunday');
    expect(ruler.today, 2);
    expect(ruler.days.map((day) => day.active).toList(), [
      false,
      true,
      ...List.filled(5, false),
    ]);

    await _pump(tester, locale: const Locale('es'));
    ruler = tester.widget<R99WeekRuler>(find.byType(R99WeekRuler));
    expect(ruler.days.first.number, '21');
    expect(ruler.today, 1);
  });

  testWidgets('goes on with the clock, over midnight too', (tester) async {
    var now = DateTime(2026, 12, 22, 23, 59, 30);
    await _pump(tester, clock: () => now);
    var ruler = tester.widget<R99WeekRuler>(find.byType(R99WeekRuler));
    expect(ruler.today + ruler.passed, closeTo(3, 1e-3));
    expect(find.text('TUESDAY'), findsOneWidget);

    now = now.add(const Duration(seconds: 30));
    await tester.pump(const Duration(seconds: 30));
    ruler = tester.widget<R99WeekRuler>(find.byType(R99WeekRuler));
    expect(ruler.today, 3);
    expect(ruler.passed, 0);
    expect(find.text('WEDNESDAY'), findsOneWidget);
    expect(find.textContaining('23 . 12 . 26'), findsOneWidget);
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

  testWidgets('on a phone the text stands below the room', (tester) async {
    await _pump(tester, size: const Size(375, 900));
    expect(tester.getTopLeft(find.byType(R99PosterTitle)).dy, greaterThan(300));

    await _pump(tester);
    expect(tester.getTopLeft(find.byType(R99PosterTitle)).dy, lessThan(200));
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

  testWidgets('the week is told once in words (#4242)', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, activeDays: {DateTime(2026, 12, 21)});
    expect(
      find.bySemanticsLabel(RegExp('this week', caseSensitive: false)),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel('Days studied this week: Monday'),
      findsOneWidget,
    );
    handle.dispose();
  });
}
