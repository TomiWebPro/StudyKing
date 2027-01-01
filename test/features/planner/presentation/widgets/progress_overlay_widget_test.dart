import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/features/planner/presentation/widgets/progress_overlay_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget buildApp(Widget widget, {Locale locale = const Locale('en')}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    home: Scaffold(body: widget),
  );
}

void main() {
  group('ProgressOverlayWidget', () {
    testWidgets('renders today progress with planned and actual minutes',
        (tester) async {
      await tester.pumpWidget(buildApp(
        ProgressOverlayWidget(
          data: const PlanProgressData(
            plannedMinutesToday: 60,
            actualMinutesToday: 45,
            todayProgress: 0.75,
            totalPlanDays: 30,
            completedDays: 15,
            cumulativeProgress: 0.5,
          ),
        ),
      ));

      expect(find.text('Progress Overview'), findsOneWidget);
      expect(find.text('Planned: 60 minutes'), findsOneWidget);
      expect(find.text('Actual: 45 minutes'), findsOneWidget);
      expect(find.text('75%'), findsOneWidget);
      expect(find.textContaining('15/30'), findsOneWidget);
      expect(find.textContaining('50%'), findsOneWidget);
    });

    testWidgets('localizes planned and actual minutes for the es locale',
        (tester) async {
      await tester.pumpWidget(buildApp(
        const ProgressOverlayWidget(
          data: PlanProgressData(
            plannedMinutesToday: 60,
            actualMinutesToday: 45,
            todayProgress: 0.75,
            totalPlanDays: 30,
            completedDays: 15,
            cumulativeProgress: 0.5,
          ),
        ),
        locale: const Locale('es'),
      ));

      expect(find.text('Planificado: 60 minutos'), findsOneWidget);
      expect(find.text('Real: 45 minutos'), findsOneWidget);
    });

    testWidgets('displays chart icon', (tester) async {
      await tester.pumpWidget(buildApp(
        ProgressOverlayWidget(
          data: const PlanProgressData(),
        ),
      ));

      expect(find.byIcon(Icons.bar_chart), findsOneWidget);
    });

    testWidgets('renders LinearProgressIndicator for today', (tester) async {
      await tester.pumpWidget(buildApp(
        ProgressOverlayWidget(
          data: const PlanProgressData(todayProgress: 0.75),
        ),
      ));

      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('displays primary color for 100% progress', (tester) async {
      await tester.pumpWidget(buildApp(
        ProgressOverlayWidget(
          data: const PlanProgressData(todayProgress: 1.0),
        ),
      ));
      final cs = Theme.of(tester.element(find.byType(ProgressOverlayWidget))).colorScheme;

      final textWidget = tester.widget<Text>(find.text('100%'));
      expect(textWidget.style?.color, cs.primary);

      final indicator = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(indicator.valueColor, isA<Animation<Color?>>());
    });

    testWidgets('distinguishes low progress from errors below 80% progress', (tester) async {
      await tester.pumpWidget(buildApp(
        ProgressOverlayWidget(
          data: const PlanProgressData(todayProgress: 0.5),
        ),
      ));
      final cs = Theme.of(tester.element(find.byType(ProgressOverlayWidget))).colorScheme;

      final textWidget = tester.widget<Text>(find.text('50%'));
      expect(textWidget.style?.color, isNot(cs.error));
    });

    testWidgets('displays tertiary color for 70% progress', (tester) async {
      await tester.pumpWidget(buildApp(
        ProgressOverlayWidget(
          data: const PlanProgressData(todayProgress: 0.7),
        ),
      ));
      final cs = Theme.of(tester.element(find.byType(ProgressOverlayWidget))).colorScheme;

      final textWidget = tester.widget<Text>(find.text('70%'));
      expect(textWidget.style?.color, cs.tertiary);
    });

    testWidgets('distinguishes low progress from errors below 50% progress', (tester) async {
      await tester.pumpWidget(buildApp(
        ProgressOverlayWidget(
          data: const PlanProgressData(todayProgress: 0.3),
        ),
      ));
      final cs = Theme.of(tester.element(find.byType(ProgressOverlayWidget))).colorScheme;

      final textWidget = tester.widget<Text>(find.text('30%'));
      expect(textWidget.style?.color, isNot(cs.error));
    });

    testWidgets('caps badge and bar to 100% when progress exceeds the target',
        (tester) async {
      await tester.pumpWidget(buildApp(
        ProgressOverlayWidget(
          data: const PlanProgressData(todayProgress: 1.5),
        ),
      ));

      expect(find.text('150%'), findsNothing);
      expect(find.text('100%'), findsOneWidget);
      final indicator = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(indicator.value, 1.0);
    });

    testWidgets('empty weeklyProgress hides weekly section', (tester) async {
      await tester.pumpWidget(buildApp(
        ProgressOverlayWidget(
          data: const PlanProgressData(
            weeklyProgress: [],
          ),
        ),
      ));

      expect(find.text('Weekly'), findsNothing);
    });

    testWidgets('non-empty weeklyProgress shows weekly section',
        (tester) async {
      await tester.pumpWidget(buildApp(
        SizedBox(
          height: 500,
          child: ProgressOverlayWidget(
            data: PlanProgressData(
              weeklyProgress: [
                DailyProgress(
                  date: DateTime.now(),
                  plannedMinutes: 15,
                  actualMinutes: 2,
                ),
              ],
            ),
          ),
        ),
      ));

      expect(find.text('Weekly'), findsOneWidget);
      expect(find.text('Actual'), findsOneWidget);
      expect(find.text('Planned'), findsOneWidget);
    });

    testWidgets('shows distinct weekdays and speaks both minute counts',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final week = [
        for (var i = 1; i <= 7; i++)
          DailyProgress(
            date: DateTime(2026, 6, i),
            plannedMinutes: 15,
            actualMinutes: i,
          ),
      ];
      for (final locale in AppLocalizations.supportedLocales) {
        final l10n = lookupAppLocalizations(locale);
        for (final width in [375.0, 1200.0]) {
          tester.view.physicalSize = Size(width, 1200);
          for (final scale in [1.0, 1.5, 2.0]) {
            await tester.pumpWidget(buildApp(
              MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 1200),
                  textScaler: TextScaler.linear(scale),
                ),
                child: ProgressOverlayWidget(
                  data: PlanProgressData(weeklyProgress: week),
                ),
              ),
              locale: locale,
            ));
            await tester.pumpAndSettle();
            for (final day in week) {
              final short = DateFormat.E(l10n.localeName).format(day.date);
              final full = DateFormat.EEEE(l10n.localeName).format(day.date);
              expect(find.text(short), findsOneWidget);
              expect(
                find.bySemanticsLabel(
                  '$full, ${l10n.actual} ${l10n.minutesValue(day.actualMinutes)}, '
                  '${l10n.planned} ${l10n.minutesValue(day.plannedMinutes)}',
                ),
                findsOneWidget,
              );
            }
            expect(tester.takeException(), isNull);
          }
        }
      }
    });

    testWidgets('renders weekly chart legend', (tester) async {
      await tester.pumpWidget(buildApp(
        SizedBox(
          height: 500,
          child: ProgressOverlayWidget(
            data: PlanProgressData(
              weeklyProgress: [
                DailyProgress(date: DateTime.now(), plannedMinutes: 15, actualMinutes: 2),
              ],
            ),
          ),
        ),
      ));

      expect(find.text('Actual'), findsOneWidget);
      expect(find.text('Planned'), findsOneWidget);
    });

    testWidgets('renders containers in weekly chart', (tester) async {
      await tester.pumpWidget(buildApp(
        SizedBox(
          height: 500,
          child: ProgressOverlayWidget(
            data: PlanProgressData(
              weeklyProgress: [
                DailyProgress(date: DateTime.now(), plannedMinutes: 20, actualMinutes: 3),
              ],
            ),
          ),
        ),
      ));

      expect(find.byType(Row), findsWidgets);
    });

    testWidgets('renders cumulative progress with trending up icon', (tester) async {
      await tester.pumpWidget(buildApp(
        ProgressOverlayWidget(
          data: const PlanProgressData(
            completedDays: 10,
            totalPlanDays: 40,
            cumulativeProgress: 0.25,
          ),
        ),
      ));

      expect(find.byIcon(Icons.trending_up), findsOneWidget);
      expect(find.textContaining('10/40 Days'), findsOneWidget);
      expect(find.textContaining('25%'), findsOneWidget);
    });

  });
}
