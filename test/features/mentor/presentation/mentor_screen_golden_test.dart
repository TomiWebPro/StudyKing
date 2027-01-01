// Golden (visual) tests for `MentorScreen` using the `flutter_to_image`
// package — the second top-level screen with golden coverage
// (per `docs/vision_next_term.md` §1.1: at least one golden test per
// top-level screen: dashboard, planner, teaching, mentor, practice, lessons).
//
// These goldens catch pixel-level regressions (layout overflow, contrast,
// density, stale-l10n, desktop-width truncation) that the structural widget
// tests in `mentor_screen_basic_test.dart` etc. cannot.
//
// See: docs/development/visual-testing.md

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/providers/service_providers.dart';
import 'package:studyking/core/providers/shared_providers.dart'
    show databaseProvider;
import 'package:studyking/core/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:studyking/core/providers/app_providers.dart'
    show settingsProvider, SettingsController;
import 'package:studyking/core/providers/llm_providers.dart'
    show llmServiceProvider;
import 'package:studyking/features/mentor/providers/mentor_providers.dart'
    show
        mentorEngagementNudgeRepoProvider,
        mentorSessionRepositoryProvider,
        mentorProgressTrackerProvider;
import 'package:studyking/features/planner/providers/planner_providers.dart'
    show plannerServiceProvider, studentAvailabilityRepositoryProvider;
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider, readinessScorerProvider;
import 'package:studyking/features/practice/services/readiness_scorer.dart';
import 'package:studyking/features/questions/providers/question_providers.dart'
    show sourceRepositoryProvider;
import 'package:studyking/core/providers/llm_agent_providers.dart'
    show llmAgentProvider, longTermMemoryProvider;
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/features/mentor/presentation/mentor_screen.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'mentor_screen_test_helpers.dart';
import '../../../helpers/visual_goldens.dart';

/// Builds `MentorScreen` wrapped in `MaterialApp` + `ProviderScope` with the
/// same hand-written fakes from `mentor_screen_test_helpers.dart`.
///
/// `MaterialApp` is required because `MentorScreen`'s `AppBar` contains
/// `Tooltip` widgets that need an `Overlay` ancestor. Since `MaterialApp`
/// creates its own Theme/MediaQuery/Locale, we loop manually instead of using
/// the package's `renderGoldenMatrixFull`/`renderGoldenTextScaleSweep` — each
/// matrix cell builds a fresh `MaterialApp` with the correct locale/theme.
///
/// All Riverpod overrides use hand-written fakes (not `mockito`/`mocktail`) per
/// `AGENTS.md`. No Hive I/O: `StudentIdService.getStudentId()` returns a UUID
/// without requiring Hive box initialization.
Widget buildMentorGolden(
  Locale locale,
  ThemeMode theme,
  double textScale, {
  FakeLlmService? llm,
  Clock? clock,
  List<Topic> topics = const [],
  List<Session> lessons = const [],
  ThemeData? themeOverride,
  Widget Function(Widget)? wrapTab,
}) {
  return screenGoldenApp(
    // MentorScreen already contains its own Scaffold.
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(
          fakeMentorDatabaseService(topicRepository: FakeTopicListRepo(topics)),
        ),
        sourceRepositoryProvider.overrideWithValue(
          FakeMentorSourceRepository(),
        ),
        readinessScorerProvider.overrideWithValue(
          ReadinessScorer(topicMasteryMap: {}),
        ),
        learningMethodAnalyticsServiceProvider.overrideWithValue(
          FakeMentorAnalytics(),
        ),
        llmServiceProvider.overrideWithValue(llm ?? FakeLlmService()),
        settingsProvider.overrideWith(
          (ref) => SettingsController(FakeSettingsRepo()),
        ),
        studentAvailabilityRepositoryProvider.overrideWithValue(
          NoAvailabilityRepo(),
        ),
        plannerServiceProvider.overrideWithValue(
          FakePlannerService(lessons: lessons, clock: clock),
        ),
        mentorEngagementNudgeRepoProvider.overrideWithValue(FakeNudgeRepo()),
        mentorSessionRepositoryProvider.overrideWithValue(FakeSessionRepo()),
        masteryGraphServiceProvider.overrideWithValue(
          FakeMasteryGraphService(),
        ),
        mentorProgressTrackerProvider.overrideWithValue(
          FakeProgressTracker()..setRecommendations([
            {
              'message': lookupAppLocalizations(locale).mentorDoingWell,
              'type': 'generic',
            },
          ]),
        ),
        llmAgentProvider.overrideWith((ref, studentId) => null),
        longTermMemoryProvider.overrideWithValue(FakeLongTermMemory()),
      ],
      child: wrapTab?.call(const MentorScreen()) ?? const MentorScreen(),
    ),
    locale: locale,
    theme: theme,
    textScale: textScale,
    themeData: themeOverride,
  );
}

Future<void> _sendMentorMessage(WidgetTester tester, String question) async {
  await tester.enterText(find.byType(TextField), question);
  await tester.pump();
  await tester.tap(find.byIcon(Icons.send_rounded));
  await tester.pumpAndSettle();
}

void _expectRetryColors(WidgetTester tester, AppLocalizations l10n) {
  final banner = find.bySemanticsLabel(
    '${l10n.mentorMessageFailed} ${l10n.retry}',
  );
  final message = find.text(l10n.mentorMessageFailed);
  final colors = Theme.of(tester.element(banner)).colorScheme;
  expect(
    find.descendant(
      of: banner,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Container && widget.color == colors.errorContainer,
      ),
    ),
    findsOneWidget,
  );
  final icon = tester.widget<Icon>(
    find.descendant(of: banner, matching: find.byIcon(Icons.error_outline)),
  );
  final action = tester.widget<TextButton>(
    find.widgetWithText(TextButton, l10n.retry),
  );
  expect(icon.color, colors.onErrorContainer);
  expect(tester.widget<Text>(message).style?.color, colors.onErrorContainer);
  expect(action.style?.foregroundColor?.resolve({}), colors.onErrorContainer);
}

void main() {
  setUpAll(loadScreenshotFonts);
  visualMatrix('mentor_screen', buildMentorGolden, kind: GoldenKind.screen);

  for (final (label, theme) in [
    ('dark', AppTheme.darkTheme()),
    ('high-contrast light', AppTheme.highContrastLightTheme()),
    ('high-contrast dark', AppTheme.highContrastDarkTheme()),
  ]) {
    for (final size in [phone, desktop]) {
      testWidgets('mentor retry colors in $label at ${size.width}px', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        const locale = Locale('en');
        await tester.pumpWidget(
          buildMentorGolden(
            locale,
            ThemeMode.light,
            1,
            llm: FakeLlmService(shouldThrow: true),
            themeOverride: theme,
          ),
        );
        await tester.pumpAndSettle();
        await _sendMentorMessage(
          tester,
          'How can I practice finding the slope?',
        );
        _expectRetryColors(tester, lookupAppLocalizations(locale));
      });
    }
  }

  for (final retry in [false, true]) {
    interactiveGoldens(
      retry ? 'mentor_retry' : 'mentor_conversation',
      (locale, mode, scale) => buildMentorGolden(
        locale,
        mode,
        scale,
        llm: FakeLlmService(
          shouldThrow: retry,
          reply: locale.languageCode == 'es'
              ? 'Empieza con dos puntos de la recta. Calcula cuánto cambia la altura y divide ese cambio por la distancia horizontal.\n\nDespués dibuja otra recta con la misma pendiente. ¿Qué observas al compararlas?'
              : 'Start with two points on the line. Find the change in height, then divide it by the horizontal distance between the points.\n\nNow draw another line with the same slope. What do you notice when you compare them?',
        ),
      ),
      (tester, locale) async {
        final l10n = lookupAppLocalizations(locale);
        final question = locale.languageCode == 'es'
            ? '¿Cómo puedo practicar la pendiente?'
            : 'How can I practice finding the slope?';
        await _sendMentorMessage(tester, question);
        if (!retry) await tester.tap(find.byTooltip(l10n.dismiss).first);
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        final questionText = find.textContaining(question, findRichText: true);
        // A long reply can push the question above the chat viewport at 2x.
        if (questionText.evaluate().isEmpty) {
          final scrollable = find.descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          );
          final position = tester.state<ScrollableState>(scrollable).position;
          final offset = position.pixels;
          await tester.scrollUntilVisible(
            questionText,
            150,
            scrollable: scrollable,
          );
          expect(questionText, findsWidgets);
          position.jumpTo(offset);
          await tester.pumpAndSettle();
        }
        if (retry) {
          _expectRetryColors(tester, l10n);
          final banner = find.bySemanticsLabel(
            '${l10n.mentorMessageFailed} ${l10n.retry}',
          );
          expect(banner, findsOneWidget);
          final node = tester.getSemantics(banner);
          expect(
            node,
            isSemantics(isLiveRegion: true, isButton: true, hasTapAction: true),
          );
          expect(node.hasChildren, isFalse);
          final action = find.widgetWithText(TextButton, l10n.retry);
          expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
          // Beside the words, or under them at large text (#4274).
          expect(
            tester
                .getRect(find.text(l10n.mentorMessageFailed))
                .overlaps(tester.getRect(action)),
            isFalse,
          );
        }
        expect(
          find.textContaining(
            retry
                ? l10n.mentorMessageFailed
                : locale.languageCode == 'es'
                ? 'Después dibuja'
                : 'Now draw',
            findRichText: true,
          ),
          findsWidgets,
        );
      },
      kind: GoldenKind.screen,
      modes: const [ThemeMode.light, ThemeMode.dark],
      scales: const [1, 2],
      desktopModes: retry
          ? const [ThemeMode.light]
          : const [ThemeMode.light, ThemeMode.dark],
    );
  }
  Session upcomingLesson(Locale locale) => Session(
    id: 'algebra',
    studentId: 'student',
    type: SessionType.tutoring,
    topicId: locale.languageCode == 'es' ? 'Rectas' : 'Lines',
    startTime: DateTime(2027, 1, 15, 14),
  );

  for (final locale in visualLocales) {
    for (final size in [phone, desktop]) {
      for (final largeTargets in [false, true]) {
        final minHeight = largeTargets ? 56.0 : 48.0;
        testWidgets('reschedule target is at least ${minHeight}dp '
            'in ${locale.languageCode} at ${size.width}px', (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          addTearDown(tester.view.reset);
          final lesson = upcomingLesson(locale);
          final theme = AppTheme.lightTheme(largeTouchTargets: largeTargets);
          await tester.pumpWidget(
            buildMentorGolden(
              locale,
              ThemeMode.light,
              1,
              lessons: [lesson],
              themeOverride: size == desktop
                  ? theme.copyWith(visualDensity: VisualDensity.compact)
                  : theme,
            ),
          );
          await tester.pumpAndSettle();

          final l10n = lookupAppLocalizations(locale);
          final action = find.widgetWithText(TextButton, l10n.rescheduleLesson);
          final label = find.text(l10n.rescheduleLesson);
          final title = find.textContaining('${lesson.topicId} —');
          expect(action.hitTestable(), findsOneWidget);
          expect(label.hitTestable(), findsOneWidget);
          expect(
            tester.getSize(action).height,
            greaterThanOrEqualTo(minHeight),
          );
          expect(
            tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
            isFalse,
          );
          expect(
            tester.getRect(label).overlaps(tester.getRect(title)),
            isFalse,
          );
        });
      }
    }
  }

  interactiveGoldens(
    'mentor_upcoming',
    (locale, mode, scale) => buildMentorGolden(
      locale,
      mode,
      scale,
      lessons: [upcomingLesson(locale)],
    ),
    (tester, locale) async {
      final l10n = lookupAppLocalizations(locale);
      expect(find.text(l10n.upcomingLessons), findsOneWidget);
      // Folded at large text until the heading is tapped (#4285).
      final folded = find.byIcon(Icons.expand_more).evaluate().isNotEmpty;
      expect(
        find.text(l10n.rescheduleLesson),
        folded ? findsNothing : findsOneWidget,
      );
      if (folded) {
        await tester.tap(find.text(l10n.upcomingLessons));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text(l10n.rescheduleLesson));
        await tester.pumpAndSettle();
      }
      expect(find.text(l10n.rescheduleLesson).hitTestable(), findsOneWidget);
      expect(find.byType(TextField).hitTestable(), findsOneWidget);
    },
    kind: GoldenKind.screen,
    modes: const [ThemeMode.light, ThemeMode.dark],
    scales: const [1, 2],
  );
}
