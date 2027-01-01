import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/ingestion/presentation/source_detail_screen.dart';
import 'package:studyking/features/ingestion/services/source_artifact_service.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/repositories/concept_map_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/study_guide_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/features/ingestion/providers/ingestion_providers.dart'
    show contentPipelineProvider;
import 'package:studyking/features/ingestion/services/content_pipeline.dart';
import 'package:studyking/features/questions/services/question_validator.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../helpers/locale_switch_harness.dart';
import '../../../helpers/navigator_observer_helper.dart';

class _FakeSourceRepo extends SourceRepository {
  final Map<String, Source> _sources;
  bool _shouldThrow = false;
  bool _failOnGetResult = false;
  bool _failOnSave = false;
  bool _createShouldFail = false;
  bool _failOnDelete = false;

  _FakeSourceRepo(this._sources);

  void setThrowOnGet(bool shouldThrow) => _shouldThrow = shouldThrow;
  void setFailOnGetResult(bool fail) => _failOnGetResult = fail;
  void setFailOnSave(bool fail) => _failOnSave = fail;
  void setFailOnDelete(bool fail) => _failOnDelete = fail;
  set createShouldFail(bool v) => _createShouldFail = v;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<Source?>> get(String key) async {
    if (_shouldThrow) throw Exception('Source fetch failed');
    if (_failOnGetResult) return Result.failure('Hive read failed');
    return Result.success(_sources[key]);
  }

  @override
  Future<Result<List<Source>>> getAll() async => Result.success(_sources.values.toList());

  @override
  Future<Result<void>> create(Source source) async {
    if (_createShouldFail) return Result.failure('Hive write failed');
    _sources[source.id] = source;
    return Result.success(null);
  }

  @override
  Future<Result<void>> save(String key, Source item) async {
    if (_failOnSave) return Result.failure('Save failed');
    _sources[key] = item;
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    if (_failOnDelete) return Result.failure('Hive write failed');
    _sources.remove(key);
    return Result.success(null);
  }
}

class _FakeLlmService extends LlmService {
  _FakeLlmService()
      : super(
          config: const LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test',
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
    return Result.success('');
  }
}

/// Pipeline fake for #700: mirroring the real pipeline, a failure first
/// persists the failed status/error onto the stored source, then returns
/// [Result.failure]; a success persists the reprocessed source.
class _FakeReprocessPipeline extends ContentPipeline {
  final Map<String, Source> _store;
  bool shouldFail = false;
  int reprocessCalls = 0;
  int cancelCalls = 0;
  final List<String> cancelForSourceCalls = <String>[];
  bool? lastGenerateQuestions;
  List<String>? lastOldQuestionIds;
  bool? lastKeepOldQuestions;
  Completer<Result<Source>>? gate;
  /// Optional staged progress emissions (#3861 tests): each entry is
  /// emitted through `onProgress` and then waits for the matching gate.
  List<(ProcessingStatus, String)> stageEmissions = const [];
  List<Completer<void>> stageGates = const [];

  _FakeReprocessPipeline(this._store)
      : super(
          llmService: _FakeLlmService(),
          sourceRepository: _FakeSourceRepo({}),
          topicRepository: _FakeTopicRepo(),
          questionRepository: _FakeQuestionRepo(),
          transcriptionModelId: 'test-model',
          localeName: 'en',
        );

  @override
  Future<Result<Source>> reprocessSource(
    Source source, {
    required String classificationModelId,
    required String summarizationModelId,
    required String generationModelId,
    List<String> possibleTopics = const [],
    bool generateQuestions = false,
    bool generateLessons = false,
    bool generateSlideDecks = false,
    bool generateFlashcards = false,
    QuestionDataValidator? validator,
    List<String> allowedQuestionTypes = const [
      'singleChoice',
      'multiChoice',
      'typedAnswer',
      'mathExpression',
      'essay',
    ],
    ProcessingProgressCallback? onProgress,
    List<String>? oldQuestionIds,
    bool keepOldQuestions = false,
  }) async {
    reprocessCalls++;
    lastKeepOldQuestions = keepOldQuestions;
    lastGenerateQuestions = generateQuestions;
    lastOldQuestionIds =
        oldQuestionIds == null ? null : List<String>.from(oldQuestionIds);
    for (var i = 0; i < stageEmissions.length; i++) {
      onProgress?.call(stageEmissions[i].$1, stageEmissions[i].$2);
      if (i < stageGates.length) await stageGates[i].future;
    }
    if (gate != null) {
      final gated = await gate!.future;
      if (gated.isSuccess && gated.data != null) {
        _store[gated.data!.id] = gated.data!;
      }
      return gated;
    }
    if (shouldFail) {
      final failed = source.copyWith(
        processingStatus: 'failed',
        errorMessage: 'LLM exploded',
      );
      _store[failed.id] = failed;
      return Result.failure('LLM exploded');
    }
    final done = source.copyWith(
      processingStatus: 'completed',
      summary: 'Reprocessed summary',
    );
    _store[done.id] = done;
    return Result.success(done);
  }

  @override
  void cancel() {
    cancelCalls++;
    super.cancel();
  }

  @override
  void cancelForSource(String sourceId) {
    cancelForSourceCalls.add(sourceId);
    super.cancelForSource(sourceId);
  }
}

class _FakeSubjectRepo extends SubjectRepository {
  bool failOnGet = false;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Subject>>> getAll() async => Result.success([]);

  @override
  Future<Result<Subject?>> get(String key) async {
    if (failOnGet) return Result.failure('Hive read failed');
    return Result.success(null);
  }
}

class _FakeTopicRepo extends TopicRepository {
  final List<Topic> _topics;
  bool failOnGetBySubject = false;

  _FakeTopicRepo([this._topics = const []]);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Topic>>> getAll() async => Result.success(_topics);

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async {
    if (failOnGetBySubject) return Result.failure('Hive read failed');
    return Result.success(_topics);
  }
}

class _FakeQuestionRepo extends QuestionRepository {
  final Map<String, Question> _questions;
  final Set<String> failDeleteIds = {};
  bool failOnGetAll = false;
  bool failOnGet = false;
  bool deleteShouldFail = false;
  bool createShouldFail = false;

  _FakeQuestionRepo([List<Question> questions = const []])
      : _questions = {for (final q in questions) q.id: q};

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Question>>> getAll() async {
    if (failOnGetAll) return Result.failure('Hive read failed');
    return Result.success(_questions.values.toList());
  }

  @override
  Future<Result<Question?>> get(String key) async {
    if (failOnGet) return Result.failure('Hive read failed');
    return Result.success(_questions[key]);
  }

  @override
  Future<Result<void>> create(Question question) async {
    if (createShouldFail) return Result.failure('Hive write failed');
    _questions[question.id] = question;
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    if (deleteShouldFail || failDeleteIds.contains(key)) {
      return Result.failure('Hive write failed');
    }
    _questions.remove(key);
    return Result.success(null);
  }
}

/// Records the #1201 cascade calls so the delete/Undo wiring can be asserted
/// without touching Hive.
class _FakeArtifactService extends SourceArtifactService {
  _FakeArtifactService({this.artifacts = const GeneratedArtifacts()})
      : super(
          flashcardRepo: FlashcardRepository(),
          studyGuideRepo: StudyGuideRepository(),
          conceptMapRepo: ConceptMapRepository(),
        );

  GeneratedArtifacts artifacts;
  int snapshotCalls = 0;
  int deleteForSourceCalls = 0;
  final List<GeneratedArtifacts> restored = [];

  @override
  Future<Result<GeneratedArtifacts>> snapshotForSource(String sourceId, {
    List<String> lessonIds = const [],
  }) async {
    snapshotCalls++;
    return Result.success(artifacts);
  }

  @override
  Future<Result<void>> deleteForSource(String sourceId, {
    List<String> lessonIds = const [],
  }) async {
    deleteForSourceCalls++;
    return Result.success(null);
  }

  @override
  Future<Result<void>> restore(GeneratedArtifacts artifacts) async {
    restored.add(artifacts);
    return Result.success(null);
  }
}

Widget _buildWidget({
  required String sourceId,
  SourceRepository? sourceRepo,
  SubjectRepository? subjectRepo,
  TopicRepository? topicRepo,
  QuestionRepository? questionRepo,
  SourceArtifactService? artifactService,
  TestNavigatorObserver? navigatorObserver,
  ContentPipeline? pipeline,
}) {
  return ProviderScope(
    overrides: pipeline != null
        ? [contentPipelineProvider.overrideWithValue(pipeline)]
        : const [],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      home: SourceDetailScreen(
        sourceId: sourceId,
        sourceRepo: sourceRepo,
        subjectRepo: subjectRepo,
        topicRepo: topicRepo,
        questionRepo: questionRepo,
        artifactService: artifactService ?? _FakeArtifactService(),
      ),
    ),
  );
}

/// Pumps the app with SourceDetailScreen pushed over a home Scaffold, like
/// the real navigation stack. The home Scaffold stays mounted across the
/// delete-pop, so the delete SnackBar (and any queued error SnackBar shown
/// by the Undo action) keep a root Scaffold to present in.
Future<void> _pumpDetailOverHome(
  WidgetTester tester, {
  required _FakeSourceRepo sourceRepo,
  QuestionRepository? questionRepo,
  SourceArtifactService? artifactService,
  ContentPipeline? pipeline,
}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: pipeline != null
        ? [contentPipelineProvider.overrideWithValue(pipeline)]
        : const [],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () {
              Navigator.push<void>(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => SourceDetailScreen(
                    sourceId: 'src1',
                    sourceRepo: sourceRepo,
                    subjectRepo: _FakeSubjectRepo(),
                    topicRepo: _FakeTopicRepo(),
                    questionRepo: questionRepo ?? _FakeQuestionRepo(),
                    artifactService:
                        artifactService ?? _FakeArtifactService(),
                  ),
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
}

/// Runs the overflow-menu delete flow: open menu, tap Delete, confirm dialog.
/// Optionally ticks "also delete questions" before confirming.
/// Ends with pumpAndSettle so the popped route's exit animation completes and
/// the delete SnackBar (re-hosted by the still-mounted root Scaffold) is
/// on-screen and hittable.
Future<void> _deleteSourceViaMenu(
  WidgetTester tester, {
  bool alsoDeleteQuestions = false,
}) async {
  await tester.tap(find.byIcon(Icons.more_vert));
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.text('Delete').last);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
  if (alsoDeleteQuestions) {
    await tester.tap(find.widgetWithText(
        CheckboxListTile, 'Also delete questions generated from this source'));
    await tester.pump();
  }
  await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
  await tester.pumpAndSettle();
}

void main() {
  final mockSource = Source(
    id: 'src1',
    title: 'Physics Textbook',
    type: SourceType.pdf,
    subjectId: 'sub1',
    studentId: 'stu1',
    processingStatus: 'completed',
    summary: 'This is a summary of physics concepts.',
    extractedText: 'Newton\'s laws of motion...',
    createdAt: DateTime(2024, 1, 15),
  );

  group('SourceDetailScreen', () {
    testWidgets('renders source detail with mock source data', (tester) async {
      final sourceRepo = _FakeSourceRepo({'src1': mockSource});

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Physics Textbook'), findsOneWidget);
      expect(find.text('Completed'), findsOneWidget);
      expect(find.text('PDF'), findsOneWidget);
      expect(find.textContaining('summary of physics'), findsOneWidget);
    });

    testWidgets('mixed PDF shows the exact page without text (#359)', (tester) async {
      final source = mockSource.copyWith(
        extractionMeta: '{"pageCount":3,"pagesWithoutText":[2]}',
      );
      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': source}),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('No extracted text available\nPage 2 of 3'), findsOneWidget);
    });

    testWidgets('completed source with truncation warning shows the notice (#2742)', (tester) async {
      final truncatedSource = mockSource.copyWith(
        errorMessage:
            'Content truncated to 250000 characters (source exceeds token ceiling). Some material may be missing.',
      );
      final sourceRepo = _FakeSourceRepo({'src1': truncatedSource});

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      final notice = find.textContaining('Content truncated to 250000 characters');
      expect(notice, findsWidgets);
      await tester.ensureVisible(notice.first);
      await tester.pumpAndSettle();
      expect(notice.first, findsOneWidget);
    });

    testWidgets('shows loading state initially', (tester) async {
      final sourceRepo = _FakeSourceRepo({'src1': mockSource});

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('shows error state when source not found', (tester) async {
      final sourceRepo = _FakeSourceRepo({});

      await tester.pumpWidget(_buildWidget(
        sourceId: 'nonexistent',
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Source not found'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('shows error state when source repo throws', (tester) async {
      final sourceRepo = _FakeSourceRepo({'src1': mockSource});
      sourceRepo.setThrowOnGet(true);

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('question subtitle shows localized difficulty word', (tester) async {
      final sourceWithQuestions = Source(
        id: 'src1',
        title: 'Physics Textbook',
        type: SourceType.pdf,
        subjectId: 'sub1',
        studentId: 'stu1',
        processingStatus: 'completed',
        generatedQuestionIds: ['sq1'],
        createdAt: DateTime(2024, 1, 15),
      );
      final generatedQuestion = Question(
        id: 'sq1',
        text: 'What is Newton\'s first law?',
        type: QuestionType.typedAnswer,
        difficulty: 2,
        subjectId: 'sub1',
        topicId: '',
        createdAt: DateTime(2024, 1, 15),
        updatedAt: DateTime(2024, 1, 15),
      );

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': sourceWithQuestions}),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo([generatedQuestion]),
      ));
      await tester.pump(const Duration(seconds: 1));

      // difficultyText is null, so the 1–3 int must map to the localized word.
      expect(find.text('Text Answer • Medium'), findsOneWidget);
      expect(find.textContaining('Difficulty: 2'), findsNothing);
    });

    testWidgets('uses NavigatorObserver for back-navigation on delete', (tester) async {
      final navigatorObserver = TestNavigatorObserver();
      final sourceRepo = _FakeSourceRepo({'src1': mockSource});

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
        navigatorObserver: navigatorObserver,
      ));
      await tester.pump(const Duration(seconds: 1));

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      // Popup menu Delete (last Delete is the menu item, first is off-screen bottom button)
      await tester.tap(find.text('Delete').last);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      // Confirm dialog Delete button
      await tester.tap(find.widgetWithText(FilledButton, 'Delete').last);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(navigatorObserver.poppedRoutes, isNotEmpty);
    });

    testWidgets('updates topic chip when topic change save succeeds', (tester) async {
      final mechanics = Topic(
        id: 't1',
        subjectId: 'sub1',
        title: 'Mechanics',
        description: '',
        syllabusText: '',
      );
      final thermodynamics = Topic(
        id: 't2',
        subjectId: 'sub1',
        title: 'Thermodynamics',
        description: '',
        syllabusText: '',
      );
      final sourceWithTopic = Source(
        id: 'src1',
        title: 'Physics Textbook',
        type: SourceType.pdf,
        subjectId: 'sub1',
        studentId: 'stu1',
        processingStatus: 'completed',
        topicId: 't1',
        createdAt: DateTime(2024, 1, 15),
      );
      final sourceRepo = _FakeSourceRepo({'src1': sourceWithTopic});

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo([mechanics, thermodynamics]),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Mechanics'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.edit));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thermodynamics'));
      await tester.pumpAndSettle();

      expect(find.text('Thermodynamics'), findsOneWidget);
      expect(find.text('Mechanics'), findsNothing);
    });

    // #2484: an assigned topic must be clearable back to unclassified.
    testWidgets('clearing the topic via the picker persists empty topicId '
        'and shows the source as unclassified', (tester) async {
      final mechanics = Topic(
        id: 't1',
        subjectId: 'sub1',
        title: 'Mechanics',
        description: '',
        syllabusText: '',
      );
      final sourceWithTopic = Source(
        id: 'src1',
        title: 'Physics Textbook',
        type: SourceType.pdf,
        subjectId: 'sub1',
        studentId: 'stu1',
        processingStatus: 'completed',
        topicId: 't1',
        createdAt: DateTime(2024, 1, 15),
      );
      final sourceRepo = _FakeSourceRepo({'src1': sourceWithTopic});

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo([mechanics]),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Mechanics'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.edit));
      await tester.pumpAndSettle();
      await tester.tap(find.text('None'));
      await tester.pumpAndSettle();

      expect(find.text('Not yet classified'), findsOneWidget);
      expect(find.text('Mechanics'), findsNothing);
      final stored = await sourceRepo.get('src1');
      expect(stored.isSuccess, isTrue);
      expect(stored.data!.topicId, '');
    });

    testWidgets(
        'topic read failure keeps the source visible and offers inline retry (#2604)',
        (tester) async {
      final mechanics = Topic(
        id: 't1',
        subjectId: 'sub1',
        title: 'Mechanics',
        description: '',
        syllabusText: '',
      );
      final sourceWithTopic = mockSource.copyWith(topicId: 't1');
      final topicRepo = _FakeTopicRepo([mechanics])..failOnGetBySubject = true;

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': sourceWithTopic}),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: topicRepo,
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      // The loaded source is not hidden by the auxiliary topic read.
      expect(find.text('Physics Textbook'), findsOneWidget);
      expect(find.textContaining('summary of physics'), findsOneWidget);
      // The assigned topic id stays visible and the card reports the
      // failure inline with a retry.
      expect(find.text('t1'), findsOneWidget);
      expect(find.text('Failed to load topics'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      topicRepo.failOnGetBySubject = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Mechanics'), findsOneWidget);
      expect(find.text('Failed to load topics'), findsNothing);
    });

    // #945: the topic picker must scroll on a short screen instead of
    // overflowing as an unscrollable Column.
    testWidgets('topic picker sheet scrolls without overflow at 640dp and '
        'last topic is selectable', (tester) async {
      tester.view.physicalSize = const Size(400, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final topics = [
        for (var i = 1; i <= 30; i++)
          Topic(
            id: 't$i',
            subjectId: 'sub1',
            title: 'Topic $i',
            description: '',
            syllabusText: '',
          ),
      ];
      final sourceWithTopic = Source(
        id: 'src1',
        title: 'Physics Textbook',
        type: SourceType.pdf,
        subjectId: 'sub1',
        studentId: 'stu1',
        processingStatus: 'completed',
        topicId: 't1',
        createdAt: DateTime(2024, 1, 15),
      );
      final sourceRepo = _FakeSourceRepo({'src1': sourceWithTopic});

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(topics),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      final editButton = find.byIcon(Icons.edit);
      await tester.ensureVisible(editButton);
      await tester.pumpAndSettle();
      await tester.tap(editButton);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final sheetList = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(ListView),
      );
      expect(sheetList, findsOneWidget);
      expect(find.text('Topic 30'), findsNothing);

      await tester.drag(sheetList, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final lastTopic = find.text('Topic 30');
      expect(lastTopic, findsOneWidget);
      await tester.ensureVisible(lastTopic);
      await tester.tap(lastTopic);
      await tester.pumpAndSettle();

      expect(find.text('Topic 30'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('topic change save failure shows error snackbar and keeps original topic', (tester) async {
      final mechanics = Topic(
        id: 't1',
        subjectId: 'sub1',
        title: 'Mechanics',
        description: '',
        syllabusText: '',
      );
      final thermodynamics = Topic(
        id: 't2',
        subjectId: 'sub1',
        title: 'Thermodynamics',
        description: '',
        syllabusText: '',
      );
      final sourceWithTopic = Source(
        id: 'src1',
        title: 'Physics Textbook',
        type: SourceType.pdf,
        subjectId: 'sub1',
        studentId: 'stu1',
        processingStatus: 'completed',
        topicId: 't1',
        createdAt: DateTime(2024, 1, 15),
      );
      final sourceRepo = _FakeSourceRepo({'src1': sourceWithTopic});
      sourceRepo.setFailOnSave(true);

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo([mechanics, thermodynamics]),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Mechanics'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.edit));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thermodynamics'));
      await tester.pumpAndSettle();

      // Failure is surfaced, and the failed write is not applied to the UI.
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Thermodynamics'), findsNothing);
      expect(find.text('Mechanics'), findsOneWidget);
    });

    testWidgets('delete source then undo recreates it', (tester) async {
      final sourceRepo = _FakeSourceRepo({'src1': mockSource});
      await _pumpDetailOverHome(tester, sourceRepo: sourceRepo);

      expect(find.text('Physics Textbook'), findsOneWidget);

      await _deleteSourceViaMenu(tester);

      // The detail route popped, but the root home Scaffold keeps the
      // delete confirmation SnackBar (with its Undo action) visible.
      expect(find.text('Source deleted'), findsOneWidget);

      // Undo recreates the source in the repository.
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      final restored = await sourceRepo.get('src1');
      expect(restored.isSuccess, isTrue);
      expect(restored.data, isNotNull);
      expect(restored.data!.title, 'Physics Textbook');
    });

    // #1201: generated learning materials are deleted with their source and
    // restored together with it on Undo.
    testWidgets('delete source cascades to artifacts and Undo restores them',
        (tester) async {
      final sourceRepo = _FakeSourceRepo({'src1': mockSource});
      final artifacts = GeneratedArtifacts(flashcards: [
        Flashcard(
          id: 'fc1',
          sourceId: 'src1',
          topicId: 't1',
          subjectId: 'sub1',
          front: 'front',
          back: 'back',
          createdAt: DateTime(2024, 1, 1),
          updatedAt: DateTime(2024, 1, 1),
        ),
      ]);
      final artifactService = _FakeArtifactService(artifacts: artifacts);
      await _pumpDetailOverHome(
        tester,
        sourceRepo: sourceRepo,
        artifactService: artifactService,
      );

      await _deleteSourceViaMenu(tester);

      expect(artifactService.snapshotCalls, 1);
      expect(artifactService.deleteForSourceCalls, 1,
          reason: 'the generated artifacts must be deleted with the source');

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      expect(artifactService.restored, hasLength(1),
          reason: 'Undo must restore the artifacts it deleted');
      expect(artifactService.restored.single.flashcards.single.id, 'fc1');
    });

    testWidgets('undo shows error snackbar when recreate write fails',
        (tester) async {
      final sourceRepo = _FakeSourceRepo({'src1': mockSource});
      sourceRepo.createShouldFail = true;
      await _pumpDetailOverHome(tester, sourceRepo: sourceRepo);

      expect(find.text('Physics Textbook'), findsOneWidget);

      await _deleteSourceViaMenu(tester);

      expect(find.text('Source deleted'), findsOneWidget);

      // Undo: the recreate write fails, so the source stays deleted instead
      // of being silently reported as restored. Tapping the Undo action
      // closes the delete SnackBar, so the queued error SnackBar shows
      // immediately.
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      final restored = await sourceRepo.get('src1');
      expect(restored.data, isNull);
      expect(find.text('Something went wrong'), findsOneWidget);
    });
  });

  group('SourceDetailScreen - delete source with questions (#2606)', () {
    Source sourceWithQuestions() => Source(
          id: 'src1',
          title: 'Physics Textbook',
          type: SourceType.pdf,
          subjectId: 'sub1',
          studentId: 'stu1',
          processingStatus: 'completed',
          generatedQuestionIds: ['sq1', 'sq2'],
          createdAt: DateTime(2024, 1, 15),
        );

    Question question(String id) => Question(
          id: id,
          text: 'Question $id',
          type: QuestionType.typedAnswer,
          subjectId: 'sub1',
          topicId: '',
          createdAt: DateTime(2024, 1, 15),
          updatedAt: DateTime(2024, 1, 15),
        );

    testWidgets(
        'also-delete-questions deletes them and Undo restores source and questions',
        (tester) async {
      final sourceRepo = _FakeSourceRepo({'src1': sourceWithQuestions()});
      final questionRepo = _FakeQuestionRepo([question('sq1'), question('sq2')]);
      await _pumpDetailOverHome(
        tester,
        sourceRepo: sourceRepo,
        questionRepo: questionRepo,
      );

      await _deleteSourceViaMenu(tester, alsoDeleteQuestions: true);

      expect(find.text('Source deleted'), findsOneWidget);
      expect((await questionRepo.getAll()).data!, isEmpty);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      // Undo restores exactly what the dialog removed: the source AND both
      // of its questions.
      final restored = await sourceRepo.get('src1');
      expect(restored.data, isNotNull);
      expect((await questionRepo.getAll()).data!.map((q) => q.id),
          containsAll(['sq1', 'sq2']));
    });

    testWidgets('not opting in keeps the questions in the bank',
        (tester) async {
      final sourceRepo = _FakeSourceRepo({'src1': sourceWithQuestions()});
      final questionRepo = _FakeQuestionRepo([question('sq1'), question('sq2')]);
      await _pumpDetailOverHome(
        tester,
        sourceRepo: sourceRepo,
        questionRepo: questionRepo,
      );

      await _deleteSourceViaMenu(tester);

      expect(find.text('Source deleted'), findsOneWidget);
      expect((await questionRepo.getAll()).data!.map((q) => q.id),
          containsAll(['sq1', 'sq2']));
    });

    testWidgets('failed source delete keeps every question untouched',
        (tester) async {
      final sourceRepo = _FakeSourceRepo({'src1': sourceWithQuestions()});
      sourceRepo.setFailOnDelete(true);
      final questionRepo = _FakeQuestionRepo([question('sq1'), question('sq2')]);
      await _pumpDetailOverHome(
        tester,
        sourceRepo: sourceRepo,
        questionRepo: questionRepo,
      );

      await _deleteSourceViaMenu(tester, alsoDeleteQuestions: true);

      expect(find.text('Something went wrong'), findsOneWidget);
      expect((await questionRepo.getAll()).data!.map((q) => q.id),
          containsAll(['sq1', 'sq2']));
    });

    testWidgets('question delete failure is surfaced and only deleted '
        'questions are restorable', (tester) async {
      final sourceRepo = _FakeSourceRepo({'src1': sourceWithQuestions()});
      final questionRepo = _FakeQuestionRepo([question('sq1'), question('sq2')])
        ..failDeleteIds.add('sq2');
      await _pumpDetailOverHome(
        tester,
        sourceRepo: sourceRepo,
        questionRepo: questionRepo,
      );

      await _deleteSourceViaMenu(tester, alsoDeleteQuestions: true);

      // The failure is surfaced, not silent...
      expect(find.text('Something went wrong'), findsOneWidget);
      // ...sq1 was destroyed, sq2 was not.
      expect((await questionRepo.getAll()).data!.map((q) => q.id), ['sq2']);

      // After the warning's display time, the queued source-deleted message
      // (with its Undo action) appears.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      final restored = await sourceRepo.get('src1');
      expect(restored.data, isNotNull);
      expect((await questionRepo.getAll()).data!.map((q) => q.id),
          containsAll(['sq1', 'sq2']));
    });

    testWidgets('Undo drops unrestorable question ids from the restored source',
        (tester) async {
      final sourceRepo = _FakeSourceRepo({'src1': sourceWithQuestions()});
      final questionRepo = _FakeQuestionRepo([question('sq1'), question('sq2')])
        ..createShouldFail = true;
      await _pumpDetailOverHome(
        tester,
        sourceRepo: sourceRepo,
        questionRepo: questionRepo,
      );

      await _deleteSourceViaMenu(tester, alsoDeleteQuestions: true);
      expect(find.text('Source deleted'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      // The questions could not be recreated, so the restored source must
      // not keep referencing them.
      final restored = await sourceRepo.get('src1');
      expect(restored.data, isNotNull);
      expect(restored.data!.generatedQuestionIds, isEmpty);
      expect((await questionRepo.getAll()).data!, isEmpty);
    });
  });

  group('SourceDetailScreen - locale switch', () {
    testWidgets('source-not-found message follows locale switch',
        (tester) async {
      final harnessKey = GlobalKey<LocaleSwitchHarnessState>();
      await tester.pumpWidget(LocaleSwitchHarness(
        key: harnessKey,
        child: ProviderScope(
          child: SourceDetailScreen(
            sourceId: 'nonexistent',
            sourceRepo: _FakeSourceRepo({}),
            subjectRepo: _FakeSubjectRepo(),
            topicRepo: _FakeTopicRepo(),
            questionRepo: _FakeQuestionRepo(),
          ),
        ),
      ));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Source not found'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      harnessKey.currentState!.switchLocale(const Locale('es'));
      await tester.pumpAndSettle();

      expect(find.text('Fuente no encontrada'), findsOneWidget);
      expect(find.text('Source not found'), findsNothing);
    });

    testWidgets('unexpected-error message follows locale switch',
        (tester) async {
      final sourceRepo = _FakeSourceRepo({'src1': mockSource});
      sourceRepo.setThrowOnGet(true);
      final harnessKey = GlobalKey<LocaleSwitchHarnessState>();
      await tester.pumpWidget(LocaleSwitchHarness(
        key: harnessKey,
        child: ProviderScope(
          child: SourceDetailScreen(
            sourceId: 'src1',
            sourceRepo: sourceRepo,
            subjectRepo: _FakeSubjectRepo(),
            topicRepo: _FakeTopicRepo(),
            questionRepo: _FakeQuestionRepo(),
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Something went wrong'), findsOneWidget);

      harnessKey.currentState!.switchLocale(const Locale('es'));
      await tester.pumpAndSettle();

      expect(find.text('Algo salió mal'), findsOneWidget);
      expect(find.text('Something went wrong'), findsNothing);
    });
  });

  group('SourceDetailScreen - source content chunks', () {
    testWidgets('renders structured chunks with headings and page ranges',
        (tester) async {
      final chunksJson =
          '[{"chunkIndex":0,"pageStart":1,"pageEnd":3,"text":"Intro content","'
          'heading":"Introduction"},'
          '{"chunkIndex":1,"pageStart":4,"pageEnd":6,"text":"Algebra content",'
          '"heading":"Algebra"}]';
      final sourceWithChunks = Source(
        id: 'src1',
        title: 'Textbook',
        type: SourceType.pdf,
        subjectId: 'sub1',
        studentId: 'stu1',
        processingStatus: 'completed',
        chunks: chunksJson,
        extractedText: 'full text here',
        extractionMeta: '{"pageCount":6}',
      );

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': sourceWithChunks}),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      // Section header shows the chunk count.
      expect(find.text('Source Content (2)'), findsOneWidget);

      // Chunk headings appear as ExpansionTile titles.
      expect(find.text('Introduction'), findsOneWidget);
      expect(find.text('Algebra'), findsOneWidget);

      // Tapping a chunk expands it and reveals its text.
      await tester.ensureVisible(find.text('Introduction'));
      await tester.tap(find.text('Introduction'));
      await tester.pumpAndSettle();
      expect(find.text('Intro content'), findsOneWidget);
    });

    testWidgets('shows placeholder when source has no structured chunks',
        (tester) async {
      final sourceNoChunks = Source(
        id: 'src1',
        title: 'Textbook',
        type: SourceType.pdf,
        subjectId: 'sub1',
        studentId: 'stu1',
        processingStatus: 'completed',
        chunks: '',
        extractedText: 'some text',
      );

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': sourceNoChunks}),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Source Content (0)'), findsOneWidget);
      expect(find.text('No structured content available for this source'),
          findsOneWidget);
    });

    testWidgets('renders page range label for each chunk', (tester) async {
      final chunksJson =
          '[{"chunkIndex":0,"pageStart":1,"pageEnd":3,"text":"A","heading":"Section A"},'
          '{"chunkIndex":1,"pageStart":4,"pageEnd":6,"text":"B","heading":"Section B"}]';
      final sourceWithChunks = Source(
        id: 'src1',
        title: 'Textbook',
        type: SourceType.pdf,
        processingStatus: 'completed',
        chunks: chunksJson,
        extractedText: 'some text',
      );

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': sourceWithChunks}),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('pp. 1-3'), findsOneWidget);
      expect(find.text('pp. 4-6'), findsOneWidget);
    });

    testWidgets('renders chunk label when heading is null', (tester) async {
      final chunksJson =
          '[{"chunkIndex":0,"text":"Content without heading"}]';
      final sourceWithChunks = Source(
        id: 'src1',
        title: 'Textbook',
        type: SourceType.pdf,
        processingStatus: 'completed',
        chunks: chunksJson,
        extractedText: 'some text',
      );

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': sourceWithChunks}),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Chunk 1'), findsOneWidget);
    });

    testWidgets('gracefully handles malformed chunks JSON', (tester) async {
      final sourceCorruptChunks = Source(
        id: 'src1',
        title: 'Textbook',
        type: SourceType.pdf,
        processingStatus: 'completed',
        chunks: 'not valid json',
        extractedText: 'some text',
      );

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': sourceCorruptChunks}),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      // Malformed JSON should yield zero chunks, not a crash.
      expect(find.text('Source Content (0)'), findsOneWidget);
      expect(find.text('No structured content available for this source'),
          findsOneWidget);
    });

    testWidgets(
        'surfaces unreadable chunk entries instead of a silent empty list (#1964)',
        (tester) async {
      final sourceWithCorruptChunks = Source(
        id: 'src1',
        title: 'Textbook',
        type: SourceType.pdf,
        processingStatus: 'completed',
        // Second entry stores pageStart as a double, which fromJson rejects.
        chunks: '[{"chunkIndex":0,"text":"valid content"},'
            '{"chunkIndex":1,"pageStart":2.5,"text":"bad content"}]',
        extractedText: 'some text',
      );

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': sourceWithCorruptChunks}),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      // The valid chunk survives...
      expect(find.text('Source Content (1)'), findsOneWidget);
      expect(find.text('Chunk 1'), findsOneWidget);
      // ...and the corruption is stated with a way to re-parse the source.
      expect(find.text('1 stored chunk could not be read'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Reprocess'), findsOneWidget);
    });
  });

  group('SourceDetailScreen - figure rendering', () {
    testWidgets('renders figures section when source has figures', (tester) async {
      final figuresJson =
          '[{"pageNumber":1,"bytes":"iVBORw0KGgo=","caption":"Figure 1: Revenue chart","mimeType":"image/png","source":"pdf"}]';
      final sourceWithFigures = Source(
        id: 'src1',
        title: 'Physics Textbook',
        type: SourceType.pdf,
        subjectId: 'sub1',
        studentId: 'stu1',
        processingStatus: 'completed',
        figuresJson: figuresJson,
        extractedText: 'some text',
      );

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': sourceWithFigures}),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      // Section header shows the figure count.
      expect(find.text('Figures (1)'), findsOneWidget);
      // Caption is rendered.
      expect(find.text('Figure 1: Revenue chart'), findsOneWidget);
      // Page reference is rendered.
      expect(find.text('p. 1'), findsOneWidget);
      // The image is rendered (Image.memory produces a widget).
      expect(find.byType(Image), findsWidgets);
    });

    testWidgets('omits figures section when source has no figures', (tester) async {
      final sourceNoFigures = Source(
        id: 'src1',
        title: 'Textbook',
        type: SourceType.pdf,
        processingStatus: 'completed',
        extractedText: 'some text',
      );

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': sourceNoFigures}),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Figures (0)'), findsNothing);
    });

    testWidgets('uses figureLabel fallback when caption is empty', (tester) async {
      final figuresJson =
          '[{"pageNumber":2,"bytes":"iVBORw0KGgo=","caption":"","mimeType":"image/png","source":"pdf"}]';
      final sourceWithFigures = Source(
        id: 'src1',
        title: 'Textbook',
        type: SourceType.pdf,
        processingStatus: 'completed',
        figuresJson: figuresJson,
        extractedText: 'some text',
      );

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': sourceWithFigures}),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Figure 1'), findsOneWidget);
      expect(find.text('p. 2'), findsOneWidget);
    });

    testWidgets('renders multiple figures with correct page references', (tester) async {
      final figuresJson =
          '[{"pageNumber":1,"bytes":"iVBORw0KGgo=","caption":"Chart A","mimeType":"image/png","source":"pdf"},'
          '{"pageNumber":3,"bytes":"iVBORw0KGgo=","caption":"Chart B","mimeType":"image/jpeg","source":"docx"}]';
      final sourceWithFigures = Source(
        id: 'src1',
        title: 'Textbook',
        type: SourceType.pdf,
        processingStatus: 'completed',
        figuresJson: figuresJson,
        extractedText: 'some text',
      );

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': sourceWithFigures}),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Figures (2)'), findsOneWidget);
      expect(find.text('Chart A'), findsOneWidget);
      expect(find.text('Chart B'), findsOneWidget);
      expect(find.text('p. 1'), findsOneWidget);
      expect(find.text('p. 3'), findsOneWidget);
    });

    testWidgets('omits the page reference when the page is unknown (#2340)',
        (tester) async {
      // Office-document figures carry pageNumber 0 ("page unknown").
      final figuresJson =
          '[{"pageNumber":0,"bytes":"iVBORw0KGgo=","caption":"Office chart","mimeType":"image/png","source":"docx"}]';
      final sourceWithFigures = Source(
        id: 'src1',
        title: 'Word Document',
        type: SourceType.document,
        processingStatus: 'completed',
        figuresJson: figuresJson,
        extractedText: 'some text',
      );

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': sourceWithFigures}),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Office chart'), findsOneWidget);
      expect(find.text('p. 0'), findsNothing);
    });

    testWidgets(
        'typing in the search field does not re-parse figures (#2151)',
        (tester) async {
      // Parsing figures base64-decodes the image bytes; those bytes must be
      // the same instances before and after a keystroke, i.e. parsed once per
      // loaded source instead of once per build.
      final figuresJson =
          '[{"pageNumber":1,"bytes":"iVBORw0KGgo=","caption":"Chart A","mimeType":"image/png","source":"pdf"}]';
      final sourceWithFigures = Source(
        id: 'src1',
        title: 'Textbook',
        type: SourceType.pdf,
        processingStatus: 'completed',
        figuresJson: figuresJson,
        chunks: '[{"chunkIndex":0,"text":"Intro content"}]',
        extractedText: 'some text about motion',
      );

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': sourceWithFigures}),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      Uint8List figureBytes() {
        final image = tester
            .widgetList<Image>(find.byType(Image))
            .firstWhere((i) => i.image is MemoryImage);
        return (image.image as MemoryImage).bytes;
      }

      final before = figureBytes();
      await tester.ensureVisible(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'motion');
      await tester.pump();
      final after = figureBytes();

      expect(identical(before, after), isTrue,
          reason: 'figure bytes must be parsed once per load, not per build');
    });
  });

  group('SourceDetailScreen - search in text (#699)', () {
    Source searchableSource() {
      const chunksJson =
          '[{"chunkIndex":0,"text":"Intro content about motion","heading":"Introduction"},'
          '{"chunkIndex":1,"text":"Algebra content about equations","heading":"Algebra"}]';
      return Source(
        id: 'src1',
        title: 'Textbook',
        type: SourceType.pdf,
        subjectId: 'sub1',
        studentId: 'stu1',
        processingStatus: 'completed',
        chunks: chunksJson,
        extractedText: 'Newton motion and ALGEBRA basics',
      );
    }

    testWidgets('typing a matching term narrows chunks and highlights text',
        (tester) async {
      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': searchableSource()}),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Source Content (2)'), findsOneWidget);

      await tester.ensureVisible(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'algebra');
      await tester.pump();

      // Chunk cards are filtered to the matching chunk only.
      expect(find.text('Source Content (1)'), findsOneWidget);
      expect(find.text('Algebra'), findsOneWidget);
      expect(find.text('Introduction'), findsNothing);
      // The extracted-text pane highlights matches instead of plain text.
      expect(find.byType(RichText), findsWidgets);
      // #2470 moved the highlight path to Text.rich, so find.text matches its
      // plain-text projection; assert the match is a styled highlight span
      // rather than relying on the old bare-RichText absence.
      final highlightedSpans = <String>[];
      for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
        void collect(InlineSpan span) {
          if (span is TextSpan) {
            if (span.style?.backgroundColor != null && span.text != null) {
              highlightedSpans.add(span.text!);
            }
            span.children?.forEach(collect);
          }
        }

        collect(rich.text);
      }
      expect(highlightedSpans, contains('ALGEBRA'));
      expect(find.text('No matches found in this source'), findsNothing);
    });

    testWidgets('highlighting text whose lowercase expands does not throw (#2811)',
        (tester) async {
      final source = Source(
        id: 'src1',
        title: 'Textbook',
        type: SourceType.pdf,
        subjectId: 'sub1',
        studentId: 'stu1',
        processingStatus: 'completed',
        extractedText: '\u0130\u0130a',
      );
      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': source}),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      await tester.ensureVisible(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'a');
      await tester.pump();

      expect(tester.takeException(), isNull);
      // The matched 'a' is a highlighted span, not plain text.
      final highlightedTexts = <String>[];
      for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
        void collect(InlineSpan span) {
          if (span is TextSpan) {
            if (span.style?.backgroundColor != null && span.text != null) {
              highlightedTexts.add(span.text!);
            }
            span.children?.forEach(collect);
          }
        }

        collect(rich.text);
      }
      expect(highlightedTexts, contains('a'));
      // #2470: the highlight path is Text.rich now; find.text matches its
      // plain-text projection, so the span assertion above is the real check.
    });

    testWidgets('typing an absent term shows the no-match state',
        (tester) async {
      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': searchableSource()}),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      await tester.ensureVisible(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'zzzzabsent');
      await tester.pump();

      expect(find.text('Source Content (0)'), findsOneWidget);
      expect(find.text('Introduction'), findsNothing);
      expect(find.text('Algebra'), findsNothing);
      // No-match placeholder appears in both the extracted-text pane and
      // the (now empty) chunk list.
      expect(find.text('No matches found in this source'), findsWidgets);
    });

    testWidgets(
        'highlighted text keeps the theme colour and honours text scale (#2470)',
        (tester) async {
      // Large accessibility text scale: the search path used to build a bare
      // RichText, which defaults to TextScaler.noScaling and drops the
      // ambient DefaultTextStyle.
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': searchableSource()}),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      RichText extractedTextPane() => tester
          .widgetList<RichText>(find.byType(RichText))
          .firstWhere((rich) =>
              rich.text.toPlainText().contains('Newton motion'));

      // Non-search path: a plain Text widget.
      final plain = extractedTextPane();
      expect(plain.textScaler.scale(10), 20);
      final plainColor = plain.text.style?.color;
      expect(plainColor, isNotNull);

      await tester.ensureVisible(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'algebra');
      await tester.pump();

      // Search/highlight path: same effective style and scaler as the plain
      // path, instead of RichText defaults (no scaling, default black paint).
      final highlighted = extractedTextPane();
      expect(highlighted.textScaler.scale(10), 20);
      expect(highlighted.textScaler, isNot(TextScaler.noScaling));
      expect(highlighted.text.style?.color, plainColor);
      expect(tester.takeException(), isNull);
    });
  });

  group('SourceDetailScreen - reprocess feedback (#700)', () {
    Future<void> reprocessViaBottomButton(WidgetTester tester) async {
      final button = find.text('Reprocess');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue Anyway'));
      await tester.pumpAndSettle();
    }

    testWidgets('failure shows an error and reloads the failed status',
        (tester) async {
      final store = {'src1': mockSource};
      final sourceRepo = _FakeSourceRepo(store);
      final pipeline = _FakeReprocessPipeline(store)..shouldFail = true;

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
        pipeline: pipeline,
      ));
      await tester.pump(const Duration(seconds: 1));

      await reprocessViaBottomButton(tester);

      expect(pipeline.reprocessCalls, 1);
      expect(find.text('Something went wrong'), findsOneWidget);
      // _load() after the failure surfaces the persisted failed status.
      expect(find.text('LLM exploded'), findsOneWidget);
      expect(store['src1']!.statusEnum, ProcessingStatus.failed);
    });

    testWidgets('success still reloads and shows the new content',
        (tester) async {
      final store = {'src1': mockSource};
      final sourceRepo = _FakeSourceRepo(store);
      final pipeline = _FakeReprocessPipeline(store);

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
        pipeline: pipeline,
      ));
      await tester.pump(const Duration(seconds: 1));

      await reprocessViaBottomButton(tester);

      expect(pipeline.reprocessCalls, 1);
      expect(find.text('Reprocessed summary'), findsOneWidget);
      expect(find.text('Something went wrong'), findsNothing);
    });

    testWidgets('announces reprocess stage changes once via a live region (#3861)',
        (tester) async {
      final handle = tester.ensureSemantics();
      final store = {'src1': mockSource};
      final sourceRepo = _FakeSourceRepo(store);
      final pipeline = _FakeReprocessPipeline(store)
        ..stageEmissions = [
          (ProcessingStatus.summarizing, 'Summarizing source'),
          (ProcessingStatus.generatingQuestions, 'Generating questions'),
        ]
        ..stageGates = [Completer<void>(), Completer<void>()];

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
        pipeline: pipeline,
      ));
      await tester.pump(const Duration(seconds: 1));

      final button = find.text('Reprocess');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue Anyway'));
      // No pumpAndSettle: the run is gated on the fake pipeline, and the
      // loading spinner animates forever while it is pending.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      List<String> liveRegionLabels() {
        final labels = <String>[];
        void visit(SemanticsNode node) {
          if (node.getSemanticsData().flagsCollection.isLiveRegion) {
            labels.add(node.getSemanticsData().label);
          }
          node.visitChildren((child) {
            visit(child);
            return true;
          });
        }

        visit(tester
            .binding
            .renderViews
            .first
            .owner!
            .semanticsOwner!
            .rootSemanticsNode!);
        return labels;
      }

      expect(
          liveRegionLabels()
              .where((label) => label.contains('Summarizing source')),
          hasLength(1),
          reason: 'first stage announced exactly once');

      pipeline.stageGates[0].complete();
      await tester.pump();

      expect(
          liveRegionLabels()
              .where((label) => label.contains('Generating questions')),
          hasLength(1),
          reason: 'second stage announced exactly once');
      expect(
          liveRegionLabels()
              .where((label) => label.contains('Summarizing source')),
          isEmpty,
          reason: 'the previous stage must not stay announced');

      pipeline.stageGates[1].complete();
      await tester.pumpAndSettle();
      handle.dispose();
    });
  });

  group('SourceDetailScreen - reprocess regenerates questions (#1848)', () {
    testWidgets(
        'failed source with empty question bank: Retry passes '
        'generateQuestions true', (tester) async {
      final failedSource = Source(
        id: 'src1',
        title: 'Physics Textbook',
        type: SourceType.pdf,
        subjectId: 'sub1',
        studentId: 'stu1',
        processingStatus: 'failed',
        errorMessage: 'boom',
        summary: 'Original summary',
        extractedText: 'Newton laws',
        createdAt: DateTime(2024, 1, 15),
      );
      final store = {'src1': failedSource};
      final pipeline = _FakeReprocessPipeline(store);

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo(store),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
        pipeline: pipeline,
      ));
      await tester.pump(const Duration(seconds: 1));

      // Tap Retry on the failed-source banner, then confirm the dialog.
      await tester.ensureVisible(find.text('Retry'));
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue Anyway'));
      await tester.pumpAndSettle();

      expect(pipeline.reprocessCalls, 1);
      expect(pipeline.lastGenerateQuestions, isTrue);
      expect(pipeline.lastOldQuestionIds, isEmpty);
    });

    for (final keep in [false, true]) {
      testWidgets(
          'source with an existing bank keeps regeneration and old-ID '
          'semantics (keep: $keep)', (tester) async {
        final sourceWithQuestions = Source(
          id: 'src1',
          title: 'Physics Textbook',
          type: SourceType.pdf,
          subjectId: 'sub1',
          studentId: 'stu1',
          processingStatus: 'completed',
          generatedQuestionIds: ['sq1'],
          createdAt: DateTime(2024, 1, 15),
        );
        final generatedQuestion = Question(
          id: 'sq1',
          text: 'What is Newton\'s first law?',
          type: QuestionType.typedAnswer,
          difficulty: 2,
          subjectId: 'sub1',
          topicId: '',
          createdAt: DateTime(2024, 1, 15),
          updatedAt: DateTime(2024, 1, 15),
        );
        final store = {'src1': sourceWithQuestions};
        final pipeline = _FakeReprocessPipeline(store);

        await tester.pumpWidget(_buildWidget(
          sourceId: 'src1',
          sourceRepo: _FakeSourceRepo(store),
          subjectRepo: _FakeSubjectRepo(),
          topicRepo: _FakeTopicRepo(),
          questionRepo: _FakeQuestionRepo([generatedQuestion]),
          pipeline: pipeline,
        ));
        await tester.pump(const Duration(seconds: 1));

        final button = find.text('Reprocess');
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        if (keep) {
          await tester.tap(find.text('Keep old questions'));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('Continue Anyway'));
        await tester.pumpAndSettle();

        expect(pipeline.reprocessCalls, 1);
        expect(pipeline.lastGenerateQuestions, isTrue);
        expect(pipeline.lastOldQuestionIds, ['sq1']);
        expect(pipeline.lastKeepOldQuestions, keep);
      });
    }
  });

  group('SourceDetailScreen - delete failure (#701)', () {
    testWidgets(
        'delete failure shows an error snackbar and does not pop the screen',
        (tester) async {
      final navigatorObserver = TestNavigatorObserver();
      final sourceRepo = _FakeSourceRepo({'src1': mockSource});
      sourceRepo.setFailOnDelete(true);

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
        navigatorObserver: navigatorObserver,
      ));
      await tester.pump(const Duration(seconds: 1));

      await _deleteSourceViaMenu(tester);

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Physics Textbook'), findsOneWidget);
      // The popup menu and confirm dialog pop normally; the detail page
      // route itself must not.
      expect(
        navigatorObserver.poppedRoutes.whereType<MaterialPageRoute<dynamic>>(),
        isEmpty,
      );
      final stored = await sourceRepo.get('src1');
      expect(stored.data, isNotNull);
    });
  });

  group('SourceDetailScreen - load Result failures (#946)', () {
    testWidgets('source read Result.failure shows something-went-wrong, not not-found',
        (tester) async {
      final sourceRepo = _FakeSourceRepo({'src1': mockSource});
      sourceRepo.setFailOnGetResult(true);

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Source not found'), findsNothing);
      expect(find.text('Retry'), findsOneWidget);
    });

    // #2604: the topic list is auxiliary - a failed read is reported inline
    // in the topic card, never as a full-screen error over a loaded source.
    testWidgets('topics read Result.failure keeps the source and shows inline '
        'error with retry', (tester) async {
      final topicRepo = _FakeTopicRepo()..failOnGetBySubject = true;

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': mockSource}),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: topicRepo,
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Something went wrong'), findsNothing);
      expect(find.text('Source not found'), findsNothing);
      expect(find.text('Physics Textbook'), findsOneWidget);
      expect(find.textContaining('summary of physics'), findsOneWidget);
      expect(find.text('Failed to load topics'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('questions read Result.failure shows an error with retry',
        (tester) async {
      final sourceWithQuestions = Source(
        id: 'src1',
        title: 'Physics Textbook',
        type: SourceType.pdf,
        subjectId: 'sub1',
        studentId: 'stu1',
        processingStatus: 'completed',
        generatedQuestionIds: ['sq1'],
        createdAt: DateTime(2024, 1, 15),
      );
      final questionRepo = _FakeQuestionRepo()..failOnGetAll = true;

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': sourceWithQuestions}),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: questionRepo,
      ));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Source not found'), findsNothing);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets(
        'subject read Result.failure shows an error with retry instead of '
        'silently omitting the row (#1963)', (tester) async {
      final subjectRepo = _FakeSubjectRepo()..failOnGet = true;

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': mockSource}),
        subjectRepo: subjectRepo,
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Source not found'), findsNothing);
      expect(find.text('Retry'), findsOneWidget);
      // The rest of the source must not be shown as if the read succeeded.
      expect(find.text('Physics Textbook'), findsNothing);
    });

    testWidgets('subject read success still renders the source',
        (tester) async {
      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo({'src1': mockSource}),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
      ));
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Physics Textbook'), findsOneWidget);
      expect(find.text('Something went wrong'), findsNothing);
    });
  });

  group('SourceDetailScreen - classify now (#837, #1112)', () {
    final mechanics = Topic(
      id: 't1',
      subjectId: 'sub1',
      title: 'Mechanics',
      description: '',
      syllabusText: '',
    );

    Source unclassifiedSource() => Source(
          id: 'src1',
          title: 'Physics Textbook',
          type: SourceType.pdf,
          subjectId: 'sub1',
          studentId: 'stu1',
          processingStatus: 'completed',
          summary: 'Original summary',
          extractedText: 'Newton laws',
          createdAt: DateTime(2024, 1, 15),
        );

    Future<void> tapClassifyNow(WidgetTester tester) async {
      final button = find.text('Classify Now');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
    }

    testWidgets('failure shows an error and does not reload as if it succeeded',
        (tester) async {
      final store = {'src1': unclassifiedSource()};
      final pipeline = _FakeReprocessPipeline(store)..shouldFail = true;

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo(store),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo([mechanics]),
        questionRepo: _FakeQuestionRepo(),
        pipeline: pipeline,
      ));
      await tester.pump(const Duration(seconds: 1));

      await tapClassifyNow(tester);
      await tester.pumpAndSettle();

      expect(pipeline.reprocessCalls, 1);
      expect(find.text('Something went wrong'), findsOneWidget);
      // No reload on failure: the persisted failed status/message from the
      // pipeline must not replace the still-displayed original source.
      expect(find.text('LLM exploded'), findsNothing);
      expect(find.text('Reprocessed summary'), findsNothing);
      expect(find.text('Physics Textbook'), findsOneWidget);
    });

    testWidgets('success reloads and shows the reprocessed content',
        (tester) async {
      final store = {'src1': unclassifiedSource()};
      final pipeline = _FakeReprocessPipeline(store);

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo(store),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo([mechanics]),
        questionRepo: _FakeQuestionRepo(),
        pipeline: pipeline,
      ));
      await tester.pump(const Duration(seconds: 1));

      await tapClassifyNow(tester);
      await tester.pumpAndSettle();

      expect(pipeline.reprocessCalls, 1);
      expect(find.text('Reprocessed summary'), findsOneWidget);
      expect(find.text('Something went wrong'), findsNothing);
    });

    testWidgets('disposing mid-classify does not throw setState-after-dispose',
        (tester) async {
      final store = {'src1': unclassifiedSource()};
      final gate = Completer<Result<Source>>();
      final pipeline = _FakeReprocessPipeline(store)..gate = gate;

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo(store),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo([mechanics]),
        questionRepo: _FakeQuestionRepo(),
        pipeline: pipeline,
      ));
      await tester.pump(const Duration(seconds: 1));

      await tapClassifyNow(tester);
      expect(pipeline.reprocessCalls, 1);

      // Dispose the screen while classification is still pending.
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump();

      gate.complete(Result.success(
        unclassifiedSource().copyWith(summary: 'Reprocessed summary'),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(tester.takeException(), isNull);
    });
  });

  group('SourceDetailScreen - reprocess re-entrancy (#1111)', () {
    testWidgets('second reprocess and delete cannot start while reprocessing',
        (tester) async {
      final failedSource = Source(
        id: 'src1',
        title: 'Physics Textbook',
        type: SourceType.pdf,
        subjectId: 'sub1',
        studentId: 'stu1',
        processingStatus: 'failed',
        errorMessage: 'boom',
        summary: 'Original summary',
        extractedText: 'Newton laws',
        createdAt: DateTime(2024, 1, 15),
      );
      final store = {'src1': failedSource};
      final gate = Completer<Result<Source>>();
      final pipeline = _FakeReprocessPipeline(store)..gate = gate;

      await tester.pumpWidget(_buildWidget(
        sourceId: 'src1',
        sourceRepo: _FakeSourceRepo(store),
        subjectRepo: _FakeSubjectRepo(),
        topicRepo: _FakeTopicRepo(),
        questionRepo: _FakeQuestionRepo(),
        pipeline: pipeline,
      ));
      await tester.pump(const Duration(seconds: 1));

      // Start reprocess via the bottom button; pipeline stays pending.
      final button = find.text('Reprocess');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue Anyway'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(pipeline.reprocessCalls, 1);

      // AppBar refresh is disabled (and _reprocess is gated): no second
      // confirmation dialog, no second pipeline run.
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Continue Anyway'), findsNothing);
      expect(pipeline.reprocessCalls, 1);

      // Overflow menu is disabled while reprocessing: Delete cannot start.
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Delete'), findsNothing);
      expect(store.containsKey('src1'), isTrue);

      // Completing the pending run reloads exactly once.
      gate.complete(Result.success(
        failedSource.copyWith(
          processingStatus: 'completed',
          summary: 'Reprocessed summary',
        ),
      ));
      await tester.pumpAndSettle();

      expect(pipeline.reprocessCalls, 1);
      expect(find.text('Reprocessed summary'), findsOneWidget);
      expect(store.containsKey('src1'), isTrue);
    });

    testWidgets('delete cancels only this source\'s pipeline runs, never the global cancel',
        (tester) async {
      final store = {'src1': mockSource};
      final sourceRepo = _FakeSourceRepo(store);
      final pipeline = _FakeReprocessPipeline(store);

      await _pumpDetailOverHome(tester, sourceRepo: sourceRepo, pipeline: pipeline);

      await _deleteSourceViaMenu(tester);

      expect(pipeline.cancelForSourceCalls, ['src1']);
      expect(pipeline.cancelCalls, 0);
      expect(store.containsKey('src1'), isFalse);
    });
  });
}
