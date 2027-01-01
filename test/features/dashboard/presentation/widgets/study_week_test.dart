import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/dashboard/presentation/widgets/study_week.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

void main() {
  Future<({int today, String summary, String days})> week(
    WidgetTester tester,
    Locale locale,
    Set<DateTime> active,
  ) async {
    late ({int today, String summary, String days}) result;
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) {
            final week = studyWeek(
              context,
              now: DateTime(2026, 12, 22, 21, 15),
              activeDays: active,
            );
            result = (
              today: week.today,
              summary: week.summary,
              days: week.days.map((day) => day.number).join(' '),
            );
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('names the days studied, today included, and no others', (
    tester,
  ) async {
    final active = {
      DateTime(2026, 12, 22, 8),
      DateTime(2026, 12, 21, 23, 59),
      DateTime(2026, 12, 13),
    };
    final english = await week(tester, const Locale('en'), active);
    expect(english.days, '20 21 22 23 24 25 26');
    expect(english.today, 2);
    expect(english.summary, 'Days studied this week: Monday, Tuesday');
    final spanish = await week(tester, const Locale('es'), active);
    expect(spanish.summary, 'Días de estudio de esta semana: lunes, martes');
  });

  testWidgets('says so when there is none', (tester) async {
    final empty = await week(tester, const Locale('en'), const {});
    expect(empty.summary, 'No study days yet this week');
  });
}
