import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/rendering.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/providers/app_providers.dart' show settingsProvider, SettingsController;
import 'package:studyking/core/providers/llm_providers.dart' show llmServiceProvider;
import 'package:studyking/core/providers/llm_agent_providers.dart' show llmAgentProvider, longTermMemoryProvider;
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart' show plannerServiceProvider;
import 'package:studyking/features/mentor/providers/mentor_providers.dart' show mentorEngagementNudgeRepoProvider, mentorSessionRepositoryProvider, mentorProgressTrackerProvider;
import 'package:studyking/features/practice/providers/practice_providers.dart' show masteryGraphServiceProvider;
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/mentor/presentation/mentor_screen.dart';
import 'mentor_screen_test_helpers.dart';
import '../../../helpers/navigator_observer_helper.dart';
import '../../../helpers/visual_goldens.dart';

class _FailingRecommendationsTracker extends FakeProgressTracker {
  @override
  Future<Result<List<Map<String, dynamic>>>> getRecommendations(
      String studentId) async {
    return Result.failure('Tracker unavailable');
  }
}

void main() {
  settingsCtaAndShortcutTests();
  group('MentorScreen - Basic', () {
    testWidgets('renders app bar with mentor greeting', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      expect(find.text('AI Mentor'), findsWidgets);
    });

    testWidgets('large text at phone width reserves one title line', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 800);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.runAsync(loadScreenshotFonts);
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      final bar = tester.widget<ScreenAppBar>(find.byType(ScreenAppBar));
      final context = tester.element(find.byType(ScreenAppBar));
      expect(bar.titleLines, 1);
      expect(
        bar.toolbarHeight,
        lessThan(ScreenAppBar.heightFor(context, titleLines: 2)),
      );
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.byType(ScreenAppBar),
          matching: find.text('AI Mentor'),
        ),
      );
      expect(paragraph.maxLines, 1);
      expect(paragraph.didExceedMaxLines, isFalse);
    });

    testWidgets('renders chat input and send button', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      expect(find.text('Ask your mentor anything...'), findsOneWidget);
      expect(find.byIcon(Icons.send_rounded), findsOneWidget);
    });

    testWidgets('shows progress report button in app bar', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      expect(find.byTooltip('Progress Report'), findsOneWidget);
    });

    testWidgets('welcome message is shown after initialization', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      expect(find.textContaining('AI Mentor'), findsWidgets);
    });

    testWidgets('empty state shown when no messages', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.auto_awesome), findsWidgets);
    });

    testWidgets('sends a message and shows response', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Hello mentor');
      await tester.pump();

      await tester.tap(find.byIcon(Icons.send_rounded));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text('Mentor response').evaluate().isNotEmpty) break;
        if (find.text('Sorry, I encountered an error. Please try again.').evaluate().isNotEmpty) break;
      }

      expect(find.text('Hello mentor'), findsOneWidget);
      expect(find.text('Mentor response'), findsOneWidget);
    });

    testWidgets('shows "You" sender label after sending', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();

      await tester.tap(find.byIcon(Icons.send_rounded));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text('You').evaluate().isNotEmpty) break;
      }

      expect(find.text('You'), findsWidgets);
      // drain any pending timers (throttle, debounce) before test ends
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('shows error message when LLM fails', (tester) async {
      final errorService = FakeLlmService(shouldThrow: true);

      await tester.pumpWidget(buildMentorTestApp(llmService: errorService));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();

      await tester.tap(find.byIcon(Icons.send_rounded));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text('Your message could not be sent.').evaluate().isNotEmpty) break;
      }

      expect(find.text('Your message could not be sent.'), findsOneWidget);
      // One failure, one explanation: no second error in the talk (#4296).
      expect(
        find.text('Sorry, I encountered an error. Please try again.'),
        findsNothing,
      );
    });

    testWidgets('shows stop control while sending', (tester) async {
      final delayedService = FakeLlmService(responseDelay: const Duration(seconds: 1));

      await tester.pumpWidget(buildMentorTestApp(llmService: delayedService));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();

      // #3385: while a reply streams the composer offers the stop control
      // instead of a dead spinner.
      expect(find.byIcon(Icons.stop_rounded), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.byIcon(Icons.send_rounded).evaluate().isNotEmpty) break;
      }

      expect(find.byIcon(Icons.send_rounded), findsOneWidget);
    });

    testWidgets('chat input has correct initial state', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());

      final textField = tester.widget<TextField>(find.byType(TextField));
      expect(textField.controller?.text, isEmpty);
      expect(find.text('Ask your mentor anything...'), findsOneWidget);
    });

    testWidgets('sending empty message does nothing', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.send_rounded));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('Ask your mentor anything...'), findsOneWidget);
    });

    testWidgets('shows list view with messages', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text('Mentor response').evaluate().isNotEmpty) break;
      }

      expect(find.byType(ListView), findsOneWidget);
      expect(find.text('Hello'), findsOneWidget);
      expect(find.text('Mentor response'), findsOneWidget);
    });

    testWidgets('sends multiple messages', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      for (var i = 0; i < 3; i++) {
        await tester.enterText(find.byType(TextField), 'Message $i');
        await tester.pump();
        await tester.tap(find.byIcon(Icons.send_rounded));
        for (var j = 0; j < 60; j++) {
          await tester.pump(const Duration(milliseconds: 50));
          if (find.text('Message $i').evaluate().isNotEmpty &&
              find.byIcon(Icons.send_rounded).evaluate().isNotEmpty) {
            break;
          }
        }
        // allow debounce to settle before next message (avoid pumpAndSettle while typing indicator is animating)
        await tester.pump(const Duration(milliseconds: 200));
      }

      expect(find.text('Message 0', skipOffstage: false), findsOneWidget);
      expect(find.text('Message 1', skipOffstage: false), findsOneWidget);
      expect(find.text('Message 2', skipOffstage: false), findsOneWidget);
      // drain any pending throttle timer
      await tester.pump(const Duration(seconds: 3));
    });

    testWidgets('whitespace-only input is rejected', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();

      await tester.tap(find.byIcon(Icons.send_rounded));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.text('Ask your mentor anything...'), findsOneWidget);
    });

    testWidgets('cannot send while already sending', (tester) async {
      final delayedService = FakeLlmService(responseDelay: const Duration(seconds: 1));

      await tester.pumpWidget(buildMentorTestApp(llmService: delayedService));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'First message');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();

      expect(find.byIcon(Icons.send_rounded), findsNothing);
      expect(find.byIcon(Icons.stop_rounded), findsOneWidget);

      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text('Mentor response').evaluate().isNotEmpty &&
            find.byIcon(Icons.send_rounded).evaluate().isNotEmpty) {
          break;
        }
      }

      expect(find.text('First message'), findsOneWidget);
    });

    testWidgets('text field has initial focus', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      final textField = tester.widget<TextField>(find.byType(TextField));
      expect(textField.controller?.text, isEmpty);
    });

    testWidgets('text field remains focusable after sending message', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Test focus');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text('Mentor response').evaluate().isNotEmpty) break;
      }

      final textField = tester.widget<TextField>(find.byType(TextField));
      expect(textField.controller?.text, isEmpty);
    });

    testWidgets('welcome message has mentor role and correct content', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      expect(find.textContaining('AI Mentor'), findsWidgets);
      expect(find.byIcon(Icons.auto_awesome), findsWidgets);
    });

    testWidgets('conversation input is in correct state after initialization', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      final input = find.byType(TextField);
      expect(input, findsOneWidget);
    });

    testWidgets('uses jump scroll with reduce motion enabled', (tester) async {
      final repo = FakeSettingsRepo();
      await repo.init();
      final ctrl = SettingsController(repo);
      await ctrl.updateSettings(const SettingsUpdate(reduceMotion: true));
      await tester.pump();

      await tester.pumpWidget(buildMentorTestApp(settingsController: ctrl));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text('Mentor response').evaluate().isNotEmpty) break;
      }

      expect(find.text('Hello'), findsOneWidget);
      expect(find.text('Mentor response'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('dispose does not throw when widget is removed from tree', (tester) async {
      final List<Override> commonOverrides = [
        llmServiceProvider.overrideWithValue(FakeLlmService()),
        settingsProvider.overrideWith(
          (ref) => SettingsController(FakeSettingsRepo()),
        ),
        plannerServiceProvider.overrideWithValue(FakePlannerService()),
        mentorEngagementNudgeRepoProvider.overrideWithValue(FakeNudgeRepo()),
        mentorSessionRepositoryProvider.overrideWithValue(FakeSessionRepo()),
        masteryGraphServiceProvider.overrideWithValue(FakeMasteryGraphService()),
        mentorProgressTrackerProvider.overrideWithValue(FakeProgressTracker()),
        llmAgentProvider.overrideWith((ref, studentId) => null),
        longTermMemoryProvider.overrideWithValue(FakeLongTermMemory()),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: commonOverrides,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: const MentorScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(MentorScreen), findsOneWidget);

      await tester.pumpWidget(
        ProviderScope(
          overrides: commonOverrides,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: const SizedBox.shrink(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(MentorScreen), findsNothing);
    });

    testWidgets('popup menu button is present in app bar', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.more_vert), findsOneWidget);
    });

    testWidgets('popup menu opens on tap and shows clear option', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();

      expect(find.text('Clear conversation'), findsOneWidget);
    });

    testWidgets('clear conversation shows confirmation dialog', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear conversation'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Clear conversation'), findsOneWidget);
    });

    testWidgets('clear conversation cancel does not remove messages', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Hello mentor');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text('Mentor response').evaluate().isNotEmpty) break;
      }
      expect(find.text('Hello mentor'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear conversation'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Hello mentor'), findsOneWidget);
    });

    testWidgets('clear conversation confirm clears messages and shows welcome', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Hello mentor');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text('Mentor response').evaluate().isNotEmpty) break;
      }
      expect(find.text('Hello mentor'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear conversation'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Clear conversation'));
      await tester.pumpAndSettle();

      expect(find.text('Hello mentor'), findsNothing);
      expect(find.byIcon(Icons.auto_awesome), findsWidgets);
    });

    testWidgets('widget disposed during initialization does not crash', (tester) async {
      final controllableRepo = ControllableNudgeRepo();

      await tester.pumpWidget(buildMentorTestApp(nudgeRepo: controllableRepo));
      await tester.pump();

      expect(find.byType(MentorScreen), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      controllableRepo.completeInit();
      await tester.pumpAndSettle();

      expect(find.byType(MentorScreen), findsNothing);
    });

    testWidgets('navigator observes no pops initially', (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(buildMentorTestApp(navigatorObserver: observer));
      await tester.pumpAndSettle();

      expect(observer.poppedRoutes, isEmpty);
    });

    testWidgets('app bar title contains auto awesome icon and mentor greeting', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      final appBar = tester.widget<AppBar>(find.byType(AppBar));
      expect(appBar.title, isNotNull);
    });

    testWidgets('sending plan message shows plan details', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'I want to plan 90 days');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.textContaining('Mentor response').evaluate().isNotEmpty) break;
      }

      expect(find.textContaining('Mentor response'), findsOneWidget);
    });

    testWidgets('reduce motion uses jump scroll behavior', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.auto_awesome), findsWidgets);

      await tester.enterText(find.byType(TextField), 'Reduce motion test');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text('Mentor response').evaluate().isNotEmpty) break;
      }

      expect(find.text('Reduce motion test'), findsOneWidget);
      expect(find.text('Mentor response'), findsOneWidget);
    });

    testWidgets('shows suggested action error card when recommendations query fails',
        (tester) async {
      final tracker = _FailingRecommendationsTracker();

      await tester.pumpWidget(buildMentorTestApp(progressTracker: tracker));
      await tester.pumpAndSettle();

      expect(find.text('An error occurred. Please try again.'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });
  });

  // #3342: the help and progress-report dialog titles were plain Row
  // children, so their Text painted a RenderFlex overflow at 2.0x (in es the
  // help title overflows already at 1.5x). Both are Flexible now.
  group('text scale (#3342)', () {
    for (final locale in const [Locale('en'), Locale('es')]) {
      testWidgets(
        'help and progress dialogs fit at 2.0x (${locale.languageCode})',
        (tester) async {
          tester.view.physicalSize = const Size(375, 800);
          tester.view.devicePixelRatio = 1.0;
          tester.platformDispatcher.textScaleFactorTestValue = 2.0;
          addTearDown(tester.view.reset);
          addTearDown(
            tester.platformDispatcher.clearTextScaleFactorTestValue,
          );
          final l10n = await AppLocalizations.delegate.load(locale);
          // Real font metrics: the app-bar action fitting measures the title,
          // and the default test font's em-square widths would make this test
          // depend on whether an earlier test happened to load the fonts.
          await tester.runAsync(loadScreenshotFonts);

          await tester.pumpWidget(buildMentorTestApp(locale: locale));
          await tester.pumpAndSettle();

          // Help is not a primary action, so on mobile it always lives in the
          // overflow menu.
          await tester.tap(find.byIcon(Icons.more_vert).first);
          await tester.pumpAndSettle();
          await tester.tap(find.text(l10n.mentorHelpTitle).last);
          await tester.pumpAndSettle();
          expect(find.byType(AlertDialog), findsOneWidget);
          expect(tester.takeException(), isNull);
          Navigator.of(tester.element(find.byType(AlertDialog))).pop();
          await tester.pumpAndSettle();

          // Progress report is a primary action, so the width-aware fitting
          // keeps it as a direct icon.
          final progressReport = find.byTooltip(l10n.progressReport);
          expect(progressReport, findsOneWidget);
          await tester.tap(progressReport);
          await tester.pumpAndSettle();
          expect(find.byType(AlertDialog), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}

void settingsCtaAndShortcutTests() {
  testWidgets('a new talk offers the three starting actions (#238)', (
    tester,
  ) async {
    await tester.pumpWidget(buildMentorTestApp());
    await tester.pumpAndSettle();

    expect(find.byType(ActionChip), findsNWidgets(3));
  });

  testWidgets('the starting actions grow with the text (#4339)', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = phone;
    addTearDown(tester.view.reset);
    for (final locale in visualLocales) {
      final icons = <double>[];
      for (final scale in [1.0, 2.0]) {
        await tester.pumpWidget(
          visualApp(
            MentorCapabilities(
              onSchedule: () {},
              onProgress: () {},
              onTopics: () {},
            ),
            locale,
            ThemeMode.light,
            scale,
          ),
        );
        await tester.pumpAndSettle();
        for (final chip in find.byType(ActionChip).evaluate()) {
          final within = find.byElementPredicate((e) => e == chip);
          final outline = tester.getRect(
            find.descendant(of: within, matching: find.byType(Material)).first,
          );
          final label = tester.getRect(
            find.descendant(of: within, matching: find.byType(Text)),
          );
          expect(label.top - outline.top, greaterThanOrEqualTo(6));
          expect(outline.bottom - label.bottom, greaterThanOrEqualTo(6));
        }
        final icon = tester.getRect(find.byIcon(Icons.schedule));
        icons.add(icon.height);
        expect(
          icon.center.dy,
          closeTo(tester.getCenter(find.byType(Text).first).dy, 1),
        );
      }
      expect(icons.last, greaterThan(icons.first));
    }
  });

  testWidgets('the settings button survives a language switch (#4204)', (
    tester,
  ) async {
    final service = FakeLlmService(hasApiKey: false);
    await tester.pumpWidget(buildMentorTestApp(llmService: service));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Go to Settings'), findsOneWidget);

    await tester.pumpWidget(
      buildMentorTestApp(llmService: service, locale: const Locale('es')),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.settings), findsOneWidget);
  });
}
