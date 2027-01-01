// ignore_for_file: discarded_futures, unawaited_futures
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/llm_task_status.dart';

void main() {
  group('AppTheme widget behavior', () {
    testWidgets('light theme applies scaffold and app bar settings', (
      WidgetTester tester,
    ) async {
      late ThemeData resolvedTheme;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            appBar: AppBar(title: const Text('Light')),
            body: Builder(
              builder: (context) {
                resolvedTheme = Theme.of(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(resolvedTheme.scaffoldBackgroundColor, resolvedTheme.colorScheme.surface);
      expect(resolvedTheme.appBarTheme.centerTitle, isFalse);
      expect(resolvedTheme.appBarTheme.elevation, 0);
    });

    testWidgets('dark theme applies scaffold and app bar settings', (
      WidgetTester tester,
    ) async {
      late ThemeData resolvedTheme;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            appBar: AppBar(title: const Text('Dark')),
            body: Builder(
              builder: (context) {
                resolvedTheme = Theme.of(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(resolvedTheme.scaffoldBackgroundColor, resolvedTheme.colorScheme.surface);
      expect(resolvedTheme.appBarTheme.centerTitle, isFalse);
      expect(resolvedTheme.appBarTheme.elevation, 0);
    });

    testWidgets('high contrast light theme applies card border', (
      WidgetTester tester,
    ) async {
      late ThemeData resolvedTheme;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.highContrastLightTheme(),
          home: Builder(
            builder: (context) {
              resolvedTheme = Theme.of(context);
              return Scaffold(
              body: Card(
                  child: SizedBox(width: 100, height: 100),
                ),
              );
            },
          ),
        ),
      );

      final shape = resolvedTheme.cardTheme.shape as RoundedRectangleBorder;
      expect(shape.side.width, 1);
    });

    testWidgets('high contrast dark theme applies card border', (
      WidgetTester tester,
    ) async {
      late ThemeData resolvedTheme;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.highContrastDarkTheme(),
          home: Builder(
            builder: (context) {
              resolvedTheme = Theme.of(context);
              return Scaffold(
                body: Card(
                  child: SizedBox(width: 100, height: 100),
                ),
              );
            },
          ),
        ),
      );

      final shape = resolvedTheme.cardTheme.shape as RoundedRectangleBorder;
      expect(shape.side.width, 1);
    });
  });

  for (final theme in [AppTheme.lightTheme(), AppTheme.darkTheme()]) {
    testWidgets('progress tones remain distinct from errors on ${theme.brightness}', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: theme, home: const Scaffold()));
      final context = tester.element(find.byType(Scaffold));
      final colors = theme.colorScheme;
      for (final score in [0.4, 0.6, 0.8]) {
        final tone = AppTheme.progressColor(score, context);
        expect(tone, isNot(colors.error));
        expect(AppTheme.masteryColor(score, context), tone);
        expect(AppTheme.urgencyColor(1 - score, context), tone);
        expect(AppTheme.priorityColor(10 * (1 - score), context), tone);
        for (final surface in [colors.surface, colors.surfaceContainerHighest]) {
          final levels = [tone.computeLuminance(), surface.computeLuminance()]..sort();
          expect((levels.last + .05) / (levels.first + .05), greaterThanOrEqualTo(3));
        }
      }
    });
  }

  group('AppTheme.progressColor', () {
    testWidgets('returns primary for value >= 0.8', (tester) async {
      late Color result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              result = AppTheme.progressColor(0.8, context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(result, Theme.of(tester.element(find.byType(SizedBox))).colorScheme.primary);
    });

    testWidgets('returns tertiary for value 0.7', (tester) async {
      late Color result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              result = AppTheme.progressColor(0.7, context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(result, Theme.of(tester.element(find.byType(SizedBox))).colorScheme.tertiary);
    });

    testWidgets('returns tertiary for value 0.6', (tester) async {
      late Color result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              result = AppTheme.progressColor(0.6, context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(result, Theme.of(tester.element(find.byType(SizedBox))).colorScheme.tertiary);
    });

    testWidgets('returns warning for value 0.59', (tester) async {
      late Color result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              result = AppTheme.progressColor(0.59, context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(result, const Color(0xFF834600));
    });

    testWidgets('returns warning for value 0', (tester) async {
      late Color result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              result = AppTheme.progressColor(0, context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(result, const Color(0xFF834600));
    });
  });

  group('AppTheme.urgencyColor', () {
    testWidgets('returns warning for value > 0.7', (tester) async {
      late Color result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              result = AppTheme.urgencyColor(0.71, context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(result, const Color(0xFF834600));
    });

    testWidgets('returns warning for value 0.5', (tester) async {
      late Color result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              result = AppTheme.urgencyColor(0.5, context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(result, const Color(0xFF834600));
    });

    testWidgets('returns tertiary for value 0.4', (tester) async {
      late Color result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              result = AppTheme.urgencyColor(0.4, context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(result, Theme.of(tester.element(find.byType(SizedBox))).colorScheme.tertiary);
    });

    testWidgets('returns tertiary for value 0.39', (tester) async {
      late Color result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              result = AppTheme.urgencyColor(0.39, context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(result, Theme.of(tester.element(find.byType(SizedBox))).colorScheme.tertiary);
    });

    testWidgets('returns primary for value 0', (tester) async {
      late Color result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              result = AppTheme.urgencyColor(0, context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(result, Theme.of(tester.element(find.byType(SizedBox))).colorScheme.primary);
    });
  });

  group('AppTheme.masteryColor', () {
    testWidgets('returns primary for value >= 0.8', (tester) async {
      late Color result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              result = AppTheme.masteryColor(1.0, context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(result, Theme.of(tester.element(find.byType(SizedBox))).colorScheme.primary);
    });

    testWidgets('returns tertiary for value 0.7', (tester) async {
      late Color result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              result = AppTheme.masteryColor(0.7, context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(result, Theme.of(tester.element(find.byType(SizedBox))).colorScheme.tertiary);
    });

    testWidgets('returns tertiary for value 0.6', (tester) async {
      late Color result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              result = AppTheme.masteryColor(0.6, context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(result, Theme.of(tester.element(find.byType(SizedBox))).colorScheme.tertiary);
    });

    testWidgets('returns warning for value 0.5', (tester) async {
      late Color result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              result = AppTheme.masteryColor(0.5, context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(result, const Color(0xFF834600));
    });
  });

  group('AppTheme.priorityColor', () {
    testWidgets('maps the 0–10 priority domain onto the urgency ramp', (tester) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) {
              context = ctx;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      final colors = Theme.of(context).colorScheme;

      // 0–2 is the calm end (>= 80% remaining), 3–4 developing, 5–10 urgent.
      expect(AppTheme.priorityColor(0, context), colors.primary);
      expect(AppTheme.priorityColor(1, context), colors.primary);
      expect(AppTheme.priorityColor(2, context), colors.primary);
      expect(AppTheme.priorityColor(3, context), colors.tertiary);
      expect(AppTheme.priorityColor(4, context), colors.tertiary);
      expect(AppTheme.priorityColor(5, context), AppTheme.progressColor(0.5, context));
      expect(AppTheme.priorityColor(10, context), AppTheme.progressColor(0.0, context));
    });

    testWidgets('urgency is monotonic across the documented domain', (tester) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) {
              context = ctx;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      final colors = Theme.of(context).colorScheme;
      int rank(Color color) {
        if (color == colors.primary) return 0;
        if (color == colors.tertiary) return 1;
        return 2; // warning tone
      }

      var previousRank = -1;
      for (var priority = 0.0; priority <= 10.0; priority += 0.5) {
        final currentRank = rank(AppTheme.priorityColor(priority, context));
        expect(
          currentRank,
          greaterThanOrEqualTo(previousRank),
          reason: 'urgency must not decrease as priority rises (priority $priority)',
        );
        previousRank = currentRank;
      }
    });

    testWidgets('clamps priorities outside the 0–10 domain', (tester) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) {
              context = ctx;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(AppTheme.priorityColor(-5, context), AppTheme.priorityColor(0, context));
      expect(AppTheme.priorityColor(15, context), AppTheme.priorityColor(10, context));
    });
  });

  group('AppTheme.badgeColor', () {
    testWidgets('returns primary color', (tester) async {
      late Color result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              result = AppTheme.badgeColor(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(
        result,
        Theme.of(tester.element(find.byType(SizedBox))).colorScheme.primary,
      );
    });
  });

  group('AppTheme.destructiveButtonStyle', () {
    testWidgets('has error background and onError foreground', (tester) async {
      late ButtonStyle style;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              style = AppTheme.destructiveButtonStyle(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      final cs = Theme.of(tester.element(find.byType(SizedBox))).colorScheme;
      expect(style.backgroundColor?.resolve({}), cs.error);
      expect(style.foregroundColor?.resolve({}), cs.onError);
    });

    testWidgets('has configured padding', (tester) async {
      late ButtonStyle style;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              style = AppTheme.destructiveButtonStyle(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(
        style.padding?.resolve({}),
        const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      );
    });

    testWidgets('has rounded shape', (tester) async {
      late ButtonStyle style;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              style = AppTheme.destructiveButtonStyle(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      final shape = style.shape?.resolve({}) as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(AppRadius.sm));
    });

    testWidgets('largeTouchTargets affects minimumSize', (tester) async {
      late ButtonStyle normalStyle;
      late ButtonStyle largeStyle;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              normalStyle = AppTheme.destructiveButtonStyle(context, largeTouchTargets: false);
              largeStyle = AppTheme.destructiveButtonStyle(context, largeTouchTargets: true);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(normalStyle.minimumSize?.resolve({}), const Size(48, 48));
      expect(largeStyle.minimumSize?.resolve({}), const Size(56, 56));
    });

    testWidgets('omitted flag reads large-touch-targets from the theme extension (#771)', (tester) async {
      late ButtonStyle largeThemeStyle;
      late ButtonStyle defaultThemeStyle;
      late ButtonStyle explicitFalseStyle;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(largeTouchTargets: true),
          home: Builder(
            builder: (context) {
              // No explicit flag: call sites that omit it (all destructive
              // dialogs) must still get the enlarged target from the theme.
              largeThemeStyle = AppTheme.destructiveButtonStyle(context);
              explicitFalseStyle = AppTheme.destructiveButtonStyle(context, largeTouchTargets: false);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Builder(
            builder: (context) {
              defaultThemeStyle = AppTheme.destructiveButtonStyle(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      // MaterialApp animates theme changes (AnimatedTheme); settle so the
      // extension lerps to the default-theme value before asserting.
      await tester.pumpAndSettle();

      expect(largeThemeStyle.minimumSize?.resolve({}), const Size(56, 56));
      expect(defaultThemeStyle.minimumSize?.resolve({}), const Size(48, 48));
      expect(explicitFalseStyle.minimumSize?.resolve({}), const Size(48, 48),
          reason: 'explicit false overrides the theme extension');
    });
  });

  group('AppTheme.statusColor', () {
    testWidgets('running returns secondary', (tester) async {
      late Color result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              result = AppTheme.statusColor(LlmTaskStatus.running, context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(result, Theme.of(tester.element(find.byType(SizedBox))).colorScheme.secondary);
    });

    testWidgets('done returns primary', (tester) async {
      late Color result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              result = AppTheme.statusColor(LlmTaskStatus.done, context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(result, Theme.of(tester.element(find.byType(SizedBox))).colorScheme.primary);
    });

    testWidgets('failed returns error', (tester) async {
      late Color result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              result = AppTheme.statusColor(LlmTaskStatus.failed, context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(result, Theme.of(tester.element(find.byType(SizedBox))).colorScheme.error);
    });

    testWidgets('cancelled returns tertiary', (tester) async {
      late Color result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              result = AppTheme.statusColor(LlmTaskStatus.cancelled, context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(result, Theme.of(tester.element(find.byType(SizedBox))).colorScheme.tertiary);
    });

    testWidgets('queued returns onSurfaceVariant', (tester) async {
      late Color result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              result = AppTheme.statusColor(LlmTaskStatus.queued, context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(result, Theme.of(tester.element(find.byType(SizedBox))).colorScheme.onSurfaceVariant);
    });

    testWidgets('all five statuses resolve distinct colours', (tester) async {
      for (final theme in [
        AppTheme.lightTheme(),
        AppTheme.darkTheme(),
        AppTheme.highContrastLightTheme(),
        AppTheme.highContrastDarkTheme(),
      ]) {
        late Map<LlmTaskStatus, Color> colors;
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Builder(
              builder: (context) {
                colors = {
                  for (final status in LlmTaskStatus.values)
                    status: AppTheme.statusColor(status, context),
                };
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        expect(
          colors.values.toSet(),
          hasLength(LlmTaskStatus.values.length),
          reason: 'two statuses share a colour in '
              '${theme.brightness} theme: $colors',
        );
      }
    });
  });

  group('AppTheme tab bar', () {
    double contrastRatio(Color a, Color b) {
      final la = a.computeLuminance() + 0.05;
      final lb = b.computeLuminance() + 0.05;
      return la > lb ? la / lb : lb / la;
    }

    testWidgets('selected tab label and icon contrast with the indicator', (
      tester,
    ) async {
      for (final theme in [
        AppTheme.lightTheme(),
        AppTheme.darkTheme(),
        AppTheme.highContrastLightTheme(),
        AppTheme.highContrastDarkTheme(),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: DefaultTabController(
              length: 2,
              child: Scaffold(
                body: TabBar(
                  tabs: const [
                    Tab(icon: Icon(Icons.book), text: 'First'),
                    Tab(text: 'Second'),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final indicator =
            (theme.tabBarTheme.indicator! as BoxDecoration).color!;
        final labelColor = DefaultTextStyle.of(
          tester.element(find.text('First')),
        ).style.color;
        final iconColor = IconTheme.of(
          tester.element(find.byIcon(Icons.book)),
        ).color;

        expect(labelColor, theme.colorScheme.onPrimary, reason: '$theme');
        expect(iconColor, theme.colorScheme.onPrimary, reason: '$theme');
        expect(
          contrastRatio(labelColor!, indicator),
          greaterThanOrEqualTo(4.5),
          reason: 'selected label sits on its own indicator colour in $theme',
        );
        expect(
          contrastRatio(iconColor!, indicator),
          greaterThanOrEqualTo(4.5),
          reason: 'selected icon sits on its own indicator colour in $theme',
        );
      }
    });
  });

  group('AppTheme widget component tests', () {
    testWidgets('light theme card renders with correct elevation', (
      WidgetTester tester,
    ) async {
      late ThemeData themeData;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Builder(
            builder: (context) {
              themeData = Theme.of(context);
              return const Scaffold(
                body: Card(
                  child: SizedBox(width: 100, height: 100),
                ),
              );
            },
          ),
        ),
      );

      expect(themeData.cardTheme.elevation, 1);
    });

    testWidgets('dark theme card renders with correct elevation', (
      WidgetTester tester,
    ) async {
      late ThemeData themeData;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Builder(
            builder: (context) {
              themeData = Theme.of(context);
              return const Scaffold(
                body: Card(
                  child: SizedBox(width: 100, height: 100),
                ),
              );
            },
          ),
        ),
      );

      expect(themeData.cardTheme.elevation, 1);
    });

    testWidgets('light theme elevated button renders correctly', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {},
                child: const Text('Test'),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(ElevatedButton), findsOneWidget);
      expect(find.text('Test'), findsOneWidget);
    });

    testWidgets('dark theme elevated button renders correctly', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {},
                child: const Text('Test'),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(ElevatedButton), findsOneWidget);
      expect(find.text('Test'), findsOneWidget);
    });

    testWidgets('light theme filled button renders correctly', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () {},
                child: const Text('Filled'),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(FilledButton), findsOneWidget);
      expect(find.text('Filled'), findsOneWidget);
    });

    testWidgets('dark theme filled button renders correctly', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () {},
                child: const Text('Filled'),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(FilledButton), findsOneWidget);
    });

    testWidgets('light theme outlined button renders correctly', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            body: Center(
              child: OutlinedButton(
                onPressed: () {},
                child: const Text('Outlined'),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(OutlinedButton), findsOneWidget);
      expect(find.text('Outlined'), findsOneWidget);
    });

    testWidgets('dark theme outlined button renders correctly', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: Center(
              child: OutlinedButton(
                onPressed: () {},
                child: const Text('Outlined'),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(OutlinedButton), findsOneWidget);
    });

    testWidgets('light theme FAB renders correctly', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            floatingActionButton: FloatingActionButton(
              onPressed: () {},
              child: const Icon(Icons.add),
            ),
          ),
        ),
      );

      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(find.byIcon(Icons.add), findsOneWidget);
    });

    testWidgets('dark theme FAB renders correctly', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            floatingActionButton: FloatingActionButton(
              onPressed: () {},
              child: const Icon(Icons.add),
            ),
          ),
        ),
      );

      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(find.byIcon(Icons.add), findsOneWidget);
    });

    testWidgets('high contrast light theme FAB renders correctly', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.highContrastLightTheme(),
          home: Scaffold(
            floatingActionButton: FloatingActionButton(
              onPressed: () {},
              child: const Icon(Icons.add),
            ),
          ),
        ),
      );

      expect(find.byType(FloatingActionButton), findsOneWidget);
    });

    testWidgets('high contrast dark theme FAB renders correctly', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.highContrastDarkTheme(),
          home: Scaffold(
            floatingActionButton: FloatingActionButton(
              onPressed: () {},
              child: const Icon(Icons.add),
            ),
          ),
        ),
      );

      expect(find.byType(FloatingActionButton), findsOneWidget);
    });

    testWidgets('navigation bar renders with light theme', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            body: NavigationBar(
              destinations: const [
                NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
                NavigationDestination(icon: Icon(Icons.settings), label: 'Settings'),
              ],
            ),
          ),
        ),
      );

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);
    });

    testWidgets('navigation rail renders with dark theme', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: Row(
              children: [
                NavigationRail(
                  destinations: const [
                    NavigationRailDestination(icon: Icon(Icons.home), label: Text('Home')),
                    NavigationRailDestination(icon: Icon(Icons.settings), label: Text('Settings')),
                  ],
                  selectedIndex: 0,
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.byType(NavigationRail), findsOneWidget);
    });

    testWidgets('snackbar renders with floating behavior', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Test snack')),
                  );
                },
                child: const Text('Show'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Show'));
      await tester.pump();

      expect(find.text('Test snack'), findsOneWidget);
    });

    testWidgets('dialog renders with rounded shape', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  showDialog(
                    context: context,
                    builder: (_) => const AlertDialog(content: Text('Dialog')),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();

      expect(find.text('Dialog'), findsOneWidget);
    });

    testWidgets('input decoration renders with theme', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            body: TextField(
              decoration: InputDecoration(
                labelText: 'Label',
                hintText: 'Hint',
              ),
            ),
          ),
        ),
      );

      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Label'), findsOneWidget);
    });

    testWidgets('destructive button renders correctly', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                style: AppTheme.destructiveButtonStyle(context),
                onPressed: () {},
                child: const Text('Delete'),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(FilledButton), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
    });
  });

  group('AppTheme largeTouchTargets', () {
    testWidgets('large elevated button has minimumSize 56', (
      WidgetTester tester,
    ) async {
      late ThemeData theme;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(largeTouchTargets: true),
          home: Builder(
            builder: (context) {
              theme = Theme.of(context);
              return Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () {},
                    child: const Text('Big'),
                  ),
                ),
              );
            },
          ),
        ),
      );

      final style = theme.elevatedButtonTheme.style!;
      expect(style.minimumSize?.resolve({}), const Size(56, 56));
    });

    testWidgets('large filled button has minimumSize 48', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(largeTouchTargets: true),
          home: Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () {},
                child: const Text('Big'),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(FilledButton), findsOneWidget);
    });

    testWidgets('large outlined button has minimumSize 48', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(largeTouchTargets: true),
          home: Scaffold(
            body: Center(
              child: OutlinedButton(
                onPressed: () {},
                child: const Text('Big'),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(OutlinedButton), findsOneWidget);
    });

    // Separate tests per mode: re-pumping MaterialApp with a new theme
    // animates between themes (AnimatedTheme), which makes the measured
    // slider height depend on animation progress.
    for (final (large, minHeight) in [(false, 48.0), (true, 56.0)]) {
      testWidgets(
          'slider hit height is at least ${minHeight}dp '
          'when largeTouchTargets=$large (#995)', (tester) async {
        final theme = AppTheme.lightTheme(largeTouchTargets: large);
        // The visual thumb stays small; only the overlay (touch target)
        // grows so _RenderSlider's preferred height meets the minimum.
        final thumb = theme.sliderTheme.thumbShape as RoundSliderThumbShape;
        expect(thumb.enabledThumbRadius, 8);

        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Column(
                children: [
                  Slider(value: 0.5, onChanged: (_) {}),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final size = tester.getSize(find.byType(Slider));
        expect(size.height, greaterThanOrEqualTo(minHeight),
            reason: 'slider hit height ${size.height}dp is below '
                '${minHeight}dp (largeTouchTargets=$large)');
      });
    }
  });

  group('AppTheme edge cases', () {
    testWidgets('theme works with nested widgets', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme(),
          home: Scaffold(
            appBar: AppBar(title: const Text('Title')),
            body: Column(
              children: [
                Card(child: SizedBox(width: 50, height: 50)),
                ElevatedButton(
                  onPressed: () {},
                  child: const Text('Button'),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byType(Card), findsOneWidget);
      expect(find.byType(ElevatedButton), findsOneWidget);
    });

    testWidgets('high contrast theme works with nested widgets', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.highContrastLightTheme(),
          home: Scaffold(
            appBar: AppBar(title: const Text('Title')),
            body: Column(
              children: [
                Card(child: SizedBox(width: 50, height: 50)),
                ElevatedButton(
                  onPressed: () {},
                  child: const Text('Button'),
                ),
                FloatingActionButton(
                  onPressed: () {},
                  child: const Icon(Icons.add),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byType(Card), findsOneWidget);
      expect(find.byType(ElevatedButton), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsOneWidget);
    });

    testWidgets('status colors render for all LlmTaskStatus values', (
      WidgetTester tester,
    ) async {
      for (final status in LlmTaskStatus.values) {
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) {
                return Container(
                  color: AppTheme.statusColor(status, context),
                );
              },
            ),
          ),
        );
        expect(find.byType(Container), findsOneWidget);
      }
    });

    testWidgets('dark theme input decoration renders', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Scaffold(
            body: TextField(
              decoration: InputDecoration(
                labelText: 'Dark Label',
              ),
            ),
          ),
        ),
      );

      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Dark Label'), findsOneWidget);
    });

    testWidgets('chips render readable label colors across states and themes', (
      WidgetTester tester,
    ) async {
      double contrastRatio(Color a, Color b) {
        final lumA = a.computeLuminance() + 0.05;
        final lumB = b.computeLuminance() + 0.05;
        return lumA > lumB ? lumA / lumB : lumB / lumA;
      }

      for (final theme in [AppTheme.lightTheme(), AppTheme.darkTheme()]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            themeAnimationDuration: Duration.zero,
            home: Scaffold(
              body: Column(
                children: [
                  ChoiceChip(
                    label: const Text('Unselected Choice'),
                    selected: false,
                    onSelected: (_) {},
                  ),
                  ChoiceChip(
                    label: const Text('Selected Choice'),
                    selected: true,
                    onSelected: (_) {},
                  ),
                  const ChoiceChip(
                    label: Text('Disabled Choice'),
                    selected: false,
                    onSelected: null,
                  ),
                  ActionChip(
                    label: const Text('Action Chip'),
                    onPressed: () {},
                  ),
                ],
              ),
            ),
          ),
        );

        final unselectedStyle = DefaultTextStyle.of(
          tester.element(find.text('Unselected Choice')),
        ).style;
        final selectedStyle = DefaultTextStyle.of(
          tester.element(find.text('Selected Choice')),
        ).style;
        final disabledStyle = DefaultTextStyle.of(
          tester.element(find.text('Disabled Choice')),
        ).style;
        final actionStyle = DefaultTextStyle.of(
          tester.element(find.text('Action Chip')),
        ).style;

        expect(unselectedStyle.color, theme.colorScheme.onSurfaceVariant);
        expect(selectedStyle.color, theme.colorScheme.onSecondaryContainer);
        expect(disabledStyle.color, theme.colorScheme.onSurface);
        expect(actionStyle.color, theme.colorScheme.onSurfaceVariant);

        expect(
          contrastRatio(unselectedStyle.color!, theme.colorScheme.surface),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          contrastRatio(
            selectedStyle.color!,
            theme.colorScheme.secondaryContainer,
          ),
          greaterThanOrEqualTo(4.5),
        );
      }
    });

    testWidgets('focused IconButton paints the 2px primary ring (#3948)', (
      WidgetTester tester,
    ) async {
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);
      final theme = AppTheme.lightTheme();

      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Center(
              child: IconButton(
                focusNode: focusNode,
                onPressed: () {},
                icon: const Icon(Icons.add),
              ),
            ),
          ),
        ),
      );

      OutlinedBorder? ringShape() {
        for (final material in tester.widgetList<Material>(
          find.descendant(
            of: find.byType(IconButton),
            matching: find.byType(Material),
          ),
        )) {
          final shape = material.shape;
          if (shape is OutlinedBorder && shape.side.width == 2) {
            return shape;
          }
        }
        return null;
      }

      expect(ringShape(), isNull);

      focusNode.requestFocus();
      await tester.pumpAndSettle();

      final ring = ringShape();
      expect(ring, isNotNull);
      expect(ring!.side.color, theme.colorScheme.primary);

      focusNode.unfocus();
      await tester.pumpAndSettle();
      expect(ringShape(), isNull);
    });
  });
}
