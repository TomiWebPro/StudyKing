import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/features/focus_mode/presentation/widgets/focus_timer_widget.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/navigator_observer_helper.dart';

TestNavigatorObserver? testNavigatorObserver;

Widget _buildTestApp(Widget widget) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    navigatorObservers: testNavigatorObserver != null ? [testNavigatorObserver!] : [],
    home: Scaffold(
      body: widget,
    ),
  );
}

void main() {
  group('FocusTimerWidget', () {
    setUp(() {
      testNavigatorObserver = TestNavigatorObserver();
    });

    tearDown(() {
      testNavigatorObserver = null;
    });
    testWidgets('renders timer with remaining time', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 0,
        ),
      ));

      expect(find.text('25:00'), findsOneWidget);
      expect(find.text('remaining'), findsOneWidget);
    });

    testWidgets('shows elapsed time correctly', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 300,
        ),
      ));

      expect(find.text('20:00'), findsOneWidget);
    });

    testWidgets('shows PAUSED state', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 60,
          isPaused: true,
        ),
      ));

      expect(find.text('PAUSED'), findsOneWidget);
    });

    testWidgets('shows DONE when elapsed equals planned', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 1500,
          isActive: true,
        ),
      ));

      expect(find.text('DONE!'), findsOneWidget);
    });

    testWidgets('shows pause button when active and not paused', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 0,
          isActive: true,
          isPaused: false,
        ),
      ));

      expect(find.text('Pause'), findsOneWidget);
      expect(find.text('Resume'), findsNothing);
    });

    testWidgets('shows resume button when paused', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 60,
          isActive: true,
          isPaused: true,
        ),
      ));

      expect(find.text('Resume'), findsOneWidget);
      expect(find.text('Pause'), findsNothing);
    });

    testWidgets('shows End button when active', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 0,
          isActive: true,
        ),
      ));

      expect(find.text('End'), findsOneWidget);
    });

    testWidgets('shows Mark Complete button when active and not paused', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 60,
          isActive: true,
          isPaused: false,
        ),
      ));

      expect(find.text('Mark Complete'), findsOneWidget);
    });

    testWidgets('hides Mark Complete when paused', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 60,
          isActive: true,
          isPaused: true,
        ),
      ));

      expect(find.text('Mark Complete'), findsNothing);
    });

    testWidgets('hides control buttons when not active', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 0,
          isActive: false,
        ),
      ));

      expect(find.text('Pause'), findsNothing);
      expect(find.text('Resume'), findsNothing);
      expect(find.text('End'), findsNothing);
      expect(find.text('Mark Complete'), findsNothing);
    });

    testWidgets('calls onPause when pause button tapped', (tester) async {
      bool paused = false;
      await tester.pumpWidget(_buildTestApp(
        FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 0,
          isActive: true,
          onPause: () => paused = true,
        ),
      ));

      await tester.tap(find.text('Pause'));
      expect(paused, isTrue);
    });

    testWidgets('calls onResume when resume button tapped', (tester) async {
      bool resumed = false;
      await tester.pumpWidget(_buildTestApp(
        FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 60,
          isActive: true,
          isPaused: true,
          onResume: () => resumed = true,
        ),
      ));

      await tester.tap(find.text('Resume'));
      expect(resumed, isTrue);
    });

    testWidgets('calls onCancel when End button tapped', (tester) async {
      bool cancelled = false;
      await tester.pumpWidget(_buildTestApp(
        FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 0,
          isActive: true,
          onCancel: () => cancelled = true,
        ),
      ));

      await tester.tap(find.text('End'));
      expect(cancelled, isTrue);
    });

    testWidgets('calls onComplete when Mark Complete tapped', (tester) async {
      bool completed = false;
      await tester.pumpWidget(_buildTestApp(
        FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 60,
          isActive: true,
          onComplete: () => completed = true,
        ),
      ));

      await tester.tap(find.text('Mark Complete'));
      expect(completed, isTrue);
    });

    testWidgets('each button label appears exactly once in semantics (#1757)',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 60,
          isActive: true,
          isPaused: false,
        ),
      ));

      for (final label in ['Pause', 'End', 'Mark Complete']) {
        expect(find.text(label), findsOneWidget);
        expect(tester.getSemantics(find.text(label)).label, label);
      }
    });

    testWidgets('hides Mark Complete when remaining is 0', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 1500,
          isActive: true,
          isPaused: false,
        ),
      ));

      expect(find.text('Mark Complete'), findsNothing);
    });

    testWidgets('formats hours correctly', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 120,
          elapsedSeconds: 0,
        ),
      ));

      expect(find.text('02:00:00'), findsOneWidget);
    });

    testWidgets('handles zero planned duration', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 0,
          elapsedSeconds: 0,
        ),
      ));

      expect(find.text('00:00'), findsOneWidget);
    });

    testWidgets('shows circular progress indicator', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 0,
        ),
      ));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('timer circle size is responsive', (tester) async {
      addTearDown(tester.view.reset);
      Future<Size> ringSizeAt(double width) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        await tester.pumpWidget(_buildTestApp(
          const FocusTimerWidget(
            plannedDurationMinutes: 25,
            elapsedSeconds: 0,
          ),
        ));
        return tester.getSize(find.byType(CircularProgressIndicator));
      }

      // 0.8 * width clamped to [200, breakpoint cap]:
      // narrow is clamped up to the 200 minimum,
      // xs/sm caps at 260, md at 280 and lg at 320.
      expect(await ringSizeAt(200), const Size(200, 200));
      expect(await ringSizeAt(400), const Size(260, 260));
      expect(await ringSizeAt(1000), const Size(280, 280));
      expect(await ringSizeAt(1300), const Size(320, 320));
    });

    testWidgets('renders AnimatedBuilder for pulse effect', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 0,
          isActive: true,
        ),
      ));

      expect(find.byType(AnimatedBuilder), findsWidgets);
    });

    testWidgets('pulse ring animates while running and is absent when paused', (tester) async {
      Finder pulseRing() => find.byWidgetPredicate((w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration! as BoxDecoration).shape == BoxShape.circle);

      double ringAlpha() {
        final container = tester.widget<Container>(pulseRing());
        final border = (container.decoration! as BoxDecoration).border! as Border;
        return border.top.color.a;
      }

      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 0,
          isActive: true,
        ),
      ));

      expect(pulseRing(), findsOneWidget);
      final startAlpha = ringAlpha();
      await tester.pump(const Duration(milliseconds: 500));
      // The pulse drives the ring's border opacity over time.
      expect(ringAlpha(), isNot(startAlpha));
      expect(ringAlpha(), greaterThan(0));

      // Paused: the pulse path returns its child unchanged, so no ring.
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 0,
          isActive: true,
          isPaused: true,
        ),
      ));
      await tester.pump();
      expect(pulseRing(), findsNothing);
    });

    testWidgets('didUpdateWidget starts pulse when transitioning to running', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 60,
          isActive: true,
          isPaused: true,
        ),
      ));

      expect(find.text('PAUSED'), findsOneWidget);

      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 60,
          isActive: true,
          isPaused: false,
        ),
      ));

      expect(find.text('remaining'), findsOneWidget);
    });

    testWidgets('didUpdateWidget stops pulse when transitioning to paused', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 60,
          isActive: true,
          isPaused: false,
        ),
      ));

      expect(find.text('Pause'), findsOneWidget);

      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 60,
          isActive: true,
          isPaused: true,
        ),
      ));

      expect(find.text('PAUSED'), findsOneWidget);
    });

    testWidgets('CircularProgressIndicator uses progress value', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 750,
          isActive: true,
        ),
      ));

      final progress = tester.widget<CircularProgressIndicator>(
        find.byType(CircularProgressIndicator),
      );
      expect(progress.value, closeTo(0.5, 0.01));
    });

    testWidgets('progress color is primary at high progress', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 1350,
          isActive: true,
        ),
      ));

      final progress = tester.widget<CircularProgressIndicator>(
        find.byType(CircularProgressIndicator),
      );
      final context = tester.element(find.byType(FocusTimerWidget));
      final primary = Theme.of(context).colorScheme.primary;
      // Progress 0.9 is in the high band: the ring uses the primary colour.
      expect(progress.valueColor!.value, primary);
      expect(progress.valueColor!.value, AppTheme.progressColor(0.9, context));
    });

    testWidgets('progress color is error at low progress', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 0,
          isActive: true,
        ),
      ));

      final progress = tester.widget<CircularProgressIndicator>(
        find.byType(CircularProgressIndicator),
      );
      final context = tester.element(find.byType(FocusTimerWidget));
      final primary = Theme.of(context).colorScheme.primary;
      // Progress 0 is in the low band: the ring must NOT claim the primary
      // (high-progress) colour; it uses the low-progress warning colour.
      expect(progress.valueColor!.value, isNot(primary));
      expect(progress.valueColor!.value, AppTheme.progressColor(0.0, context));
    });

    testWidgets('hides Mark Complete when timer is complete and not paused', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 1500,
          isActive: true,
          isPaused: false,
        ),
      ));

      expect(find.text('DONE!'), findsOneWidget);
      expect(find.text('Mark Complete'), findsNothing);
    });

    testWidgets('shows End button even when timer is complete', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 1500,
          isActive: true,
        ),
      ));

      expect(find.text('End'), findsOneWidget);
    });

    testWidgets('does not crash with null callbacks', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 0,
          isActive: true,
        ),
      ));

      await tester.tap(find.text('Pause'));
      await tester.tap(find.text('End'));

      // Null callbacks must be no-ops, not exceptions.
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders remaining text for incomplete active timer', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 300,
          isActive: true,
          isPaused: false,
        ),
      ));

      expect(find.text('remaining'), findsOneWidget);
    });

    testWidgets('reduceMotion disables pulse ring overlay when active', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 0,
          isActive: true,
          reduceMotion: true,
        ),
      ));

      // IgnorePointer wraps the ring overlay Container (only Material's remain)
      expect(find.byType(IgnorePointer), findsNWidgets(3));
    });

    testWidgets('renders ring overlay when pulsing without reduceMotion', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 0,
          isActive: true,
          reduceMotion: false,
        ),
      ));

      // 3 from Material + 1 from ring overlay
      expect(find.byType(IgnorePointer), findsNWidgets(4));
    });

    testWidgets('hides ring overlay when paused', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 60,
          isActive: true,
          isPaused: true,
        ),
      ));

      expect(find.byType(IgnorePointer), findsNWidgets(3));
    });

    testWidgets('desktop layout renders buttons correctly', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(900, 800)),
          child: _buildTestApp(
            const FocusTimerWidget(
              plannedDurationMinutes: 25,
              elapsedSeconds: 0,
              isActive: true,
              isPaused: false,
            ),
          ),
        ),
      );

      expect(find.text('Pause'), findsOneWidget);
      expect(find.text('End'), findsOneWidget);
    });

    testWidgets('mobile layout renders buttons correctly', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(500, 800)),
          child: _buildTestApp(
            const FocusTimerWidget(
              plannedDurationMinutes: 25,
              elapsedSeconds: 0,
              isActive: true,
              isPaused: false,
            ),
          ),
        ),
      );

      expect(find.text('Pause'), findsOneWidget);
      expect(find.text('End'), findsOneWidget);
    });

    testWidgets('MediaQuery disableAnimations hides ring overlay', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(800, 600),
            disableAnimations: true,
          ),
          child: _buildTestApp(
            const FocusTimerWidget(
              plannedDurationMinutes: 25,
              elapsedSeconds: 0,
              isActive: true,
            ),
          ),
        ),
      );

      expect(find.byType(IgnorePointer), findsNWidgets(3));
    });

    testWidgets('active timer with full progress shows DONE', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 1500,
          isActive: true,
          isPaused: false,
        ),
      ));

      expect(find.text('DONE!'), findsOneWidget);
      final progress = tester.widget<CircularProgressIndicator>(
        find.byType(CircularProgressIndicator),
      );
      expect(progress.value, closeTo(1.0, 0.01));
    });

    testWidgets('clamps progress when elapsed exceeds planned duration (#2797)',
        (tester) async {
      // Background reconciliation can push elapsedSeconds past the planned
      // duration; the ring must not assert or overflow.
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 1560,
          isActive: true,
        ),
      ));

      expect(tester.takeException(), isNull);
      final progress = tester.widget<CircularProgressIndicator>(
        find.byType(CircularProgressIndicator),
      );
      expect(progress.value, 1.0);
      expect(find.text('DONE!'), findsOneWidget);
      expect(find.text('00:00'), findsOneWidget);
    });

    testWidgets('clamps progress for a large elapsed overshoot (#2797)',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 3600,
          isActive: true,
        ),
      ));

      expect(tester.takeException(), isNull);
      final progress = tester.widget<CircularProgressIndicator>(
        find.byType(CircularProgressIndicator),
      );
      expect(progress.value, 1.0);
    });

    testWidgets('countdown time node is not a live region (#1376)',
        (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 60,
          isActive: true,
        ),
      ));

      final timeFinder = find.bySemanticsLabel(RegExp('24:00'));
      expect(timeFinder, findsOneWidget);
      final timeNode = tester.getSemantics(timeFinder);
      expect(timeNode.flagsCollection.isLiveRegion, isFalse);
      expect(timeNode.label, 'remaining, 24:00');
      handle.dispose();
    });

    testWidgets('live region changes only on pause/complete transitions (#1376)',
        (tester) async {
      final handle = tester.ensureSemantics();
      List<String> liveLabels() {
        final labels = <String>[];
        void visit(SemanticsNode node) {
          if (node.flagsCollection.isLiveRegion) labels.add(node.label);
          node.visitChildren((child) {
            visit(child);
            return true;
          });
        }
        visit(tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
        return labels;
      }

      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 60,
          isActive: true,
        ),
      ));
      expect(liveLabels().where((l) => l.isNotEmpty), isEmpty);

      // One tick later the visible countdown changed, but the live region
      // label must not.
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 61,
          isActive: true,
        ),
      ));
      expect(find.bySemanticsLabel(RegExp('23:59')), findsOneWidget);
      expect(liveLabels().where((l) => l.isNotEmpty), isEmpty);

      // Pause transition announces once.
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 61,
          isActive: true,
          isPaused: true,
        ),
      ));
      expect(liveLabels().where((l) => l.isNotEmpty), ['PAUSED']);

      // Ticking while paused does not re-announce.
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 62,
          isActive: true,
          isPaused: true,
        ),
      ));
      expect(liveLabels().where((l) => l.isNotEmpty), ['PAUSED']);

      // Completion transition announces once.
      await tester.pumpWidget(_buildTestApp(
        const FocusTimerWidget(
          plannedDurationMinutes: 25,
          elapsedSeconds: 1500,
          isActive: true,
        ),
      ));
      expect(liveLabels().where((l) => l.isNotEmpty), ['DONE!']);
      handle.dispose();
    });
  });
}
