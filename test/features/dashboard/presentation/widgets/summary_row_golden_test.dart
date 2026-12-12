// Golden (visual) tests for `SummaryRow` using the `flutter_to_image`
// package — the second consumer of the package inside the StudyKing app
// test tree (after DashboardNavCard).
//
// These goldens catch pixel-level regressions (locale-aware number
// formatting, responsive Wrap reflow at phone vs desktop widths,
// light/dark theme contrast, stale-l10n strings) that the structural
// widget tests in `summary_row_test.dart` cannot.
//
// See: docs/development/visual-testing.md

import 'package:flutter/material.dart';
import 'package:studyking/features/dashboard/presentation/widgets/collapsible_card.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/features/dashboard/presentation/widgets/summary_row.dart';

import '../../../../helpers/visual_goldens.dart';

void main() {
  setUpAll(loadScreenshotFonts);
  // The package's `buildGoldenPath` produces root-relative paths such as
  // `test/goldens/summary_row_en_375_light.png`. The default
  // `GoldenFileComparator` roots relative golden keys at the *test file's*
  // directory, so from `test/features/dashboard/.../widgets/` that would look
  // in the wrong place. Override it to root lookups at the project root.

  /// Non-zero stats so the golden images are visually meaningful and locale
  /// differences (e.g. `85.0%` vs `85,0%`) are clearly visible.
  const testStats = OverallStats(
    accuracy: 85,
    totalStudyTimeHours: 12.5,
    dailyActivity: 1234,
    topicsStudied: 1234,
    totalAttempts: 1500,
  );

  visualMatrix(
    'summary_row',
    (locale, mode, scale) => visualApp(
      Builder(
        builder: (context) => SingleChildScrollView(
          padding: ResponsiveUtils.centeredPadding(
            context,
            ResponsiveUtils.screenPadding(context),
            ResponsiveUtils.dashboardMaxWidth,
          ),
          child: const DashboardCard(body: SummaryRow(overallStats: testStats)),
        ),
      ),
      locale,
      mode,
      scale,
    ),
    sizes: const [phone, desktop],
  );
}
