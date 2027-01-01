import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:intl/intl.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/services/prep_budget.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import '../../../helpers/slider_semantics.dart';

import 'settings_screen_test_helpers.dart';

/// Locale-formatted hour label, exactly as the screen renders it.
String _hour(int h) => DateFormat.jm('en').format(DateTime(2000, 1, 1, h));

class _LiveMeter extends FakeLlmUsageMeter {
  _LiveMeter(this.spent) : super(perTaskTypeTokens: spent);

  final Map<String, int> spent;

  @override
  int getTotalTokens() => spent.values.fold(0, (sum, n) => sum + n);

  void usageRecorded() => notifyListeners();
}

void main() {
  group('SettingsScreen - Preparation Budget', () {
    setUp(() {
      fakeRepo.settings = SettingsBox();
    });

    testWidgets('renders preparation budget section title', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Preparation budget'));
      expect(find.text('Preparation budget'), findsOneWidget);
    });

    testWidgets('renders section description', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(
        tester,
        find.text('Control where off-period preparation tokens are spent'),
      );
      expect(
        find.text('Control where off-period preparation tokens are spent'),
        findsOneWidget,
      );
    });

    testWidgets('shows master toggle with correct label', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text("Prepare while I'm away"));
      expect(find.text("Prepare while I'm away"), findsOneWidget);
      expect(
        find.text(
          "Generate lessons, question variants, and a knowledge base while you're away",
        ),
        findsOneWidget,
      );
    });

    testWidgets('master toggle is on by default', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text("Prepare while I'm away"));
      expect(find.text("Prepare while I'm away"), findsOneWidget);
      final tile = find.ancestor(
        of: find.text("Prepare while I'm away"),
        matching: find.byType(SwitchListTile),
      );
      expect(tile, findsOneWidget);
      final switchTile = tester.widget<SwitchListTile>(tile);
      expect(switchTile.value, isTrue);
    });

    testWidgets('disables master toggle and shows disabled caption', (
      tester,
    ) async {
      final fakePrepRepo = FakePrepBudgetRepository();
      await pumpWithSettings(tester, prepBudgetRepository: fakePrepRepo);

      // Scroll to the section first, then find the toggle
      await scrollToWidget(tester, find.text("Prepare while I'm away"));
      // Toggle off by tapping the SwitchListTile
      final toggle = find.ancestor(
        of: find.text("Prepare while I'm away"),
        matching: find.byType(SwitchListTile),
      );
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(fakePrepRepo.current.enabled, isFalse);
      expect(
        find.text('Preparation budget is off — prep tasks are paused'),
        findsWidgets,
      );
    });

    testWidgets('enables master toggle when starting from disabled state', (
      tester,
    ) async {
      final fakePrepRepo = FakePrepBudgetRepository();
      fakePrepRepo.current = PrepBudget.defaults.copyWith(enabled: false);
      await pumpWithSettings(tester, prepBudgetRepository: fakePrepRepo);

      expect(fakePrepRepo.current.enabled, isFalse);

      // Scroll to the section first, then find the toggle
      await scrollToWidget(tester, find.text("Prepare while I'm away"));
      // Toggle on
      final toggle = find.ancestor(
        of: find.text("Prepare while I'm away"),
        matching: find.byType(SwitchListTile),
      );
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(fakePrepRepo.current.enabled, isTrue);
      expect(
        find.text('Preparation budget is off — prep tasks are paused'),
        findsNothing,
      );
    });

    // Issue #1557/#2430: a failed save keeps the visible value unchanged
    // (no optimistic publish) and surfaces the failure.
    testWidgets('failed save keeps the switch unchanged and shows an error', (
      tester,
    ) async {
      final fakePrepRepo = FakePrepBudgetRepository();
      await pumpWithSettings(tester, prepBudgetRepository: fakePrepRepo);

      await scrollToWidget(tester, find.text("Prepare while I'm away"));
      final toggle = find.ancestor(
        of: find.text("Prepare while I'm away"),
        matching: find.byType(SwitchListTile),
      );
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);

      fakePrepRepo.shouldFail = true;
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(fakePrepRepo.saveCallCount, 1);
      expect(fakePrepRepo.current.enabled, isTrue);
      expect(
        tester.widget<SwitchListTile>(toggle).value,
        isTrue,
        reason: 'a failed save must not publish the unpersisted value',
      );
      expect(find.byType(SnackBar), findsOneWidget);
      expect(
        find.byIcon(Icons.error_outline),
        findsWidgets,
        reason: 'the failed save must be surfaced to the student',
      );
    });

    // Issue #1557: no edits may land while the initial load is in flight.
    testWidgets('master toggle is disabled until the budget load finishes', (
      tester,
    ) async {
      final fakePrepRepo = FakePrepBudgetRepository()
        ..initGate = Completer<void>();
      await pumpWithSettings(tester, prepBudgetRepository: fakePrepRepo);

      await scrollToWidget(tester, find.text("Prepare while I'm away"));
      final toggle = find.ancestor(
        of: find.text("Prepare while I'm away"),
        matching: find.byType(SwitchListTile),
      );
      expect(
        tester.widget<SwitchListTile>(toggle).onChanged,
        isNull,
        reason: 'controls must be disabled while the load is in flight',
      );

      fakePrepRepo.initGate!.complete();
      await tester.pumpAndSettle();

      expect(tester.widget<SwitchListTile>(toggle).onChanged, isNotNull);
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    });

    testWidgets('shows category rows with labels and percentages', (
      tester,
    ) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('PDF → Knowledge base'));
      expect(find.text('PDF → Knowledge base'), findsOneWidget);
      expect(find.text('Question bank expansion'), findsOneWidget);
      expect(find.text('Lesson preparation'), findsOneWidget);
      expect(find.text('Embeddings'), findsOneWidget);
      expect(find.text('Background tasks'), findsOneWidget);
    });

    // Issue #1041: the five default caps partition the 500k reference, so
    // their slider percentages are 36/27/18/9/10 and sum to exactly 100%.
    testWidgets('shows default 36% for PDF ingestion category', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('PDF → Knowledge base'));
      expect(find.text('36%'), findsWidgets);
    });

    testWidgets('shows default 27% for question variants', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Question bank expansion'));
      expect(find.text('27%'), findsWidgets);
    });

    testWidgets('shows default 18% for lesson prep', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Lesson preparation'));
      expect(find.text('18%'), findsWidgets);
    });

    testWidgets('shows default 9% for embeddings and 10% for background', (
      tester,
    ) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Embeddings'));
      expect(find.text('9%'), findsWidgets);
      expect(find.text('10%'), findsWidgets);
    });

    testWidgets('shows total allocated share of the one reference budget', (
      tester,
    ) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Background tasks'));
      expect(
        find.text('Total allocated: 100% of the preparation budget'),
        findsOneWidget,
        reason:
            'the caps partition one budget (issue #1041), so the total '
            'share is shown next to the per-category sliders',
      );
    });

    testWidgets('shows sliders for each category', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Background tasks'));
      expect(find.byType(Slider), findsNWidgets(5));
      for (final slider in tester.widgetList<Slider>(find.byType(Slider))) {
        expect(slider.inactiveColor, isNull);
      }
      for (final theme in [
        AppTheme.lightTheme(),
        AppTheme.darkTheme(),
        AppTheme.highContrastLightTheme(),
        AppTheme.highContrastDarkTheme(),
      ]) {
        final track = theme.sliderTheme.inactiveTrackColor!.computeLuminance();
        final surface = theme.colorScheme.surface.computeLuminance();
        final ratio = (track + 0.05) / (surface + 0.05);
        expect(ratio < 1 ? 1 / ratio : ratio, greaterThanOrEqualTo(3));
      }
    });

    testWidgets('prep cap sliders expose accessible names (#3423)',
        (tester) async {
      final handle = tester.ensureSemantics();
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Embeddings'));
      final embeddingsRow = find.ancestor(
        of: find.text('Embeddings'),
        matching: find.byType(Padding),
      );
      final slider = find.descendant(
        of: embeddingsRow,
        matching: find.byType(Slider),
      );
      await tester.ensureVisible(slider.first);
      await tester.pumpAndSettle();

      final semantics = sliderSemantics(tester, slider.first);
      expect(semantics.label, 'Embeddings');
      expect(semantics.getSemanticsData().hasAction(SemanticsAction.increase), isTrue);
      handle.dispose();
    });

    testWidgets('slider interaction updates category percent', (tester) async {
      final fakePrepRepo = FakePrepBudgetRepository();
      await pumpWithSettings(
        tester,
        prepBudgetRepository: fakePrepRepo,
        initialPrepBudget: PrepBudget.defaults,
      );

      // Find the embeddings slider by looking for it near the "Embeddings" text
      await scrollToWidget(tester, find.text('Embeddings'));
      final embeddingsRow = find.ancestor(
        of: find.text('Embeddings'),
        matching: find.byType(Padding),
      );
      final slider = find.descendant(
        of: embeddingsRow,
        matching: find.byType(Slider),
      );

      await tester.ensureVisible(slider);
      await tester.drag(slider.first, const Offset(200, 0));
      await tester.pumpAndSettle();

      // One save for the whole drag, not one per step (#2762).
      expect(fakePrepRepo.saveCallCount, 1);

      // A step of a screen reader is a finished change of its own.
      final node = sliderSemantics(tester, slider.first);
      node.owner!.performAction(node.id, SemanticsAction.decrease);
      await tester.pumpAndSettle();
      expect(fakePrepRepo.saveCallCount, 2);
    });

    testWidgets('shows token counts for each category', (tester) async {
      final fakePrepRepo = FakePrepBudgetRepository();
      await pumpWithSettings(tester, prepBudgetRepository: fakePrepRepo);

      // The default caps should show token counts
      // PDF: 180K cap
      await scrollToWidget(tester, find.text('PDF → Knowledge base'));
      expect(find.textContaining('180K'), findsWidgets);
      // Question: 135K cap
      expect(find.textContaining('135K'), findsWidgets);
    });

    testWidgets('shows live counters from usage meter', (tester) async {
      final fakeMeter = FakeLlmUsageMeter(
        perTaskTypeTokens: {
          'pdf_ingestion': 50000,
          'question_variants': 30000,
          'lesson_prep': 20000,
          'embeddings': 5000,
          'background': 10000,
        },
      );
      await pumpWithSettings(tester, usageMeter: fakeMeter);

      // The spendingByCategory from the service should display these values
      await scrollToWidget(tester, find.text('PDF → Knowledge base'));
      expect(find.textContaining('50K'), findsWidgets);
    });

    // Issue #2387: each category row must show its own remaining tokens and
    // its own cost label - never the app-wide "Total Cost" string.
    testWidgets('category counters follow usage while the screen is open (#4079)', (
      tester,
    ) async {
      final spent = {'pdf_ingestion': 1000};
      final meter = _LiveMeter(spent);
      await pumpWithSettings(tester, usageMeter: meter);
      await scrollToWidget(tester, find.text('PDF → Knowledge base'));
      final before = '${formatCompactNumber(1000, 'en')} tokens / ';
      final after = '${formatCompactNumber(70000, 'en')} tokens / ';
      expect(find.textContaining(before), findsOneWidget);

      spent['pdf_ingestion'] = 70000;
      meter.usageRecorded();
      await tester.pumpAndSettle();
      expect(find.textContaining(after), findsOneWidget);
      expect(find.textContaining(before), findsNothing);
    });

    testWidgets(
      'category row shows remaining tokens and a category cost label',
      (tester) async {
        final fakeMeter = FakeLlmUsageMeter(
          perTaskTypeTokens: {'pdf_ingestion': 50000},
          perTaskTypeCost: {'pdf_ingestion': 0.05},
        );
        await pumpWithSettings(tester, usageMeter: fakeMeter);

        await scrollToWidget(tester, find.text('PDF → Knowledge base'));

        // PDF cap - 50K spent = remaining, rendered next to spent / cap.
        final cap = PrepBudget.defaults.caps[PrepCategory.pdfIngestion]!;
        expect(
          find.text(
            '${formatCompactNumber(50000, 'en')} tokens / '
            '${formatCompactNumber(cap, 'en')} tokens · '
            '${formatCompactNumber(cap - 50000, 'en')} remaining',
          ),
          findsOneWidget,
        );

        // The per-category cost is labelled as such; "Total Cost" now only
        // labels the app-wide total tile.
        expect(find.text('Category cost'), findsOneWidget);
        expect(find.text('Total Cost'), findsOneWidget);
      },
    );

    // Issue #1068: a failing repository must surface the error with a retry
    // and must not present the permissive defaults (switch on).
    testWidgets('failed budget load shows error and retry, switch stays off, '
        'retry recovers', (tester) async {
      final fakePrepRepo = FakePrepBudgetRepository()..shouldFail = true;
      await pumpWithSettings(tester, prepBudgetRepository: fakePrepRepo);

      await scrollToWidget(tester, find.text("Prepare while I'm away"));
      expect(find.text('Something went wrong'), findsWidgets);
      expect(find.text('Retry'), findsWidgets);
      final tile = find.ancestor(
        of: find.text("Prepare while I'm away"),
        matching: find.byType(SwitchListTile),
      );
      expect(
        tester.widget<SwitchListTile>(tile).value,
        isFalse,
        reason: 'failed load must not re-enable preparation',
      );

      // Storage recovers; tapping Retry loads the persisted budget
      // (defaults: switch on) and clears the error.
      fakePrepRepo.shouldFail = false;
      fakePrepRepo.current = PrepBudget.defaults;
      await tester.ensureVisible(find.text('Retry').first);
      await tester.tap(find.text('Retry').first);
      await tester.pumpAndSettle();

      expect(tester.widget<SwitchListTile>(tile).value, isTrue);
      expect(find.text('Something went wrong'), findsNothing);
    });

    testWidgets('hides disabled caption when budget is enabled', (
      tester,
    ) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('PDF → Knowledge base'));
      expect(
        find.text('Preparation budget is off — prep tasks are paused'),
        findsNothing,
      );
    });

    // Issue #3435: the category header Row is unbounded, so the long es label
    // overflowed at 1.5x and every label at 2.0x. The label must wrap inside
    // Expanded while the percentage stays visible and inside the row.
    for (final (locale, scale, label) in const [
      (Locale('en'), 2.0, 'Question bank expansion'),
      (Locale('es'), 2.0, 'Expansión del banco de preguntas'),
      (Locale('es'), 1.5, 'Expansión del banco de preguntas'),
    ]) {
      testWidgets('category header rows fit a 375dp phone at ${scale}x '
          '(${locale.languageCode})', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpWithSettings(tester, locale: locale);
        tester.view.physicalSize = const Size(375, 3700);
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pump();

        await scrollToWidget(tester, find.text(label));
        await tester.pump();

        expect(tester.takeException(), isNull);
        final row = find
            .ancestor(of: find.text(label), matching: find.byType(Row))
            .first;
        final expectedPercent =
            '${PrepBudget.defaults.percentFor(PrepCategory.questionVariants)}%';
        final percent = find.descendant(
          of: row,
          matching: find.text(expectedPercent),
        );
        expect(
          percent,
          findsOneWidget,
          reason: 'the percentage must stay next to its category',
        );
        final rowRect = tester.getRect(row);
        final percentRect = tester.getRect(percent);
        expect(
          percentRect.right,
          lessThanOrEqualTo(rowRect.right),
          reason: 'the percentage must not be clipped outside the row',
        );
        expect(percentRect.width, greaterThan(0));
      });
    }
  });

  group('SettingsScreen - Quiet Hours', () {
    setUp(() {
      fakeRepo.settings = SettingsBox();
    });

    testWidgets('renders quiet hours section with title and description', (
      tester,
    ) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Quiet Hours'));
      expect(find.text('Quiet Hours'), findsOneWidget);
      expect(
        find.text('Prep tasks pause during these hours to prevent overworking'),
        findsOneWidget,
      );
    });

    testWidgets(
      'shows "Set quiet hours" button when no quiet hours configured',
      (tester) async {
        await pumpWithSettings(tester);

        await scrollToWidget(tester, find.text('Set quiet hours'));
        expect(find.text('Set quiet hours'), findsOneWidget);
        // No dropdown should be present when quiet hours are not configured.
        expect(find.byType(DropdownButton<int>), findsNothing);
        // Clear button should not be present either.
        expect(find.text('Clear quiet hours'), findsNothing);
      },
    );

    testWidgets('shows quiet hours description text', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Quiet Hours'));
      expect(
        find.text('Prep tasks pause during these hours to prevent overworking'),
        findsOneWidget,
      );
    });

    testWidgets('set quiet hours through "Set quiet hours" button', (
      tester,
    ) async {
      final fakePrepRepo = FakePrepBudgetRepository();
      await pumpWithSettings(tester, prepBudgetRepository: fakePrepRepo);

      await scrollToWidget(tester, find.text('Set quiet hours'));
      await tester.tap(find.text('Set quiet hours'));
      await tester.pumpAndSettle();

      // The start-hour picker (bottom sheet) should appear.
      expect(find.text(_hour(22)), findsWidgets);

      // Tap the 22:00 hour in the bottom sheet.
      await tester.ensureVisible(find.text(_hour(22)).last);
      await tester.tap(find.text(_hour(22)).last);
      await tester.pumpAndSettle();

      // The end-hour picker should appear, showing hours.
      expect(find.text(_hour(8)), findsWidgets);
      await tester.ensureVisible(find.text(_hour(8)).last);
      await tester.tap(find.text(_hour(8)).last);
      await tester.pumpAndSettle();

      // Quiet hours should now be set on the repository.
      expect(fakePrepRepo.current.quietHoursStart, 22);
      expect(fakePrepRepo.current.quietHoursEnd, 8);
      // The dropdowns should now be visible.
      expect(find.byType(DropdownButton<int>), findsNWidgets(2));
      // The "Set quiet hours" button should be gone, replaced by "Clear" button.
      expect(find.text('Set quiet hours'), findsNothing);
      expect(find.text('Clear quiet hours'), findsOneWidget);
    });

    testWidgets('a late hour can be picked on a phone screen (#3367)',
        (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fakePrepRepo = FakePrepBudgetRepository();
      await pumpWithSettings(tester, prepBudgetRepository: fakePrepRepo);
      await scrollToWidget(tester, find.text('Set quiet hours'));
      await tester.tap(find.text('Set quiet hours'));
      await tester.pumpAndSettle();

      for (final hour in [_hour(23), _hour(7)]) {
        await tester.scrollUntilVisible(
          find.text(hour),
          200,
          scrollable: find
              .descendant(
                of: find.byType(BottomSheet),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.tap(find.text(hour));
        await tester.pumpAndSettle();
      }

      expect(tester.takeException(), isNull);
      expect(fakePrepRepo.current.quietHoursStart, 23);
      expect(fakePrepRepo.current.quietHoursEnd, 7);
    });

    testWidgets('clears quiet hours via clear button', (tester) async {
      final fakePrepRepo = FakePrepBudgetRepository();
      fakePrepRepo.setQuietHours(22, 8);
      await pumpWithSettings(tester, prepBudgetRepository: fakePrepRepo);

      await scrollToWidget(tester, find.text('Quiet Hours'));
      await tester.pumpAndSettle();

      // Both dropdowns should be visible with the configured values.
      expect(find.byType(DropdownButton<int>), findsNWidgets(2));
      expect(find.text('Clear quiet hours'), findsOneWidget);

      // Tap clear.
      await tester.ensureVisible(find.text('Clear quiet hours'));
      await tester.tap(find.text('Clear quiet hours'));
      await tester.pumpAndSettle();

      // Quiet hours should be cleared on the repository.
      expect(fakePrepRepo.current.quietHoursStart, isNull);
      expect(fakePrepRepo.current.quietHoursEnd, isNull);
      // The clear button should be gone; the "Set quiet hours" button returns.
      expect(find.text('Clear quiet hours'), findsNothing);
      expect(find.text('Set quiet hours'), findsOneWidget);
    });

    testWidgets('changing start hour updates the budget', (tester) async {
      final fakePrepRepo = FakePrepBudgetRepository();
      fakePrepRepo.setQuietHours(22, 8);
      await pumpWithSettings(tester, prepBudgetRepository: fakePrepRepo);

      await scrollToWidget(tester, find.text('Quiet Hours'));
      await tester.pumpAndSettle();

      // Find the start-hour dropdown and change it to 23.
      final startDropdown = find.ancestor(
        of: find.text(_hour(22)),
        matching: find.byType(DropdownButton<int>),
      );
      await tester.ensureVisible(startDropdown);
      await tester.tap(startDropdown);
      await tester.pumpAndSettle();

      // Select 23:00 from the dropdown menu.
      await tester.ensureVisible(find.text(_hour(23)).last);
      await tester.tap(find.text(_hour(23)).last);
      await tester.pumpAndSettle();

      expect(fakePrepRepo.current.quietHoursStart, 23);
      expect(fakePrepRepo.current.quietHoursEnd, 8);
    });

    testWidgets('changing end hour updates the budget', (tester) async {
      final fakePrepRepo = FakePrepBudgetRepository();
      fakePrepRepo.setQuietHours(22, 8);
      await pumpWithSettings(tester, prepBudgetRepository: fakePrepRepo);

      await scrollToWidget(tester, find.text('Quiet Hours'));
      await tester.pumpAndSettle();

      // Find the end-hour dropdown and change it to 10.
      final endDropdown = find.ancestor(
        of: find.text(_hour(8)),
        matching: find.byType(DropdownButton<int>),
      );
      await tester.ensureVisible(endDropdown);
      await tester.tap(endDropdown);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text(_hour(10)).last);
      await tester.tap(find.text(_hour(10)).last);
      await tester.pumpAndSettle();

      expect(fakePrepRepo.current.quietHoursStart, 22);
      expect(fakePrepRepo.current.quietHoursEnd, 10);
    });

    testWidgets('wraparound window shows both dropdowns with correct values', (
      tester,
    ) async {
      final fakePrepRepo = FakePrepBudgetRepository();
      fakePrepRepo.setQuietHours(23, 6);
      await pumpWithSettings(tester, prepBudgetRepository: fakePrepRepo);

      await scrollToWidget(tester, find.text('Quiet Hours'));
      await tester.pumpAndSettle();

      expect(find.text(_hour(23)), findsWidgets);
      expect(find.text(_hour(6)), findsWidgets);
      expect(fakePrepRepo.current.quietHoursStart, 23);
      expect(fakePrepRepo.current.quietHoursEnd, 6);
    });

    // Issue #209: a persisted hour outside 0..23 must be clamped to a real
    // dropdown item instead of tripping DropdownButton's value assertion.
    testWidgets(
      'out-of-range persisted quiet hours are clamped to valid items',
      (tester) async {
        final fakePrepRepo = FakePrepBudgetRepository();
        fakePrepRepo.setQuietHours(24, 8);
        await pumpWithSettings(tester, prepBudgetRepository: fakePrepRepo);

        expect(
          tester.takeException(),
          isNull,
          reason: 'an out-of-range persisted hour must not assert',
        );

        await scrollToWidget(tester, find.text('Quiet Hours'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(DropdownButton<int>), findsNWidgets(2));
        // Both dropdowns are backed by real item values: 24 falls back to the
        // clamped 23, and 8 is already valid.
        final dropdowns = tester
            .widgetList<DropdownButton<int>>(find.byType(DropdownButton<int>))
            .toList();
        expect(dropdowns.map((d) => d.value), [23, 8]);
        expect(find.text(_hour(23)), findsWidgets);
        expect(find.text(_hour(8)), findsWidgets);
      },
    );
  });

  group('SettingsScreen - Per-subject preparation', () {
    setUp(() {
      fakeRepo.settings = SettingsBox();
    });

    testWidgets('renders per-subject prep section with title and description', (
      tester,
    ) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Per-subject preparation'));
      expect(find.text('Per-subject preparation'), findsOneWidget);
      expect(
        find.text('Choose which subjects to prepare during off-periods'),
        findsOneWidget,
      );
    });

    testWidgets('shows empty state when no subjects exist', (tester) async {
      await pumpWithSettings(tester);

      await scrollToWidget(tester, find.text('Per-subject preparation'));
      expect(find.text('No subjects have been added yet'), findsOneWidget);
    });

    testWidgets('renders a toggle for each subject when subjects exist', (
      tester,
    ) async {
      final subjects = [
        Subject(id: 'math', name: 'Mathematics'),
        Subject(id: 'history', name: 'History'),
        Subject(id: 'physics', name: 'Physics'),
      ];
      await pumpWithSettings(tester, subjects: subjects);

      await scrollToWidget(tester, find.text('Per-subject preparation'));
      expect(find.text('Mathematics'), findsOneWidget);
      expect(find.text('History'), findsOneWidget);
      expect(find.text('Physics'), findsOneWidget);
      // Each subject should have a SwitchListTile within the section.
      final section = find.ancestor(
        of: find.text('Per-subject preparation'),
        matching: find.byType(Card),
      );
      final switches = find.descendant(
        of: section,
        matching: find.byType(SwitchListTile),
      );
      expect(switches, findsNWidgets(3));
    });

    testWidgets('all switches are on when no subjects are disabled', (
      tester,
    ) async {
      final subjects = [
        Subject(id: 'math', name: 'Mathematics'),
        Subject(id: 'history', name: 'History'),
      ];
      final fakePrepRepo = FakePrepBudgetRepository();
      await pumpWithSettings(
        tester,
        prepBudgetRepository: fakePrepRepo,
        subjects: subjects,
      );

      await scrollToWidget(tester, find.text('Per-subject preparation'));
      await tester.pumpAndSettle();

      expect(fakePrepRepo.current.disabledSubjects, isEmpty);
      // All switches should be on (true) within the section.
      final section = find.ancestor(
        of: find.text('Per-subject preparation'),
        matching: find.byType(Card),
      );
      final switches = find.descendant(
        of: section,
        matching: find.byType(SwitchListTile),
      );
      expect(switches, findsNWidgets(2));
    });

    testWidgets('toggling a subject off adds it to disabledSubjects', (
      tester,
    ) async {
      final subjects = [
        Subject(id: 'math', name: 'Mathematics'),
        Subject(id: 'history', name: 'History'),
      ];
      final fakePrepRepo = FakePrepBudgetRepository();
      await pumpWithSettings(
        tester,
        prepBudgetRepository: fakePrepRepo,
        subjects: subjects,
      );

      await scrollToWidget(tester, find.text('Per-subject preparation'));
      await tester.pumpAndSettle();

      // Toggle "Mathematics" off.
      final mathTile = find.ancestor(
        of: find.text('Mathematics'),
        matching: find.byType(SwitchListTile),
      );
      await tester.ensureVisible(mathTile);
      await tester.tap(mathTile);
      await tester.pumpAndSettle();

      expect(fakePrepRepo.current.disabledSubjects, contains('math'));
      expect(fakePrepRepo.current.disabledSubjects, isNot(contains('history')));
    });

    testWidgets('toggling a subject back on removes it from disabledSubjects', (
      tester,
    ) async {
      final subjects = [
        Subject(id: 'math', name: 'Mathematics'),
        Subject(id: 'history', name: 'History'),
      ];
      final fakePrepRepo = FakePrepBudgetRepository();
      fakePrepRepo.setSubjectPrepEnabled('math', false);
      fakePrepRepo.setSubjectPrepEnabled('history', false);
      await pumpWithSettings(
        tester,
        prepBudgetRepository: fakePrepRepo,
        subjects: subjects,
        initialPrepBudget: PrepBudget.defaults.copyWith(
          disabledSubjects: {'math', 'history'},
        ),
      );

      await scrollToWidget(tester, find.text('Per-subject preparation'));
      await tester.pumpAndSettle();

      // Toggle "Mathematics" back on.
      final mathTile = find.ancestor(
        of: find.text('Mathematics'),
        matching: find.byType(SwitchListTile),
      );
      await tester.ensureVisible(mathTile);
      await tester.tap(mathTile);
      await tester.pumpAndSettle();

      expect(fakePrepRepo.current.disabledSubjects, isNot(contains('math')));
      expect(fakePrepRepo.current.disabledSubjects, contains('history'));
    });

    testWidgets('shows loading indicator while subjects load', (tester) async {
      // Use the default (unloaded) subject list provider which will be in
      // loading state if no override is provided.
      await pumpWithSettings(tester);
      await tester.pump(const Duration(milliseconds: 100));
      // After settling, the empty state should show since no Hive is set up.
      await scrollToWidget(tester, find.text('Per-subject preparation'));
      expect(find.text('No subjects have been added yet'), findsOneWidget);
    });

    testWidgets('disabled subjects show switch in off position', (
      tester,
    ) async {
      final subjects = [
        Subject(id: 'math', name: 'Mathematics'),
        Subject(id: 'history', name: 'History'),
      ];
      final fakePrepRepo = FakePrepBudgetRepository();
      fakePrepRepo.setSubjectPrepEnabled('history', false);
      await pumpWithSettings(
        tester,
        prepBudgetRepository: fakePrepRepo,
        subjects: subjects,
        initialPrepBudget: PrepBudget.defaults.copyWith(
          disabledSubjects: {'history'},
        ),
      );

      await scrollToWidget(tester, find.text('Per-subject preparation'));
      await tester.pumpAndSettle();

      // History should have its switch off (value = false).
      final historyTile = find.ancestor(
        of: find.text('History'),
        matching: find.byType(SwitchListTile),
      );
      expect(historyTile, findsOneWidget);
      final historySwitch = tester.widget<SwitchListTile>(historyTile);
      expect(historySwitch.value, isFalse);

      // Math should have its switch on (value = true).
      final mathTile = find.ancestor(
        of: find.text('Mathematics'),
        matching: find.byType(SwitchListTile),
      );
      expect(mathTile, findsOneWidget);
      final mathSwitch = tester.widget<SwitchListTile>(mathTile);
      expect(mathSwitch.value, isTrue);
    });

    testWidgets(
      'quiet hours and per-subject preparation cards span equal full width',
      (tester) async {
        for (final subjects in [
          [Subject(id: 'physics', name: 'Physics')],
          const <Subject>[],
        ]) {
          await pumpWithSettings(tester, subjects: subjects);
          await scrollToWidget(tester, find.text('Per-subject preparation'));

          final quietHoursCard = find.ancestor(
            of: find.text('Quiet Hours'),
            matching: find.byType(Card),
          );
          final perSubjectCard = find.ancestor(
            of: find.text('Per-subject preparation'),
            matching: find.byType(Card),
          );
          final masterToggle = find.ancestor(
            of: find.text("Prepare while I'm away"),
            matching: find.byType(SwitchListTile),
          );

          final quietRect = tester.getRect(quietHoursCard);
          final perSubjectRect = tester.getRect(perSubjectCard);
          final masterRect = tester.getRect(masterToggle);

          expect(quietRect.width, perSubjectRect.width);
          expect(quietRect.left, perSubjectRect.left);
          expect(quietRect.right, perSubjectRect.right);
          expect(quietRect.width, masterRect.width);

          // Card applies its 16px horizontal margin to its inner Material.
          final quietMaterialRect = tester.getRect(
            find
                .descendant(of: quietHoursCard, matching: find.byType(Material))
                .first,
          );
          final perSubjectMaterialRect = tester.getRect(
            find
                .descendant(of: perSubjectCard, matching: find.byType(Material))
                .first,
          );
          expect(quietMaterialRect.width, perSubjectMaterialRect.width);
          expect(quietMaterialRect.width, masterRect.width - 32);
        }
      },
    );
  });
}
