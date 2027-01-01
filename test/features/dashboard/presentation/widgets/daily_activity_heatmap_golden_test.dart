// Golden (visual) tests for `DailyActivityHeatmap` using the `flutter_to_image`
// package — renders the heatmap across locale × theme × size matrices so agents
// can see pixels (overflow, contrast, green-score gradient, locale-dependent day
// labels in Spanish vs English, text-scale readability).
//
// See: docs/development/visual-testing.md

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';

import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/features/dashboard/presentation/widgets/daily_activity_heatmap.dart';

import '../../../../helpers/visual_goldens.dart';

/// Builds a deterministic set of daily-trend entries anchored to a fixed date
/// so goldens are reproducible regardless of when the test runs.
List<DailyTrendEntry> _buildFixedTrend(DateTime anchorDate) {
  return List.generate(7, (i) {
    final day = anchorDate.subtract(Duration(days: 6 - i));
    return DailyTrendEntry(
      date: day,
      attempts: (i + 1) * 5,
      accuracy: 50.0 + (i * 8),
      focusSeconds: (i + 1) * 300,
      sessions: i + 1,
      compositeScore: (i + 1) / 7,
    );
  });
}

void main() {
  setUpAll(loadScreenshotFonts);
  final anchorDate = DateTime(2026, 10, 20);
  // Tall enough for the axis labels at 2x; on the dashboard the page scrolls.
  final sizes = [
    Size(phone.width, 600),
    Size(tablet.width, 900),
    Size(desktop.width, 480),
  ];

  Widget build(
    Locale locale,
    ThemeMode mode,
    double scale, {
    bool largeTargets = false,
  }) {
    final heatmap = Padding(
      padding: const EdgeInsets.all(8),
      child: DailyActivityHeatmap(
        dailyTrend: _buildFixedTrend(anchorDate),
        now: anchorDate,
      ),
    );
    return visualApp(
      largeTargets
          ? Theme(
              data: AppTheme.lightTheme(largeTouchTargets: true),
              child: heatmap,
            )
          : heatmap,
      locale,
      mode,
      scale,
    );
  }

  visualMatrix(
    'daily_activity_heatmap',
    build,
    kind: GoldenKind.widget,
    sizes: sizes,
    sweep: sizes,
  );

  for (final locale in visualLocales) {
    for (final size in sizes) {
      for (final scale in [1.0, 2.0]) {
        testWidgets(
          'heatmap tap targets ${locale.languageCode} ${size.width} ${scale}x',
          (tester) async {
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = size;
            addTearDown(tester.view.reset);
            for (final largeTargets in [false, true]) {
              await tester.pumpWidget(
                build(
                  locale,
                  ThemeMode.light,
                  scale,
                  largeTargets: largeTargets,
                ),
              );
              await tester.pumpAndSettle();
              await tester.tap(
                find.widgetWithIcon(IconButton, Icons.chevron_left),
              );
              await tester.pumpAndSettle();
              await expectLater(
                tester,
                meetsGuideline(androidTapTargetGuideline),
              );
              final buttons = find.byType(IconButton);
              expect(buttons, findsExactly(2));
              final minimum = largeTargets ? 56.0 : 48.0;
              for (final button in buttons.evaluate()) {
                final finder = find.byWidget(button.widget);
                expect((button.widget as IconButton).onPressed, isNotNull);
                final rect = tester.getSize(finder);
                expect(rect.width, greaterThanOrEqualTo(minimum));
                expect(rect.height, greaterThanOrEqualTo(minimum));
              }
              expect(tester.takeException(), isNull);
            }
          },
        );
      }
    }
  }
}
