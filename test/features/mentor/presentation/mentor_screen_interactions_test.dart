import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/providers/shared_providers.dart' show databaseProvider;
import 'package:studyking/core/providers/app_providers.dart' show settingsProvider, SettingsController;
import 'package:studyking/core/providers/llm_providers.dart' show llmServiceProvider;
import 'package:studyking/core/providers/llm_agent_providers.dart' show llmAgentProvider, longTermMemoryProvider;
import 'package:studyking/features/practice/providers/practice_providers.dart' show masteryGraphServiceProvider;
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart' show plannerServiceProvider;
import 'package:studyking/features/mentor/providers/mentor_providers.dart' show mentorEngagementNudgeRepoProvider, mentorSessionRepositoryProvider, mentorProgressTrackerProvider;
import 'package:studyking/features/mentor/presentation/mentor_screen.dart';
import 'package:studyking/features/teaching/presentation/widgets/chat_bubble.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'mentor_screen_test_helpers.dart';

/// LLM fake whose failure mode can be flipped mid-test, so a failed send
/// (retry banner) can be followed by a successful send (#1056).
class ToggleableFakeLlmService extends FakeLlmService {
  bool shouldThrowNow;
  final List<String> messages = [];

  ToggleableFakeLlmService({this.shouldThrowNow = false})
      : super(reply: 'Mentor response');

  @override
  Stream<String> chatStream({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
    String? imageDataUrl,
  }) async* {
    messages.add(message);
    if (shouldThrowNow) throw Exception('Simulated LLM error');
    yield reply;
  }
}

void main() {
  group('MentorScreen - Init Errors', () {
    testWidgets('init error shows error card with retry and settings buttons', (tester) async {
      final throwingRepo = ThrowingNudgeRepo();

      await tester.pumpWidget(buildMentorTestApp(nudgeRepo: throwingRepo));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Go to Settings'), findsOneWidget);
      expect(find.text('Could not start the mentor.'), findsOneWidget);
      expect(find.textContaining('Init simulation failure'), findsNothing);
    });

    testWidgets('init error changes input hint text', (tester) async {
      final throwingRepo = ThrowingNudgeRepo();

      await tester.pumpWidget(buildMentorTestApp(nudgeRepo: throwingRepo));
      await tester.pumpAndSettle();

      expect(
        find.text('Connectivity issue — configure AI provider in Settings'),
        findsOneWidget,
      );
    });

    testWidgets('init error retry reinitializes and shows error again', (tester) async {
      final throwingRepo = ThrowingNudgeRepo();

      await tester.pumpWidget(buildMentorTestApp(nudgeRepo: throwingRepo));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.error_outline), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
    });

    testWidgets('init error settings button navigates to api config', (tester) async {
      final throwingRepo = ThrowingNudgeRepo();
      final navigatorRoutes = <String>[];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            llmServiceProvider.overrideWithValue(FakeLlmService()),
            settingsProvider.overrideWith(
              (ref) => SettingsController(FakeSettingsRepo()),
            ),
            plannerServiceProvider.overrideWithValue(FakePlannerService()),
            mentorEngagementNudgeRepoProvider.overrideWithValue(throwingRepo),
            mentorSessionRepositoryProvider.overrideWithValue(FakeSessionRepo()),
            masteryGraphServiceProvider.overrideWithValue(FakeMasteryGraphService()),
            mentorProgressTrackerProvider.overrideWithValue(FakeProgressTracker()),
            llmAgentProvider.overrideWith((ref, studentId) => null),
            longTermMemoryProvider.overrideWithValue(FakeLongTermMemory()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: const MentorScreen(),
            onGenerateRoute: (settings) {
              if (settings.name == AppRoutes.apiConfig) {
                navigatorRoutes.add(settings.name!);
              }
              return MaterialPageRoute(
                builder: (_) => const SizedBox.shrink(),
                settings: settings,
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Go to Settings'));
      await tester.pumpAndSettle();

      expect(navigatorRoutes, contains(AppRoutes.apiConfig));
    });

    testWidgets('conversation input is disabled during init error', (tester) async {
      final throwingRepo = ThrowingNudgeRepo();

      await tester.pumpWidget(buildMentorTestApp(nudgeRepo: throwingRepo));
      await tester.pumpAndSettle();

      final textField = tester.widget<TextField>(find.byType(TextField));
      expect(textField.enabled, isFalse);
    });

    testWidgets('shows API key missing message when no API key configured', (tester) async {
      final noKeyService = FakeLlmService(hasApiKey: false);

      await tester.pumpWidget(buildMentorTestApp(llmService: noKeyService));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      expect(find.textContaining('AI service not configured.'), findsOneWidget);
      expect(find.textContaining('Go to Settings'), findsOneWidget);
    });

    testWidgets('progress report early return before initialization completes', (tester) async {
      final controllableRepo = ControllableNudgeRepo();

      await tester.pumpWidget(buildMentorTestApp(nudgeRepo: controllableRepo));
      await tester.pump();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pump();

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byIcon(Icons.analytics_outlined), findsOneWidget);

      controllableRepo.completeInit();
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.auto_awesome), findsWidgets);
    });
  });

  group('MentorScreen - Voice & Nudges', () {
    testWidgets('shows voice input button when voice is available', (tester) async {
      await tester.pumpWidget(buildMentorTestApp(
        voiceService: FakeVoiceService(available: true),
      ));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Voice Input'), findsOneWidget);
    });

    testWidgets('voice input button hidden when voice not available', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      expect(find.byTooltip('Voice Input'), findsNothing);
      expect(find.byIcon(Icons.mic_none), findsNothing);
      expect(find.byIcon(Icons.mic), findsNothing);
    });

    testWidgets('voice button shows mic icon when listening', (tester) async {
      await tester.pumpWidget(buildMentorTestApp(
        voiceService: FakeVoiceService(available: true, listening: true),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.mic), findsOneWidget);
    });

    testWidgets('voice button starts listening on tap when available', (tester) async {
      final voiceService = FakeControllableVoiceService(available: true);
      addTearDown(voiceService.dispose);

      await tester.pumpWidget(buildMentorTestApp(voiceService: voiceService));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.mic_none), findsOneWidget);

      await tester.tap(find.byTooltip('Voice Input'));
      await tester.pump();

      expect(voiceService.isListening, isTrue);
      expect(find.byIcon(Icons.mic), findsOneWidget);
    });

    testWidgets('voice button stops listening on second tap', (tester) async {
      final voiceService = FakeControllableVoiceService(available: true);
      addTearDown(voiceService.dispose);

      await tester.pumpWidget(buildMentorTestApp(voiceService: voiceService));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Voice Input'));
      await tester.pump();
      expect(voiceService.isListening, isTrue);

      await tester.tap(find.byTooltip('Voice Input'));
      await tester.pump();
      expect(voiceService.isListening, isFalse);
      expect(find.byIcon(Icons.mic_none), findsOneWidget);
    });

    testWidgets('loads unread nudges after initialization', (tester) async {
      final nudgeRepo = NudgeReturningRepo();
      await tester.pumpWidget(buildMentorTestApp(
        nudgeRepo: nudgeRepo,
      ));
      await tester.pumpAndSettle();

      expect(find.text('--- While you were away ---'), findsOneWidget);
      expect(find.text('Time to study!'), findsOneWidget);
      expect(find.text('--- End of pending messages ---'), findsOneWidget);
      // A shown nudge is marked acted upon exactly once (#1254).
      expect(nudgeRepo.markedIds, ['nudge-1']);
      expect(nudgeRepo.nudges.single.wasActedUpon, isTrue);
    });

    testWidgets('a shown nudge is not replayed on the next Mentor entry (#1254)',
        (tester) async {
      final nudgeRepo = NudgeReturningRepo();

      await tester.pumpWidget(buildMentorTestApp(nudgeRepo: nudgeRepo));
      await tester.pumpAndSettle();
      expect(find.text('Time to study!'), findsOneWidget);

      // Leave the screen (state disposed), then enter the Mentor tab again
      // with the same repository: the nudge was already shown once.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(buildMentorTestApp(nudgeRepo: nudgeRepo));
      await tester.pumpAndSettle();

      expect(find.text('Time to study!'), findsNothing);
      expect(find.text('--- While you were away ---'), findsNothing);
    });

    testWidgets('nudge loading exception does not crash the screen', (tester) async {
      await tester.pumpWidget(buildMentorTestApp(
        nudgeRepo: NudgeThrowingRepo(),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.auto_awesome), findsWidgets);
      expect(find.text('AI Mentor'), findsWidgets);
    });
  });

  group('MentorScreen - Scheduling & Planning', () {
    testWidgets('sending schedule message shows schedule dialog', (tester) async {
      await tester.pumpWidget(buildMentorTestApp(llmService: FakeLlmService(planningIntentResponse: scheduleAlgebraIntentResponse)));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'I want to schedule a lesson about algebra');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.byType(AlertDialog).evaluate().isNotEmpty) break;
      }

      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('schedule dialog Confirm is disabled while the topic is '
        'unresolved (#2836)', (tester) async {
      await tester.pumpWidget(buildMentorTestApp(llmService: FakeLlmService(planningIntentResponse: scheduleAlgebraIntentResponse)));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'I want to schedule a lesson about algebra');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.byType(AlertDialog).evaluate().isNotEmpty) break;
      }

      expect(find.byType(AlertDialog), findsOneWidget);
      final confirm = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Confirm'),
      );
      expect(confirm.onPressed, isNull,
          reason: 'no resolved topic means no booking');
    });

    testWidgets('schedule dialog cancel returns to chat', (tester) async {
      await tester.pumpWidget(buildMentorTestApp(llmService: FakeLlmService(planningIntentResponse: scheduleAlgebraIntentResponse)));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'I want to schedule a lesson about algebra');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.byType(AlertDialog).evaluate().isNotEmpty) break;
      }

      expect(find.byType(AlertDialog), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('schedule confirmation dialog confirm schedules lesson', (tester) async {
      await tester.pumpWidget(buildMentorTestApp(
        llmService: FakeLlmService(planningIntentResponse: scheduleAlgebraResolvedIntentResponse),
        topicRepository: FakeTopicListRepo([
          Topic(id: 'topic-algebra', title: 'Algebra', subjectId: 'subject-1', description: '', syllabusText: ''),
        ]),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'schedule a lesson about algebra');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.byType(AlertDialog).evaluate().isNotEmpty) break;
      }

      expect(find.byType(AlertDialog), findsOneWidget);

      await tester.tap(find.text('Confirm'));
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.byType(AlertDialog).evaluate().isEmpty) break;
      }
      await tester.pump(const Duration(milliseconds: 500));
      // dialog should be dismissed; the booked lesson's success message is
      // in the chat (the planner fake accepted the booking).
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(ChatBubble), findsWidgets);
      expect(find.textContaining('Lesson on "Algebra"'), findsOneWidget);
    });

    testWidgets('sends message with schedule intent and dialog shows topic', (tester) async {
      await tester.pumpWidget(buildMentorTestApp(llmService: FakeLlmService(planningIntentResponse: scheduleCalculusIntentResponse)));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'schedule a lesson about calculus');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.byType(AlertDialog).evaluate().isNotEmpty) break;
      }

      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('240-minute proposal keeps its duration on the 5-480 slider '
        'and books it unchanged (#3565)', (tester) async {
      final planner = FakePlannerService();
      await tester.pumpWidget(buildMentorTestApp(
        plannerService: planner,
        llmService: FakeLlmService(planningIntentResponse: scheduleAlgebra240ResolvedIntentResponse),
        topicRepository: FakeTopicListRepo([
          Topic(id: 'topic-algebra', title: 'Algebra', subjectId: 'subject-1', description: '', syllabusText: ''),
        ]),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField),
          'schedule a lesson about algebra for 240 min');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.byType(AlertDialog).evaluate().isNotEmpty) break;
      }

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.min, 5);
      expect(slider.max, 480);
      expect(slider.value, 240);
      expect(find.text('Duration: 240 minutes'), findsOneWidget);

      await tester.tap(find.text('Confirm'));
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.byType(AlertDialog).evaluate().isEmpty) break;
      }
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(AlertDialog), findsNothing);
      expect(planner.lastScheduledDurationMinutes, 240);
    });

    testWidgets('1-minute proposal floors onto the 5-minute slider step and '
        'books 5 minutes (#3565)', (tester) async {
      final planner = FakePlannerService();
      await tester.pumpWidget(buildMentorTestApp(
        plannerService: planner,
        llmService: FakeLlmService(planningIntentResponse: scheduleAlgebra1ResolvedIntentResponse),
        topicRepository: FakeTopicListRepo([
          Topic(id: 'topic-algebra', title: 'Algebra', subjectId: 'subject-1', description: '', syllabusText: ''),
        ]),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField),
          'schedule a lesson about algebra for 1 min');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.byType(AlertDialog).evaluate().isNotEmpty) break;
      }

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.value, 5);
      expect(find.text('Duration: 5 minutes'), findsOneWidget);

      await tester.tap(find.text('Confirm'));
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.byType(AlertDialog).evaluate().isEmpty) break;
      }
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(AlertDialog), findsNothing);
      expect(planner.lastScheduledDurationMinutes, 5);
    });

    testWidgets('off-grid 37-minute proposal snaps onto the 5-minute '
        'slider divisions', (tester) async {
      await tester.pumpWidget(buildMentorTestApp(llmService: FakeLlmService(planningIntentResponse: scheduleAlgebra37IntentResponse)));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField),
          'schedule a lesson about algebra for 37 min');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.byType(AlertDialog).evaluate().isNotEmpty) break;
      }

      expect(find.byType(AlertDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
      final slider = tester.widget<Slider>(find.byType(Slider));
      expect(slider.value, 35);
      expect(slider.value, greaterThanOrEqualTo(slider.min));
      expect(slider.value, lessThanOrEqualTo(slider.max));

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('plan message triggers roadmap confirmation dialog', (tester) async {
      await tester.pumpWidget(buildMentorTestApp(llmService: FakeLlmService(planningIntentResponse: planCalculus30IntentResponse)));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'plan for learning calculus in 30 days');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.text('Create Roadmap').evaluate().isNotEmpty) break;
      }

      expect(find.text('Create Roadmap'), findsWidgets);
      expect(find.textContaining('30-day learning roadmap'), findsOneWidget);
    });

    testWidgets('roadmap dialog confirm creates roadmap and shows success', (tester) async {
      final plannerNotifier = FakePlannerNotifier();

      await tester.pumpWidget(buildMentorTestApp(plannerNotifier: plannerNotifier, llmService: FakeLlmService(planningIntentResponse: planCalculus30IntentResponse)));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'plan for learning calculus in 30 days');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));

      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.text('Create Roadmap').evaluate().isNotEmpty) break;
      }

      expect(find.text('Create Roadmap'), findsWidgets);

      await tester.tap(find.widgetWithText(FilledButton, 'Create Roadmap'));
      await tester.pumpAndSettle();

      expect(plannerNotifier.didCreateRoadmap, isTrue);
      expect(plannerNotifier.createdGoal, 'learning calculus');
      expect(plannerNotifier.createdDays, 30);
      expect(find.textContaining('Roadmap'), findsWidgets);
    });

    testWidgets('roadmap dialog failure shows an error, not "Roadmap created" (#2298)',
        (tester) async {
      final plannerNotifier = FakePlannerNotifier()
        ..roadmapResultOverride = Result.failure('roadmap save failed');

      await tester.pumpWidget(buildMentorTestApp(plannerNotifier: plannerNotifier, llmService: FakeLlmService(planningIntentResponse: planCalculus30IntentResponse)));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'plan for learning calculus in 30 days');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));

      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.text('Create Roadmap').evaluate().isNotEmpty) break;
      }

      expect(find.text('Create Roadmap'), findsWidgets);
      await tester.tap(find.widgetWithText(FilledButton, 'Create Roadmap'));
      await tester.pumpAndSettle();

      expect(plannerNotifier.didCreateRoadmap, isTrue);
      expect(find.text('Failed to create roadmap'), findsWidgets);
      expect(find.textContaining('created!'), findsNothing);
    });

    testWidgets('plan without goal shows plan days message', (tester) async {
      await tester.pumpWidget(buildMentorTestApp());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'plan 60 days');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.textContaining('Mentor response').evaluate().isNotEmpty) break;
      }

      expect(find.textContaining('Mentor response'), findsOneWidget);
    });
  });

  group('MentorScreen - Suggested Actions', () {
    testWidgets('suggested action card appears only after the student sends a message', (tester) async {
      final tracker = FakeProgressTracker();
      tracker.setRecommendations([
        {
          'type': 'review',
          'priority': 'high',
          'message': 'Focus on reviewing fundamentals',
        },
      ]);
      await tester.pumpWidget(buildMentorTestApp(progressTracker: tracker));
      await tester.pumpAndSettle();

      expect(find.textContaining('Focus on reviewing fundamentals'), findsNothing);
      expect(find.byType(TextField).hitTestable(), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'How am I doing?');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.lightbulb_outline), findsOneWidget);
      expect(
        find.textContaining('Focus on reviewing fundamentals'),
        findsOneWidget,
      );
    });

    testWidgets('suggested action card can be dismissed', (tester) async {
      final tracker = FakeProgressTracker();
      tracker.setRecommendations([
        {
          'type': 'review',
          'priority': 'high',
          'message': 'Focus on reviewing fundamentals',
        },
      ]);
      await tester.pumpWidget(buildMentorTestApp(progressTracker: tracker));
      await tester.pumpAndSettle();

      expect(find.textContaining('Focus on reviewing fundamentals'), findsNothing);
      expect(find.byType(TextField).hitTestable(), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'How am I doing?');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.lightbulb_outline), findsOneWidget);

      await tester.tap(find.byTooltip('Dismiss'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.lightbulb_outline), findsNothing);
    });

    testWidgets('suggested action error card shown when service fails', (tester) async {
      await tester.pumpWidget(buildMentorTestApp(
        progressTracker: ThrowingProgressTracker(),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('An error occurred. Please try again.'), findsOneWidget);
    });

    testWidgets('suggested action error card retry reattempts loading', (tester) async {
      await tester.pumpWidget(buildMentorTestApp(
        progressTracker: ThrowingProgressTracker(),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('An error occurred. Please try again.'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.error_outline), findsOneWidget);
    });
  });

  group('MentorScreen - Weak Topic Errors', () {
    testWidgets('weak topic with no subjectId shows snackbar', (tester) async {
      final masteryGraph = FakeMasteryGraphService();
      final now = DateTime.now();
      masteryGraph.setWeakTopics([
        MasteryState(
          studentId: 'test', topicId: 'algebra',
          accuracy: 0.35, lastAttempt: now, lastUpdated: now,
        ),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            llmServiceProvider.overrideWithValue(FakeLlmService()),
            settingsProvider.overrideWith(
              (ref) => SettingsController(FakeSettingsRepo()),
            ),
            plannerServiceProvider.overrideWithValue(FakePlannerService()),
            mentorEngagementNudgeRepoProvider.overrideWithValue(FakeNudgeRepo()),
            mentorSessionRepositoryProvider.overrideWithValue(FakeSessionRepo()),
            masteryGraphServiceProvider.overrideWithValue(masteryGraph),
            mentorProgressTrackerProvider.overrideWithValue(FakeProgressTracker()),
            databaseProvider.overrideWithValue(fakeMentorDatabaseService()),
            topicRepositoryProvider.overrideWithValue(FakeTopicRepoNoSubject()),
            llmAgentProvider.overrideWith((ref, studentId) => null),
            longTermMemoryProvider.overrideWithValue(FakeLongTermMemory()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: const MentorScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('algebra'));
      await tester.pumpAndSettle();

      expect(find.text('Could not find subject for this topic.'), findsOneWidget);
    });

    testWidgets('weak topic with topic fetch error shows snackbar', (tester) async {
      final masteryGraph = FakeMasteryGraphService();
      final now = DateTime.now();
      masteryGraph.setWeakTopics([
        MasteryState(
          studentId: 'test', topicId: 'algebra',
          accuracy: 0.35, lastAttempt: now, lastUpdated: now,
        ),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            llmServiceProvider.overrideWithValue(FakeLlmService()),
            settingsProvider.overrideWith(
              (ref) => SettingsController(FakeSettingsRepo()),
            ),
            plannerServiceProvider.overrideWithValue(FakePlannerService()),
            mentorEngagementNudgeRepoProvider.overrideWithValue(FakeNudgeRepo()),
            mentorSessionRepositoryProvider.overrideWithValue(FakeSessionRepo()),
            masteryGraphServiceProvider.overrideWithValue(masteryGraph),
            mentorProgressTrackerProvider.overrideWithValue(FakeProgressTracker()),
            databaseProvider.overrideWithValue(fakeMentorDatabaseService()),
            topicRepositoryProvider.overrideWithValue(FakeTopicRepoThrowing()),
            llmAgentProvider.overrideWith((ref, studentId) => null),
            longTermMemoryProvider.overrideWithValue(FakeLongTermMemory()),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: const MentorScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Progress Report'));
      await tester.pumpAndSettle();

      // lib now shows "Unknown" when topic fetch fails (Result.failure), not the raw topicId
      await tester.tap(find.text('Unknown'));
      await tester.pumpAndSettle();

      expect(find.text('Could not find subject for this topic.'), findsOneWidget);
    });
  });

  group('MentorScreen - Retry Banner (#1056)', () {
    testWidgets(
        'successful send clears the stale retry banner and retry never '
        'resends the old failed text', (tester) async {
      final llmService = ToggleableFakeLlmService(shouldThrowNow: true);

      await tester.pumpWidget(buildMentorTestApp(llmService: llmService));
      await tester.pumpAndSettle();

      // First send fails: the retry banner appears.
      await tester.enterText(find.byType(TextField), 'first failed question');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      expect(find.text('Message failed. Tap to retry.'), findsOneWidget);
      // MentorService wraps the student text in its system prompt, so match
      // on the trailing student turn rather than exact equality.
      expect(llmService.messages, hasLength(1));
      expect(llmService.messages.single, endsWith('first failed question'));

      // Student types a new message and sends it successfully.
      llmService.shouldThrowNow = false;
      await tester.enterText(find.byType(TextField), 'second question');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      // The stale banner is gone and the old failed text was not resent.
      expect(find.text('Message failed. Tap to retry.'), findsNothing);
      expect(llmService.messages, hasLength(2));
      expect(llmService.messages.last, endsWith('second question'));

      // Draft typed after the successful send is preserved: with no banner
      // there is no Retry affordance to overwrite it with stale text.
      await tester.enterText(find.byType(TextField), 'draft after success');
      await tester.pump();
      final controller =
          tester.widget<TextField>(find.byType(TextField)).controller;
      expect(controller?.text, 'draft after success');
      expect(find.text('Message failed. Tap to retry.'), findsNothing);
    });
  });
}
