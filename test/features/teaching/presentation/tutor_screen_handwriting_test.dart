import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/teaching/presentation/tutor_screen.dart';
import 'package:studyking/features/teaching/services/conversation_manager.dart';
import 'package:studyking/features/teaching/services/exercise_evaluator.dart';
import 'package:studyking/features/teaching/services/tutor_service.dart';
import 'package:studyking/features/teaching/data/models/evaluation_result.dart';
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdValueProvider, studentIdServiceProvider, voiceServiceProvider;
import 'package:studyking/core/providers/shared_providers.dart'
    show settingsProvider, SettingsController;
import 'package:studyking/core/providers/llm_agent_providers.dart'
    show llmAgentProvider;
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/services/voice_service.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

import '../../../helpers/fakes.dart';

class _FakeLlmService extends LlmService {
  _FakeLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test-key',
          ),
        );

  @override
  Future<Result<String>> chat({
    required String message,
    required String modelId,
    String? systemPrompt,
    String localeName = 'en',
    ConversationMemory? memory,
    List<Map<String, String>>? history,
    String feature = 'general',
    String? taskType,
    String? sessionId,
  }) async {
    return Result.success(
      '{"goals":["goal1"],"sections":[{"title":"intro","duration":10,"type":"explanation"}],"checkpoints":["cp1"],"estimatedDifficulty":2}',
    );
  }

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
  }) async* {
    yield 'Mock tutor response';
  }
}

class _FakeExerciseEvaluator extends ExerciseEvaluator {
  _FakeExerciseEvaluator()
      : super(
          llmService: _FakeLlmService(),
          modelId: 'test-model',
          localeName: 'en',
        );

  @override
  Future<Result<EvaluationResult>> evaluate({
    required String question,
    required String studentAnswer,
    required String subjectId,
    required String topicTitle,
    String? systemPrompt,
    String? userPrompt,
  }) async {
    return Result.success(
      EvaluationResult(score: 0.8, explanation: 'Good'),
    );
  }
}

class _FakeMasteryGraphService extends MasteryGraphService {
  _FakeMasteryGraphService()
      : super(
          masteryStateRepo: null,
          questionMasteryRepo: null,
          topicDependencyRepo: null,
          questionEvaluationRepo: null,
          calculationService: null,
        );

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(
    String studentId, {
    String? subjectId,
  }) async {
    return Result.success([]);
  }

  @override
  Future<Result<List<QuestionMasteryState>>> getAtRiskQuestions(
    String studentId, {
    double threshold = 0.5,
  }) async {
    return Result.success([]);
  }
}

class _FakeSpacedRepetitionService extends SpacedRepetitionService {
  _FakeSpacedRepetitionService()
      : super(
          questionRepo: FakeQuestionRepository(),
          attemptRepo: FakeAttemptRepository(),
          srEngine: null,
        );

  @override
  Future<Result<List<Question>>> getTopicTimeDue(String topicId) async {
    return Result.success([]);
  }
}

class _NullConversationRepository extends ConversationRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
}

class _NullLessonRepository extends LessonRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
}

class _NullSubjectRepository extends SubjectRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);
}

DatabaseService _createFakeDatabase() {
  return DatabaseService(
    topicRepository: FakeTopicRepository(),
    questionRepository: FakeQuestionRepository(),
    attemptRepository: FakeAttemptRepository(),
    lessonRepository: _NullLessonRepository(),
    sessionRepository: FakeSessionRepository(),
    subjectRepository: _NullSubjectRepository(),
    conversationRepository: _NullConversationRepository(),
    tutorSessionRepository: FakeTutorSessionRepository(),
  );
}

class _FakeSettingsRepository extends SettingsRepository {
  final SettingsBox _box = SettingsBox();

  @override
  Future<Result<SettingsBox>> getSettings() async => Result.success(_box);

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async =>
      Result.success(null);
}

class _FakeStudentIdService extends StudentIdService {
  @override
  Result<String> getStudentId() => Result.success('test-student-id');
}

class _FakeVoiceService extends VoiceService {
  @override
  bool get isAvailable => true;
  @override
  bool get isListening => false;
  @override
  Stream<String> get transcribedText => const Stream.empty();
  @override
  Future<Result<void>> startListening({String? localeName}) async =>
      Result.success(null);
  @override
  Future<void> stopListening() async {}
  @override
  Future<bool> requestPermission() async => true;
}

/// TutorService that starts the lesson already in the exercise step, so the
/// "solve on canvas" inline entry is visible without driving the full
/// exercise-keyword flow.
class _ExercisePhaseTutorService extends TutorService {
  final LlmService llm;

  _ExercisePhaseTutorService()
      : llm = _FakeLlmService(),
        super(
          database: _createFakeDatabase(),
          llmService: _FakeLlmService(),
          masteryService: _FakeMasteryGraphService(),
          spacedRepetitionService: _FakeSpacedRepetitionService(),
          modelId: 'test-model',
          exerciseEvaluator: _FakeExerciseEvaluator(),
          conversationRepository: _NullConversationRepository(),
        );

  @override
  Future<ConversationManager> startLesson({
    required String studentId,
    required String subjectId,
    required String topicId,
    required String topicTitle,
    int durationMinutes = 45,
    String? scheduledSessionId,
    String localeName = 'en',
  }) async {
    final manager = ConversationManager(
      llmService: llm,
      modelId: 'test-model',
      sessionId: 'test-session',
      studentId: studentId,
      topicTitle: topicTitle,
      subjectId: subjectId,
      topicId: topicId,
      exerciseEvaluator: _FakeExerciseEvaluator(),
      localeName: localeName,
    );
    await manager.initialize();
    manager.transitionToExercise();
    return manager;
  }

  @override
  Future<Result<void>> endLesson() async => Result.success(null);
}

Widget _wrapApp(Widget child) {
  return ProviderScope(
    overrides: [
      studentIdValueProvider.overrideWith((ref) => 'test-student-id'),
      studentIdServiceProvider.overrideWithValue(_FakeStudentIdService()),
      settingsProvider.overrideWith(
        (ref) => SettingsController(_FakeSettingsRepository()),
      ),
      voiceServiceProvider.overrideWithValue(_FakeVoiceService()),
      llmAgentProvider.overrideWith((ref, studentId) => null),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: child,
    ),
  );
}

void main() {
  group('TutorScreen solve-on-canvas entry', () {
    testWidgets('shows canvas entry during exercise step', (tester) async {
      final l10n = lookupAppLocalizations(const Locale('en'));

      await tester.pumpWidget(
        _wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Fractions',
            subjectId: 'math',
            tutorService: _ExercisePhaseTutorService(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      // Behavioral: exercise-phase entry routes canvas strokes as inline
      // lesson input instead of leaving canvas as a question-type widget.
      expect(find.text(l10n.openDrawingCanvas), findsWidgets);
      expect(find.byIcon(Icons.draw_outlined), findsWidgets);
    });

    testWidgets('canvas entry opens drawing dialog', (tester) async {
      await tester.pumpWidget(
        _wrapApp(
          TutorScreen(
            topicId: '',
            topicTitle: 'Fractions',
            subjectId: 'math',
            tutorService: _ExercisePhaseTutorService(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));

      // The inline exercise entry is an OutlinedButton (the composer also has
      // an IconButton with the same tooltip, so tap the outlined entry).
      final entry = find.widgetWithText(OutlinedButton, 'Open drawing canvas');
      expect(entry, findsOneWidget);

      await tester.tap(entry);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Drawing canvas dialog appears with save action.
      expect(find.byType(Dialog), findsOneWidget);
    });
  });
}
