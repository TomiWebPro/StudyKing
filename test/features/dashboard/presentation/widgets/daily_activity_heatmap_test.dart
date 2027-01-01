import 'dart:ui' show PointerDeviceKind, SemanticsAction;
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/utils/color_utils.dart';
import 'package:studyking/core/widgets/chart_legend.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/features/dashboard/presentation/widgets/daily_activity_heatmap.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

Widget _buildTestApp(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );
}

void main() {
  group('DailyActivityHeatmap', () {
    for (final (name, theme) in [
      ('light', AppTheme.lightTheme()),
      ('dark', AppTheme.darkTheme()),
    ]) {
      testWidgets('steps can be told apart in $name', (tester) async {
        final levels = DailyActivityHeatmap.levelsOf(theme);
        expect(levels, hasLength(5));
        for (var i = 1; i < levels.length; i++) {
          expect(
            ColorUtils.contrastRatio(levels[i - 1], levels[i]),
            greaterThanOrEqualTo(3),
            reason: '$name ${i - 1} to $i',
          );
        }
      });
    }
    for (final (name, theme) in [
      ('paper', AppTheme.archive1999Theme(brightness: Brightness.light)),
      ('night', AppTheme.archive1999Theme(brightness: Brightness.dark)),
    ]) {
      testWidgets('1999: one ink gets stronger in $name', (tester) async {
        final levels = DailyActivityHeatmap.levelsOf(theme);
        expect(levels, hasLength(5));
        final light = [for (final c in levels) c.computeLuminance()];
        final up = light.last > light.first;
        for (var i = 1; i < levels.length; i++) {
          expect(light[i] > light[i - 1], up, reason: '${i - 1} to $i');
          expect(
            ColorUtils.contrastRatio(levels[i - 1], levels[i]),
            greaterThanOrEqualTo(1.6),
            reason: '${i - 1} to $i',
          );
          // The steps are closer together, so the bar has to be clear.
          expect(
            ColorUtils.contrastRatio(
              levels[i],
              ColorUtils.contrastingTextColor(levels[i]),
            ),
            greaterThanOrEqualTo(3),
            reason: 'bar $i',
          );
        }
      });
    }
    for (final (width, locale, rtl) in [
      (375, 'en', false),
      (375, 'es', true),
      (1200, 'es', false),
      (1200, 'en', true),
    ]) {
      testWidgets(
        'one keyboard stop navigates days at $width in $locale RTL $rtl',
        (tester) async {
          await initializeDateFormatting();
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(width.toDouble(), 900);
          addTearDown(tester.view.reset);
          final today = DateTime(2026, 10, 23);
          final first = DateTime(2026, 10, 19 - 52 * 7);
          await tester.pumpWidget(
            MaterialApp(
              locale: Locale(locale),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: rtl ? AppTheme.darkTheme() : AppTheme.lightTheme(),
              home: Scaffold(
                body: Directionality(
                  textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                  child: MediaQuery(
                    data: MediaQueryData(
                      textScaler: TextScaler.linear(rtl ? 2 : 1),
                    ),
                    child: DailyActivityHeatmap(
                      now: today,
                      dailyTrend: [
                        DailyTrendEntry(
                          date: today,
                          attempts: 2,
                          compositeScore: 0.75,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          Future<void> press(LogicalKeyboardKey key) async {
            await tester.sendKeyEvent(key);
            await tester.pumpAndSettle();
          }

          void checkDay(DateTime date) {
            expect(
              find.textContaining(DateFormat.yMMMd(locale).format(date)),
              findsOneWidget,
            );
            final cell = find.byKey(ValueKey(date));
            final view = tester.getRect(find.byType(SingleChildScrollView));
            expect(view.contains(tester.getCenter(cell)), isTrue);
          }

          final grid = find.byKey(const ValueKey('heatmap-focus'));
          Border? focusRing() => (tester.widget<DecoratedBox>(grid).decoration
                  as BoxDecoration).border as Border?;
          expect(focusRing(), isNull);
          await press(LogicalKeyboardKey.tab);
          final colors = Theme.of(tester.element(grid)).colorScheme;
          expect(focusRing()?.top.color, colors.onSurface);
          final a = colors.onSurface.computeLuminance() + 0.05;
          final b = colors.surface.computeLuminance() + 0.05;
          expect(a > b ? a / b : b / a, greaterThanOrEqualTo(3));
          expect(
            FocusManager.instance.primaryFocus?.debugLabel,
            'DailyActivityHeatmap',
          );
          final box = tester.widget<Container>(
            find
                .descendant(
                  of: find.byKey(ValueKey(today)),
                  matching: find.byType(Container),
                )
                .first,
          );
          final fill = box.decoration! as BoxDecoration;
          final ring = (fill.border! as Border).top;
          expect(ring.width, 2);
          final levels = [
            ring.color.computeLuminance(),
            fill.color!.computeLuminance(),
          ]..sort();
          expect(
            (levels.last + .05) / (levels.first + .05),
            greaterThanOrEqualTo(3),
          );
          await press(LogicalKeyboardKey.enter);
          checkDay(today);
          await press(
            rtl ? LogicalKeyboardKey.arrowRight : LogicalKeyboardKey.arrowLeft,
          );
          checkDay(DateTime(2026, 10, 22));
          await press(
            rtl ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowRight,
          );
          checkDay(today);
          await press(LogicalKeyboardKey.pageUp);
          expect(
            find.textContaining(DateFormat.yMMMd(locale).format(today)),
            findsNothing,
          );
          await press(LogicalKeyboardKey.pageDown);
          checkDay(today);
          await press(LogicalKeyboardKey.home);
          checkDay(first);
          await press(LogicalKeyboardKey.end);
          await press(LogicalKeyboardKey.space);
          checkDay(today);
        },
      );
    }

    testWidgets(
      'screen reader paging and day steps keep the selected week visible',
      (tester) async {
        final anchor = DateTime(2026, 10, 23);
        await tester.pumpWidget(
          _buildTestApp(
            SizedBox(
              width: 375,
              child: DailyActivityHeatmap(now: anchor, dailyTrend: const []),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final summary = find.bySemanticsLabel(RegExp('Activity on 0 days'));
        final node = tester.getSemantics(summary);
        final data = node.getSemanticsData();
        expect(data.hasAction(SemanticsAction.scrollLeft), isTrue);
        expect(data.hasAction(SemanticsAction.scrollRight), isTrue);
        final viewport = find.byType(SingleChildScrollView);
        final scroll = tester
            .widget<SingleChildScrollView>(viewport)
            .controller!;
        expect(scroll.offset, 0);
        for (final action in [
          SemanticsAction.scrollRight,
          SemanticsAction.scrollRight,
          SemanticsAction.decrease,
          SemanticsAction.increase,
        ]) {
          final current = tester.getSemantics(summary);
          current.owner!.performAction(current.id, action);
          await tester.pumpAndSettle();
          expect(scroll.offset, greaterThan(0));
          final announcement = tester.getSemantics(summary).value;
          final day = DateFormat.yMMMd(
            'en',
          ).parse(announcement.split(':').first);
          final rect = tester.getRect(find.byKey(ValueKey(day)));
          final view = tester.getRect(viewport);
          expect(rect.left, greaterThanOrEqualTo(view.left - 0.1));
          expect(rect.right, lessThanOrEqualTo(view.right + 0.1));
          expect(
            find.ancestor(
              of: find.text(announcement),
              matching: find.byWidgetPredicate(
                (w) => w is Semantics && w.properties.liveRegion == true,
              ),
            ),
            findsOneWidget,
          );
        }
      },
    );

    testWidgets(
      'whole weeks and month labels fit, legend tracks the final week',
      (tester) async {
        final anchor = DateTime(2026, 10, 23);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        for (final (width, scale) in [
          (375.0, 1.0),
          (375.0, 2.0),
          (1200.0, 1.0),
          (1200.0, 2.0),
        ]) {
          tester.view.physicalSize = Size(width, 800);
          await tester.pumpWidget(
            _buildTestApp(
              MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: DailyActivityHeatmap(now: anchor, dailyTrend: const []),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final strip = tester.getRect(find.byType(SingleChildScrollView));
          expect(strip.right, closeTo(width, .01));
          final cell = tester.getSize(find.byKey(ValueKey(anchor)));
          final phone = width == 375;
          final visibleWeeks = strip.width / cell.width;
          expect(visibleWeeks, closeTo(phone ? visibleWeeks.floor() : 53, .01));
          expect(
            tester.getRect(find.text('31+')).right,
            closeTo(strip.right, 1),
          );
          expect(find.text('Oct 2026'), findsOneWidget);
          expect(find.text('Oct 2025'), phone ? findsNothing : findsOneWidget);
          expect(
            tester
                .widgetList<Scrollbar>(find.byType(Scrollbar))
                .any((bar) => bar.thumbVisibility == true),
            phone,
          );
          final scroll = tester
              .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
              .controller!;
          if (!phone) expect(scroll.position.maxScrollExtent, closeTo(0, .01));
          scroll.jumpTo(scroll.position.maxScrollExtent);
          await tester.pumpAndSettle();
          expect(find.text('Oct 2025'), findsOneWidget);
          expect(find.text('Nov'), findsOneWidget);
          for (final label
              in find
                  .textContaining(RegExp(r'^[A-Z][a-z]{2}( \d{4})?$'))
                  .evaluate()) {
            final rect = tester.getRect(find.byWidget(label.widget));
            expect(rect.left, greaterThanOrEqualTo(strip.left));
            expect(rect.right, lessThanOrEqualTo(strip.right));
          }
          scroll.jumpTo(0);
          await tester.pumpAndSettle();
        }
      },
    );
    testWidgets(
      'trailing year is reachable by scrolling at 800px in 1x and 2x',
      (tester) async {
        // At 1200px a full year fits (fit >= 20 -> weekPitch = fit), so the
        // extent is zero by design (covered above). At 800px fit < 20, so the
        // 53-week grid must keep its full pitch and overflow instead of
        // squeezing weeks below the row pitch; the trailing year is then only
        // reachable by scrolling the strip.
        final anchor = DateTime(2026, 10, 23);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        for (final scale in [1.0, 2.0]) {
          tester.view.physicalSize = const Size(800, 800);
          await tester.pumpWidget(
            _buildTestApp(
              MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: DailyActivityHeatmap(
                  key: ValueKey(scale),
                  now: anchor,
                  dailyTrend: const [],
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final viewport = find.byType(SingleChildScrollView);
          final strip = tester.getRect(viewport);
          final scroll = tester
              .widget<SingleChildScrollView>(viewport)
              .controller!;
          expect(
            scroll.position.maxScrollExtent,
            greaterThan(0),
            reason: 'the 53-week grid must overflow at 800px (${scale}x)',
          );
          expect(
            tester
                .widgetList<Scrollbar>(find.byType(Scrollbar))
                .any((bar) => bar.thumbVisibility == true),
            isTrue,
          );

          scroll.jumpTo(scroll.position.maxScrollExtent);
          await tester.pumpAndSettle();
          expect(find.text('Oct 2025'), findsOneWidget);
          for (final label
              in find
                  .textContaining(RegExp(r'^[A-Z][a-z]{2}( \d{4})?$'))
                  .evaluate()) {
            final rect = tester.getRect(find.byWidget(label.widget));
            expect(rect.left, greaterThanOrEqualTo(strip.left));
            expect(rect.right, lessThanOrEqualTo(strip.right));
          }

          scroll.jumpTo(0);
          await tester.pumpAndSettle();
          expect(find.text('Oct 2026'), findsOneWidget);
        }
      },
    );

    for (final brightness in Brightness.values) {
      testWidgets(
        'scroll thumb contrasts with dashboard and scaffold in $brightness',
        (tester) async {
          final theme = brightness == Brightness.light
              ? AppTheme.lightTheme()
              : AppTheme.darkTheme();
          await tester.pumpWidget(
            _buildTestApp(
              Theme(
                data: theme,
                child: SizedBox(
                  width: 375,
                  child: DailyActivityHeatmap(
                    now: DateTime(2026, 10, 23),
                    dailyTrend: [
                      DailyTrendEntry(
                        date: DateTime(2026, 10, 23),
                        attempts: 2,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final context = tester.element(find.byType(Scrollbar));
          final thumb = ScrollbarTheme.of(context).thumbColor!.resolve({})!;
          expect(thumb.a, 1);
          for (final surface in [
            theme.scaffoldBackgroundColor,
            theme.colorScheme.surfaceContainerLow,
          ]) {
            final levels = [
              thumb.computeLuminance(),
              surface.computeLuminance(),
            ]..sort();
            expect(
              (levels.last + .05) / (levels.first + .05),
              greaterThanOrEqualTo(3),
            );
          }
        },
      );

      testWidgets('adjacent levels have 3:1 contrast in $brightness', (
        tester,
      ) async {
        final anchor = DateTime(2026, 10, 23);
        await tester.pumpWidget(
          _buildTestApp(
            Theme(
              data: ThemeData(brightness: brightness),
              child: DailyActivityHeatmap(
                now: anchor,
                dailyTrend: [
                  for (var level = 0; level < 5; level++)
                    DailyTrendEntry(
                      date: DateTime(2026, 10, 19 + level),
                      attempts: const [0, 1, 6, 16, 31][level],
                    ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        double? previous;
        for (var level = 0; level < 5; level++) {
          final day = find.byKey(ValueKey(DateTime(2026, 10, 19 + level)));
          final box = tester.widget<Container>(
            find.descendant(of: day, matching: find.byType(Container)).first,
          );
          final luminance = (box.decoration as BoxDecoration).color!
              .computeLuminance();
          if (previous != null) {
            final levels = [previous, luminance]..sort();
            expect(
              (levels.last + .05) / (levels.first + .05),
              greaterThanOrEqualTo(3),
            );
          }
          previous = luminance;
        }
      });
    }

    testWidgets('renders header with heatmap title', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(const DailyActivityHeatmap(dailyTrend: [])),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.calendar_view_day), findsOneWidget);
      expect(find.text('Daily Activity'), findsOneWidget);
    });

    testWidgets('shows the low end of the ramp when trend is empty', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildTestApp(const DailyActivityHeatmap(dailyTrend: [])),
      );
      await tester.pumpAndSettle();

      expect(find.text('0 questions'), findsOneWidget);
    });

    testWidgets('renders heatmap cells when trend data provided', (
      tester,
    ) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final trend = [
        DailyTrendEntry(
          date: today,
          attempts: 10,
          accuracy: 80,
          focusSeconds: 300,
          sessions: 2,
          compositeScore: 0.8,
        ),
        DailyTrendEntry(
          date: today.subtract(const Duration(days: 1)),
          attempts: 5,
          accuracy: 60,
          focusSeconds: 120,
          sessions: 1,
          compositeScore: 0.4,
        ),
      ];

      await tester.pumpWidget(
        _buildTestApp(DailyActivityHeatmap(dailyTrend: trend)),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.calendar_view_day), findsOneWidget);
      expect(find.byType(DailyActivityHeatmap), findsOneWidget);
      expect(find.byType(Semantics), findsWidgets);
    });

    testWidgets('semantic label announces rounded accuracy, not raw double', (
      tester,
    ) async {
      await initializeDateFormatting();
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final trend = [
        DailyTrendEntry(
          date: today,
          attempts: 10,
          accuracy: 85.0,
          focusSeconds: 300,
          sessions: 2,
          compositeScore: 0.8,
        ),
      ];

      await tester.pumpWidget(
        _buildTestApp(DailyActivityHeatmap(dailyTrend: trend)),
      );
      await tester.pumpAndSettle();

      final dateStr = DateFormat.yMMMd('en').format(today);
      final semantics = tester.getSemantics(
        find.bySemanticsLabel(RegExp('Activity on 1 day')),
      );
      expect(
        semantics.value,
        '$dateStr: 10 questions, 85% accuracy, 5m focus, 2 sessions',
      );
      // A single adjustable node replaces a separate focus stop per day.
      expect(semantics.hasChildren, isFalse);
      expect(
        semantics.getSemanticsData().hasAction(SemanticsAction.decrease),
        isTrue,
      );
      expect(
        semantics.getSemanticsData().hasAction(SemanticsAction.tap),
        isFalse,
      );
      expect(find.text(semantics.value), findsOneWidget);
    });

    testWidgets(
      'Spanish tooltip and selected day use the same localized percent',
      (tester) async {
        await initializeDateFormatting();
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final today = DateTime(2026, 10, 20);
        for (final (width, scale) in [
          (375, 1.0),
          (375, 2.0),
          (1200, 1.0),
          (1200, 1.5),
          (1200, 2.0),
        ]) {
          tester.view.physicalSize = Size(width.toDouble(), 1000);
          await tester.pumpWidget(
            MaterialApp(
              locale: const Locale('es'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: DailyActivityHeatmap(
                    key: ValueKey((width, scale)),
                    now: today,
                    dailyTrend: [
                      DailyTrendEntry(
                        date: today,
                        attempts: 10,
                        accuracy: 85.2,
                        focusSeconds: 300,
                        sessions: 2,
                        compositeScore: 0.8,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final cell = find.byKey(ValueKey(today));
          final tooltip = tester.widget<Tooltip>(
            find.ancestor(of: cell, matching: find.byType(Tooltip)),
          );
          expect(tooltip.message, contains('85\u00a0% precisión'));
          final heatmap = find.byType(DailyActivityHeatmap);
          final edge = tester.getRect(heatmap).right;
          expect(
            tester.getRect(find.byType(Scrollbar)).right,
            closeTo(edge, .01),
          );
          expect(tester.getRect(find.text('31+')).right, closeTo(edge, .01));
          final readout = find.text(tooltip.message!);
          expect(tester.getSemantics(readout).label, tooltip.message);

          final l10n = AppLocalizations.of(tester.element(heatmap))!;
          final previous = find.widgetWithIcon(IconButton, Icons.chevron_left);
          final next = find.widgetWithIcon(IconButton, Icons.chevron_right);
          expect(tester.widget<IconButton>(previous).tooltip, l10n.previous);
          expect(tester.widget<IconButton>(next).tooltip, l10n.next);
          expect(tester.widget<IconButton>(next).onPressed, isNull);
          await tester.tap(previous);
          await tester.pumpAndSettle();
          expect(readout, findsNothing);

          final mouse = await tester.createGesture(
            kind: PointerDeviceKind.mouse,
          );
          await mouse.addPointer(location: tester.getCenter(cell));
          await tester.pumpAndSettle();
          expect(readout, findsOneWidget);
          await mouse.removePointer();
          await tester.pumpAndSettle();
          expect(readout, findsNothing);

          await tester.tap(cell);
          await tester.pumpAndSettle();
          expect(readout, findsNothing);
          await tester.tap(next);
          await tester.pumpAndSettle();
          expect(readout, findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
    );

    for (final (language, questions, focusTime) in [
      ('en', 'questions', '5m focus'),
      ('es', 'preguntas', '5 min enfoque'),
    ]) {
      testWidgets('question count determines all five shades in $language', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        const bands = [
          (0, 0),
          (0, 0),
          (1, 1),
          (5, 1),
          (6, 2),
          (15, 2),
          (16, 3),
          (30, 3),
          (31, 4),
          (80, 4),
        ];
        final entries = [
          for (final (index, (count, level)) in bands.indexed)
            DailyTrendEntry(
              date: DateTime(2026, 10, 10 + index),
              attempts: count,
              focusSeconds: index == 1 ? 300 : 0,
              compositeScore: (4 - level) / 4,
            ),
        ];
        for (final width in [375.0, 1200.0]) {
          tester.view.physicalSize = Size(width, 800);
          await tester.pumpWidget(
            MaterialApp(
              locale: Locale(language),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: MediaQuery(
                  data: const MediaQueryData(textScaler: TextScaler.linear(2)),
                  child: DailyActivityHeatmap(
                    key: ValueKey(width),
                    now: entries.last.date,
                    dailyTrend: entries,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('0 $questions'), findsOneWidget);
          final legend = find.byType(ChartLegendRamp);
          expect(tester.getRect(legend).right, closeTo(width, .01));
          final swatches = tester
              .widgetList<ChartRampSwatch>(
                find.descendant(
                  of: legend,
                  matching: find.byType(ChartRampSwatch),
                ),
              )
              .toList();
          expect(swatches, hasLength(5));

          for (final (index, (count, level))
              in bands.indexed.toList().reversed) {
            final cell = find.byKey(ValueKey(entries[index].date));
            final swatch = tester.widget<ChartRampSwatch>(
              find.descendant(of: cell, matching: find.byType(ChartRampSwatch)),
            );
            expect(swatch.level, level);
            expect(swatch.color, swatches[level].color);
            expect(swatch.size, swatches[level].size);
            final tooltip = tester
                .widget<Tooltip>(
                  find.ancestor(of: cell, matching: find.byType(Tooltip)),
                )
                .message!;
            expect(tooltip, contains('$count $questions'));
            if (index == 1) expect(tooltip, contains(focusTime));

            expect(swatch.selected, isTrue);
            final detail = find.text(tooltip);
            expect(detail, findsOneWidget);
            expect(tester.getSemantics(detail).label, tooltip);
            if (index > 0) {
              await tester.tap(
                find.widgetWithIcon(IconButton, Icons.chevron_left),
              );
              await tester.pumpAndSettle();
            }
          }
          expect(tester.takeException(), isNull);
        }
      });
    }

    testWidgets('a mirrored layout keeps the order of figures (#4314)', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 900);
      addTearDown(tester.view.reset);
      // Where the words are drawn, line by line and from left to right.
      double place(String text, String part) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.text(text, findRichText: true),
        );
        final start = text.indexOf(part);
        final box = paragraph
            .getBoxesForSelection(
              TextSelection(
                baseOffset: start,
                extentOffset: start + part.length,
              ),
            )
            .first;
        return box.top * 1000 + box.left;
      }

      for (final scale in [1.0, 2.0]) {
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('es'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SingleChildScrollView(
                child: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: Directionality(
                    textDirection: TextDirection.rtl,
                    child: DailyActivityHeatmap(
                      now: DateTime(2026, 10, 20),
                      dailyTrend: const [],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        const readout = '20 oct 2026: 0 preguntas';
        expect(place(readout, '20 '), lessThan(place(readout, 'oct')));
        expect(place(readout, 'oct'), lessThan(place(readout, '2026')));
        expect(place('0 preguntas', '0'), lessThan(place('0 preguntas', 'p')));
        expect(place('31+', '31'), lessThan(place('31+', '+')));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets("axis labels keep 2x text and the date stands out (#4297 #4271)", (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 900);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(2)),
                child: DailyActivityHeatmap(
                  now: DateTime(2026, 10, 10),
                  dailyTrend: const [],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<Text>(find.text("M")).textScaler,
        const TextScaler.linear(2),
      );
      final readout = tester.widget<Text>(find.textContaining("Oct 10, 2026"));
      final date = (readout.textSpan! as TextSpan).children!.first as TextSpan;
      expect(date.text, "Oct 10, 2026");
      expect(date.style!.fontWeight, FontWeight.w700);
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders day-of-week labels', (tester) async {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final trend = [
        DailyTrendEntry(date: today, attempts: 5, compositeScore: 0.5),
      ];

      await tester.pumpWidget(
        _buildTestApp(DailyActivityHeatmap(dailyTrend: trend)),
      );
      await tester.pumpAndSettle();

      expect(find.text('M'), findsWidgets);
      expect(find.text('W'), findsWidgets);
      expect(find.text('F'), findsWidgets);
    });

    group('weekday row alignment', () {
      setUpAll(() async {
        await initializeDateFormatting();
      });

      DateTime lastWeekdayBefore(int weekday) {
        final now = DateTime.now();
        var date = DateTime(now.year, now.month, now.day);
        while (date.weekday != weekday) {
          date = date.subtract(const Duration(days: 1));
        }
        // Keep the first activity strictly in the past so the grid
        // spans a full week even when today is that weekday.
        if (!date.isBefore(DateTime(now.year, now.month, now.day))) {
          date = date.subtract(const Duration(days: 7));
        }
        return date;
      }

      Future<void> pumpWithFirstActivity(
        WidgetTester tester,
        DateTime firstActivity,
      ) async {
        await tester.pumpWidget(
          _buildTestApp(
            DailyActivityHeatmap(
              dailyTrend: [
                DailyTrendEntry(
                  date: firstActivity,
                  attempts: 5,
                  accuracy: 80,
                  focusSeconds: 300,
                  sessions: 1,
                  compositeScore: 0.5,
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      /// Top offset of the heatmap cell grid (the row of week columns)
      /// relative to the top of the rendered grid area.
      double gridTop(WidgetTester tester) {
        final weekRow = find.descendant(
          of: find.byType(SingleChildScrollView),
          matching: find.byType(Row),
        );
        expect(weekRow, findsOneWidget);
        return tester.getTopLeft(weekRow).dy;
      }

      testWidgets('places first activity on a Thursday in the Thursday row', (
        tester,
      ) async {
        final thursday = lastWeekdayBefore(DateTime.thursday);
        await pumpWithFirstActivity(tester, thursday);

        final cell = find.byKey(ValueKey(thursday));
        expect(cell, findsOneWidget);
        expect(
          tester.getTopLeft(cell).dy - gridTop(tester),
          3 * tester.getSize(cell).height,
        );
      });

      testWidgets('places first activity on a Monday in the Monday row', (
        tester,
      ) async {
        final monday = lastWeekdayBefore(DateTime.monday);
        await pumpWithFirstActivity(tester, monday);

        final cell = find.byKey(ValueKey(monday));
        expect(cell, findsOneWidget);
        expect(tester.getTopLeft(cell).dy - gridTop(tester), 0.0);
      });
    });

    testWidgets(
      'renders a cell for every day from first activity through today',
      (tester) async {
        await initializeDateFormatting();
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final trend = <DailyTrendEntry>[];
        for (var i = 6; i >= 0; i--) {
          trend.add(
            DailyTrendEntry(
              date: DateTime(today.year, today.month, today.day - i),
              attempts: i + 1,
              accuracy: 50.0 + i,
              focusSeconds: 60 * (i + 1),
              sessions: 1,
              compositeScore: 0.1 * (i + 1),
            ),
          );
        }

        await tester.pumpWidget(
          _buildTestApp(DailyActivityHeatmap(dailyTrend: trend)),
        );
        await tester.pumpAndSettle();

        // Every one of the last 7 days must render a cell with its
        // own day key — no day in [firstActivity, today] may
        // be dropped from the grid (regression guard for the DST
        // day-dropping bug).
        for (var i = 0; i < 7; i++) {
          final day = DateTime(today.year, today.month, today.day - i);
          final dateStr = DateFormat.yMMMd('en').format(day);
          expect(
            find.byKey(ValueKey(day)),
            findsOneWidget,
            reason: 'day $dateStr must render a heatmap cell',
          );
        }
      },
    );

    testWidgets('renders every day across a spring-forward DST transition', (
      tester,
    ) async {
      await initializeDateFormatting();
      // US spring-forward 2026: Sunday Mar 8 -> Monday Mar 9 is a
      // 23-hour local day. With elapsed-time Duration arithmetic
      // (the pre-fix code) the Mar 9 cell is pushed out of the
      // grid and today's activity is dropped. Calendar-day
      // arithmetic keeps both days on midnight. In a timezone
      // without DST (e.g. UTC) this is a contract test: both
      // days must still render.
      final mar8 = DateTime(2026, 3, 8);
      final mar9 = DateTime(2026, 3, 9);
      final trend = [
        DailyTrendEntry(
          date: mar8,
          attempts: 4,
          accuracy: 75,
          focusSeconds: 240,
          sessions: 1,
          compositeScore: 0.4,
        ),
        DailyTrendEntry(
          date: mar9,
          attempts: 9,
          accuracy: 88,
          focusSeconds: 540,
          sessions: 2,
          compositeScore: 0.8,
        ),
      ];

      await tester.pumpWidget(
        _buildTestApp(DailyActivityHeatmap(dailyTrend: trend, now: mar9)),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(ValueKey(mar8)),
        findsOneWidget,
        reason: 'transition-day activity (Mar 8) must render',
      );
      expect(
        find.byKey(ValueKey(mar9)),
        findsOneWidget,
        reason: 'the day after the transition (Mar 9) must render',
      );
    });
  });
}
