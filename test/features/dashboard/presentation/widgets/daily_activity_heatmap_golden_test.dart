// Golden (visual) tests for `DailyActivityHeatmap` using the `flutter_to_image`
// package — renders the heatmap across locale × theme × size matrices so agents
// can see pixels (overflow, contrast, green-score gradient, locale-dependent day
// labels in Spanish vs English, text-scale readability).
//
// See: docs/development/visual-testing.md

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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
      accuracy: 50.0 + (i * 10),
      focusSeconds: (i + 1) * 300,
      sessions: i + 1,
      compositeScore: (i + 1) / 7,
    );
  });
}

void main() {
  setUpAll(loadScreenshotFonts);
  // A fixed "today" value so goldens are reproducible regardless of when
  // the test runs — the heatmap anchors its grid from 7 days before this date.
  final kAnchorDate = DateTime(2026, 10, 20);

  visualMatrix(
    'daily_activity_heatmap',
    (locale, mode, scale) => visualApp(
      Padding(
        padding: const EdgeInsets.all(8),
        child: DailyActivityHeatmap(
          dailyTrend: _buildFixedTrend(kAnchorDate),
          now: kAnchorDate,
        ),
      ),
      locale,
      mode,
      scale,
    ),
    sizes: const [Size(375, 400), Size(1200, 400)],
    sweep: const [Size(375, 400), Size(1200, 400)],
  );
}
