// Golden (visual) tests for `TutorScreen` using the `flutter_to_image`
// package — the teaching-mode top-level screen golden test
// (per `docs/vision_next_term.md` §1.1: at least one golden test per
// top-level screen: dashboard, planner, teaching, mentor, practice, lessons).
//
// These goldens catch pixel-level regressions (layout overflow, contrast,
// density, stale-l10n, desktop-width truncation) that the structural widget
// tests in `tutor_screen_test.dart` cannot.
//
// See: docs/development/visual-testing.md

import 'dart:convert';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/providers/llm_providers.dart'
    show liveVoiceFactoryProvider;
import '../../../helpers/fake_lesson_call.dart';
import 'package:flutter/semantics.dart' show SemanticsData;
import 'package:flutter/services.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart'
    show settingsProvider, SettingsController;
import 'package:studyking/core/providers/service_providers.dart'
    show studentIdValueProvider, studentIdServiceProvider, voiceServiceProvider;
import 'package:studyking/core/providers/llm_agent_providers.dart'
    show llmAgentProvider;
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/voice_service.dart';
import 'package:studyking/core/data/database_service.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/practice/services/spaced_repetition_service.dart';
import 'package:studyking/features/teaching/presentation/tutor_screen.dart';
import 'package:studyking/features/teaching/services/conversation_manager.dart';
import 'package:studyking/features/teaching/services/exercise_evaluator.dart';
import 'package:studyking/features/teaching/services/tutor_service.dart';
import 'package:studyking/features/teaching/data/models/evaluation_result.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/models/settings_update.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../helpers/fakes.dart';
import '../../../helpers/visual_goldens.dart';

// ---------------------------------------------------------------------------
// Fakes — hand-written (no mockito/mocktail) per AGENTS.md. No Hive I/O.
// ---------------------------------------------------------------------------

/// LLM whose chat stream yields instantly — lets TutorScreen's greeting
/// complete within `renderWidgetToPng`'s `_pumpAndSettle` frame budget.
class _FakeLlmService extends LlmService {
  final Locale fixtureLocale;

  _FakeLlmService([this.fixtureLocale = const Locale('en')])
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
    bool cacheable = true,
  }) async {
    return Result.success(
      '{"goals":["goal1"],"sections":[{"title":"intro","duration":10,"type":"explanation"}]}',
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
    String? imageDataUrl,
    bool cacheable = true,
  }) async* {
    yield fixtureLocale.languageCode == 'es'
        ? r'''## Funciones lineales
La pendiente de $y=2x+1$ es **2**. Si $x$ aumenta en uno, $y$ aumenta en dos.
```line Dos pendientes
| x | A | B |
|---|---|---|
| 0 | 1 | 1 |
| 1 | 3 | 2 |
| 2 | 5 | 3 |
| 3 | 7 | 4 |
```
¿Cuál de las dos rectas representa la ecuación?'''
        : r'''## Linear functions
The slope of $y=2x+1$ is **2**. Every time $x$ increases by one, $y$ increases by two.
```line Comparing slopes
| x | A | B |
|---|---|---|
| 0 | 1 | 1 |
| 1 | 3 | 2 |
| 2 | 5 | 3 |
| 3 | 7 | 4 |
```
Which line represents the equation?''';
  }
}

/// Exercise evaluator that always returns a fixed result.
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
      EvaluationResult(score: 0.8, explanation: 'Good work.'),
    );
  }
}

/// Minimal MasteryGraphService fake — returns empty results, no Hive I/O.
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
    String? sessionId,
  }) async => Result.success([]);

  @override
  Future<Result<List<QuestionMasteryState>>> getAtRiskQuestions(
    String studentId, {
    double threshold = 0.5,
  }) async => Result.success([]);

  @override
  Future<Result<Map<String, dynamic>>> getMasterySnapshot(
    String studentId,
  ) async => Result.success({});
}

/// Minimal SpacedRepetitionService fake — returns empty results.
class _FakeSpacedRepetitionService extends SpacedRepetitionService {
  _FakeSpacedRepetitionService()
    : super(
        questionRepo: FakeQuestionRepository(),
        attemptRepo: FakeAttemptRepository(),
      );

  @override
  Future<Result<List<Question>>> getQuestionsDueForReview({
    DateTime? asOf,
  }) async => Result.success([]);

  @override
  Future<Result<List<Question>>> getTopicTimeDue(String topicId) async =>
      Result.success([]);
}

// ---------------------------------------------------------------------------
// Null repositories — no-op init, no Hive I/O.
// ---------------------------------------------------------------------------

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

// ---------------------------------------------------------------------------
// Settings / voice / student-id fakes
// ---------------------------------------------------------------------------

class _FakeSettingsRepository extends SettingsRepository {
  final SettingsBox _box = SettingsBox();

  @override
  Future<Result<SettingsBox>> getSettings() async => Result.success(_box);

  @override
  Future<Result<void>> updateSettings(SettingsUpdate update) async =>
      Result.success(null);
}

class _FakeVoiceService extends VoiceService {
  _FakeVoiceService(this.permission);
  final bool permission;

  @override
  Future<void> stopSpeaking() async {}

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
  Future<bool> requestPermission() async => permission;
}

// ---------------------------------------------------------------------------
// TutorService fake — startLesson returns a pre-configured ConversationManager
// with an instant LLM stream so the greeting completes within the frame budget.
// ---------------------------------------------------------------------------

class _FakeTutorService extends TutorService {
  final LlmService llm;
  ConversationManager? lastManager;

  _FakeTutorService({LlmService? llmService})
    : llm = llmService ?? _FakeLlmService(),
      super(
        database: DatabaseService(
          topicRepository: FakeTopicRepository(),
          questionRepository: FakeQuestionRepository(),
          attemptRepository: FakeAttemptRepository(),
          lessonRepository: _NullLessonRepository(),
          sessionRepository: FakeSessionRepository(),
          subjectRepository: _NullSubjectRepository(),
          conversationRepository: _NullConversationRepository(),
          tutorSessionRepository: FakeTutorSessionRepository(),
        ),
        llmService: llmService ?? _FakeLlmService(),
        masteryService: _FakeMasteryGraphService(),
        spacedRepetitionService: _FakeSpacedRepetitionService(),
        modelId: 'test-model',
        exerciseEvaluator: _FakeExerciseEvaluator(),
        conversationRepository: _NullConversationRepository(),
      );

  @override
  Future<Result<ConversationManager>> startLesson({
    required String studentId,
    required String subjectId,
    required String topicId,
    required String topicTitle,
    int durationMinutes = 45,
    String? scheduledSessionId,
    String? openedLessonId,
    required String localeName,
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
      intentResolver: FakeConversationIntentResolver(),
    );
    await manager.initialize();
    lastManager = manager;
    return Result.success(manager);
  }

  @override
  Future<Result<void>> endLesson() async => Result.success(null);
}

// ---------------------------------------------------------------------------
// Widget builder
// ---------------------------------------------------------------------------

/// Builds `TutorScreen` wrapped in `MaterialApp` + `ProviderScope` with
/// hand-written fakes.
///
/// `MaterialApp` is required because `TutorScreen`'s `AppBar` contains
/// `Tooltip` and `PopupMenuButton` widgets that need an `Overlay` ancestor.
/// Since `MaterialApp` creates its own Theme/MediaQuery/Locale, we loop
/// manually instead of using `renderGoldenMatrixFull` — each matrix cell
/// builds a fresh `MaterialApp` widget tree.
///
/// All Riverpod overrides use hand-written fakes (not `mockito`/`mocktail`)
/// per `AGENTS.md`. No Hive I/O: `StudentIdService.getStudentId()` returns a
/// UUID without requiring Hive box initialization.
///
/// `pushed: true` mirrors production, where the tutor is reached through the
/// app router, so the AppBar back affordance and pushed title gutter are
/// captured instead of the root-route layout.
Widget buildTutorGolden(
  Locale locale,
  ThemeMode theme,
  double textScale, {
  bool microphonePermission = true,
}) {
  return screenGoldenApp(
    // TutorScreen already contains its own Scaffold.
    ProviderScope(
      overrides: [
        studentIdValueProvider.overrideWith((ref) => 'test-student-id'),
        studentIdServiceProvider.overrideWithValue(FakeStudentIdService()),
        settingsProvider.overrideWith(
          (ref) => SettingsController(_FakeSettingsRepository()),
        ),
        liveVoiceFactoryProvider.overrideWithValue(
          () => FakeLessonCall(
            caption: 'Try dividing both sides of the equation by three.',
          ),
        ),
        voiceServiceProvider.overrideWithValue(
          _FakeVoiceService(microphonePermission),
        ),
        llmAgentProvider.overrideWith((ref, studentId) => null),
      ],
      child: TutorScreen(
        topicId: '',
        topicTitle: 'Algebra',
        subjectId: 'math',
        durationMinutes: 45,
        tutorService: _FakeTutorService(llmService: _FakeLlmService(locale)),
      ),
    ),
    locale: locale,
    theme: theme,
    textScale: textScale,
    pushed: true,
  );
}

class TutorContrastGuideline extends PaintedTextContrastGuideline {
  // The chart's data button can be scrolled half out of view.
  TutorContrastGuideline()
    : super({
        for (final locale in visualLocales)
          lookupAppLocalizations(locale).chartData,
      });

  static final _teachingLabels = {
    for (final locale in visualLocales)
      lookupAppLocalizations(locale).phaseTeaching,
  };

  @override
  bool shouldSkipNode(SemanticsData data) =>
      super.shouldSkipNode(data) ||
      (data.flagsCollection.isHeader && _teachingLabels.contains(data.label));

  @override
  Future<Evaluation> evaluate(WidgetTester tester) async {
    final result = await super.evaluate(tester);
    final context = tester.element(find.byType(TutorScreen));
    final label = AppLocalizations.of(context)!.phaseTeaching;
    final heading = find.text(label);
    final scaffold = tester.widget<Scaffold>(
      find.ancestor(of: heading, matching: find.byType(Scaffold)).first,
    );
    final theme = Theme.of(context);
    final foreground = tester.widget<Text>(heading).style!.color!;
    final background =
        scaffold.backgroundColor ?? theme.scaffoldBackgroundColor;
    final luminances = [
      foreground.computeLuminance(),
      background.computeLuminance(),
    ]..sort();
    final ratio = (luminances.last + 0.05) / (luminances.first + 0.05);
    // Flutter samples four pixels outside the text and picks up the progress
    // bar's divider. Check the heading against the surface it is painted on.
    return ratio >= 4.5
        ? result
        : result + Evaluation.fail('$label has a contrast ratio of $ratio.');
  }
}

Future<void> loadTutorGoldenFonts() async {
  await loadScreenshotFonts();
  // Widget tests disable asset fonts. Load the same math glyphs as the app.
  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final family in manifest.cast<Map<String, dynamic>>()) {
    final name = family['family'] as String;
    if (!name.startsWith('packages/flutter_math_fork/')) continue;
    final loader = FontLoader(name);
    for (final font in family['fonts'] as List) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

void main() {
  setUpAll(loadTutorGoldenFonts);
  testWidgets('the tutor title and lesson share the form column', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final size in [phone, desktop, const Size(1440, 900)]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        buildTutorGolden(const Locale('en'), ThemeMode.light, 1),
      );
      await tester.pumpAndSettle();
      final title = tester.getTopLeft(find.text('Algebra')).dx;
      final bar = tester.getRect(find.byType(LinearProgressIndicator).first);
      final inset = size == phone
          ? 12.0
          : (size.width - ResponsiveUtils.formMaxWidth) / 2;
      // Production pushes the tutor route, so ScreenAppBar reserves the
      // leading back control (inset + 48) before the title; the lesson body
      // keeps the plain form column.
      expect(title, closeTo(inset + 48, 1));
      expect(bar.left, closeTo(inset, 1));
      expect(bar.right, closeTo(size.width - inset, 1));
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('Spanish lesson includes the localized chart and question', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final size in [phone, desktop]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        buildTutorGolden(const Locale('es'), ThemeMode.light, 2),
      );
      await tester.pumpAndSettle();
      expect(find.text('Dos pendientes'), findsOneWidget);
      expect(
        find.textContaining('representa la ecuación?', findRichText: true),
        findsWidgets,
      );
      expect(find.text('Comparing slopes'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('enlarged tutor chart scrolls to the data table', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final size in [phone, desktop]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        buildTutorGolden(const Locale('en'), ThemeMode.light, 2),
      );
      await tester.pumpAndSettle();
      final title = find.text('Comparing slopes');
      await tester.ensureVisible(title);
      await tester.pumpAndSettle();
      expect(
        tester.getBottomLeft(title).dy,
        lessThan(tester.getTopLeft(find.text('A')).dy),
      );
      final action = find.text('View data');
      await tester.ensureVisible(action);
      await tester.pumpAndSettle();
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(find.text('5'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
    }
  });
  visualMatrix(
    'tutor_screen',
    buildTutorGolden,
    kind: GoldenKind.screen,
    contrastGuideline: TutorContrastGuideline(),
  );
}
