import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/n77/n77_pointers.dart';
import 'package:studyking/core/widgets/n77/n77_week.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/features/dashboard/presentation/widgets/city_cover.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

const _wide = Size(1440, 900), _phone = Size(390, 844);

const _stats = OverallStats(
  totalAttempts: 40,
  correctAttempts: 34,
  accuracy: 85,
  totalStudyTimeHours: 12.5,
);

Future<void> _pump(
  WidgetTester tester, {
  OverallStats? stats,
  int dueReviews = 0,
  Set<DateTime> activeDays = const {},
  VoidCallback? onPractice,
  List<(IconData, String, VoidCallback)>? links,
  Size size = _wide,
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
      theme: AppTheme.city2077Theme(brightness: brightness),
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
            child: CityCover(
              style: N77Style.forBrightness(brightness),
              stats: stats,
              dueReviews: dueReviews,
              activeDays: activeDays,
              onPractice: onPractice ?? () {},
              links:
                  links ??
                  [
                    (Icons.timer_outlined, 'Focus', () {}),
                    (Icons.style_outlined, 'Flashcards', () {}),
                  ],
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
  for (final (name, size) in [('wide', _wide), ('phone', _phone)]) {
    testWidgets('a new student sees no figures ($name)', (tester) async {
      await _pump(tester, stats: const OverallStats(), size: size);
      expect(find.text('Tuesday, December 22'), findsOneWidget);
      expect(find.text('Nothing is due'), findsOneWidget);
      expect(find.text('Accuracy'), findsNothing);
      expect(find.byType(N77Pointers), findsNothing);
    });

    testWidgets('shows only the figures the student has ($name)', (
      tester,
    ) async {
      await _pump(tester, dueReviews: 3, stats: _stats, size: size);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('85%'), findsOneWidget);
      expect(
        find.text('12.5h'),
        size == _phone ? findsNothing : findsOneWidget,
        reason: 'a phone has room for two',
      );
      expect(find.text('Topics'), findsNothing, reason: 'none studied yet');
      final pointers = tester.widget<N77Pointers>(find.byType(N77Pointers));
      expect(pointers.small, size == _phone);
      expect(
        tester.getTopRight(find.text('Accuracy')).dx,
        lessThan(size.width),
      );
    });

    testWidgets('its button starts practice and its links open their pages '
        '($name)', (tester) async {
      final opened = <String>[];
      await _pump(
        tester,
        size: size,
        onPractice: () => opened.add('practice'),
        links: [
          (Icons.timer_outlined, 'Focus', () => opened.add('focus')),
          (Icons.event_note_outlined, 'Planner', () => opened.add('planner')),
        ],
      );
      await tester.tap(find.text('Start Practice'));
      await tester.tap(find.text('Focus'));
      await tester.tap(find.text('Planner'));
      expect(opened, ['practice', 'focus', 'planner']);
    });
  }

  testWidgets('a Chinese headline turns the line between words', (
    tester,
  ) async {
    const zh = Locale('zh');
    await _pump(tester, locale: zh);
    final wide = tester.widget<Text>(find.text('今天没有\n到期的复习'));
    final box = tester.getSize(find.byWidget(wide));
    // Two lines, and no third because a character was taken for narrower
    // than it is: the print of the web comes later than the first picture.
    final size = wide.style!.fontSize!;
    expect(size * 5, lessThanOrEqualTo(box.width + 1));
    expect(size, greaterThan(40));

    await _pump(tester, locale: zh, size: _phone);
    final phone = tester.widget<Text>(find.text('今天没有到期的复习'));
    expect(phone.style!.fontSize! * 9, lessThanOrEqualTo(_phone.width));
  });

  testWidgets('shows the week the locale knows, and the days used', (
    tester,
  ) async {
    await _pump(tester, activeDays: {DateTime(2026, 12, 21, 23, 50)});
    var week = tester.widget<N77Week>(find.byType(N77Week));
    expect(week.days.first.number, '20', reason: 'a US week starts on Sunday');
    expect(week.today, 2);
    expect(week.days.map((day) => day.active).toList(), [
      false,
      true,
      ...List.filled(5, false),
    ]);

    await _pump(tester, locale: const Locale('es'));
    week = tester.widget<N77Week>(find.byType(N77Week));
    expect(week.days.first.number, '21');
    expect(week.today, 1);
  });

  testWidgets('goes on with the clock, over midnight too', (tester) async {
    var now = DateTime(2026, 12, 22, 23, 59, 30);
    await _pump(tester, clock: () => now);
    expect(find.text('Tuesday, December 22'), findsOneWidget);

    now = DateTime(2026, 12, 23, 0, 0, 10);
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(find.text('Wednesday, December 23'), findsOneWidget);
    expect(tester.widget<N77Week>(find.byType(N77Week)).today, 3);
  });

  for (final size in [_wide, _phone, const Size(320, 640)]) {
    for (final locale in const [Locale('en'), Locale('es')]) {
      testWidgets('has room for large letters at $size in $locale', (
        tester,
      ) async {
        await _pump(
          tester,
          size: size,
          locale: locale,
          textScale: 2,
          dueReviews: 1234,
          stats: _stats,
          brightness: Brightness.light,
        );
        expect(tester.takeException(), isNull);
      });
    }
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
