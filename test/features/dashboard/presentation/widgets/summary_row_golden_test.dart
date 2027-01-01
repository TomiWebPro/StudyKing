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

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/features/dashboard/presentation/widgets/collapsible_card.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/features/dashboard/presentation/widgets/summary_row.dart';

import '../../../../helpers/visual_goldens.dart';

void main() {
  setUpAll(loadScreenshotFonts);
  // Widget goldens are written under `test/goldens/widgets/` with
  // root-relative paths such as
  // `test/goldens/widgets/summary_row_en_390_light.png`. The default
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

  for (final state in [
    'summary_row',
    'summary_row_empty',
    'summary_row_error',
  ]) {
    visualMatrix(
      state,
      (locale, mode, scale) => visualApp(
        Builder(
          builder: (context) => SingleChildScrollView(
            padding: ResponsiveUtils.centeredPadding(
              context,
              ResponsiveUtils.screenPadding(context),
              ResponsiveUtils.dashboardMaxWidth,
            ),
            child: DashboardCard(
              asyncValue: state == 'summary_row_error'
                  ? const AsyncValue<OverallStats>.error(
                      'offline',
                      StackTrace.empty,
                    )
                  : null,
              errorWidget: ErrorRetryWidget(
                title: AppLocalizations.of(context)!.dashboardLoadFailed,
                onRetry: () {},
              ),
              body: SummaryRow(
                overallStats: state == 'summary_row'
                    ? testStats
                    : const OverallStats(),
              ),
            ),
          ),
        ),
        locale,
        mode,
        scale,
      ),
      kind: GoldenKind.widget,
      sizes: const [phone, tablet, desktop],
      // The unit suffix only changes with text scale, so sweep the phone size
      // for the populated state (1x/1.5x/2x goldens).
      sweep: state == 'summary_row' ? const [phone] : const [],
    );
  }
}
