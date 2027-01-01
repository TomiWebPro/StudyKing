import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/ingestion/presentation/content_library_screen.dart';
import 'package:studyking/features/ingestion/providers/ingestion_providers.dart'
    show contentPipelineProvider, sourceArtifactServiceProvider;
import 'package:studyking/features/ingestion/services/content_pipeline.dart';
import 'package:studyking/features/ingestion/services/source_artifact_service.dart';
import 'package:studyking/features/flashcards/data/models/flashcard_model.dart';
import 'package:studyking/features/flashcards/data/repositories/concept_map_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/study_guide_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/questions/providers/question_providers.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../helpers/locale_switch_harness.dart';
import '../../../helpers/navigator_observer_helper.dart';

class _FakeSubjectRepo extends SubjectRepository {
  final List<Subject> _subjects;
  bool _failGetAllWithResult = false;

  _FakeSubjectRepo(this._subjects);

  void setFailureOnGetAll(bool shouldFail) => _failGetAllWithResult = shouldFail;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Subject>>> getAll() async {
    if (_failGetAllWithResult) return Result.failure('Hive read failed');
    return Result.success(_subjects);
  }

  @override
  Future<Result<Subject?>> get(String key) async =>
      Result.success(_subjects.where((s) => s.id == key).firstOrNull);
}

class _FakeSourceRepo extends SourceRepository {
  final List<Source> _sources;
  bool _shouldThrow = false;
  bool _failGetAllWithResult = false;
  bool deleteShouldFail = false;

  /// Number of [getAll] calls, so refresh tests can assert a reload ran.
  int getAllCalls = 0;

  _FakeSourceRepo(this._sources);

  void setThrowOnGetAll(bool shouldThrow) => _shouldThrow = shouldThrow;

  void setFailureOnGetAll(bool shouldFail) => _failGetAllWithResult = shouldFail;

  bool _createShouldFail = false;

  set createShouldFail(bool v) => _createShouldFail = v;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Source>>> getAll() async {
    getAllCalls++;
    if (_shouldThrow) throw Exception('Source repo failed');
    if (_failGetAllWithResult) return Result.failure('Hive read failed');
    return Result.success(List.from(_sources));
  }

  @override
  Future<Result<void>> delete(String key) async {
    if (deleteShouldFail) return Result.failure('Hive write failed');
    _sources.removeWhere((s) => s.id == key);
    return Result.success(null);
  }

  @override
  Future<Result<void>> create(Source source) async {
    if (_createShouldFail) return Result.failure('Hive write failed');
    _sources.add(source);
    return Result.success(null);
  }

  @override
  Future<Result<void>> save(String key, Source item) async => Result.success(null);

  @override
  Future<Result<Source?>> get(String key) async =>
      Result.success(_sources.where((s) => s.id == key).firstOrNull);
}

class _FakeQuestionRepo extends QuestionRepository {
  bool deleteShouldFail = false;
  final Map<String, Question> questions;

  /// Question ids whose [get] should report a repository failure.
  final Set<String> failGetFor = {};

  /// Question ids whose [create] should report a repository failure.
  final Set<String> failCreateFor = {};

  _FakeQuestionRepo([Map<String, Question>? seed])
      : questions = seed ?? <String, Question>{};

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<Question?>> get(String key) async {
    if (failGetFor.contains(key)) return Result.failure('Hive read failed');
    return Result.success(questions[key]);
  }

  @override
  Future<Result<void>> create(Question question) async {
    if (failCreateFor.contains(question.id)) {
      return Result.failure('Hive write failed');
    }
    questions[question.id] = question;
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    if (deleteShouldFail) return Result.failure('Hive write failed');
    questions.remove(key);
    return Result.success(null);
  }
}

class _FakeLlmService extends LlmService {
  _FakeLlmService()
      : super(
          config: LlmConfiguration(
            provider: LlmProvider.openRouter,
            apiKey: 'test',
          ),
        );
}

/// Pipeline fake simulating in-flight runs that persist their in-memory
/// source copy by id at the end of a stage unless that source's run was
/// cancelled. Used to prove the library's swipe-delete cancels only the
/// deleted source's run first (#2602, #484).
class _MidRunPipeline extends ContentPipeline {
  final _FakeSourceRepo repo;
  final Completer<void> finishRun = Completer<void>();
  final List<String> cancelledSourceIds = [];
  final List<String> savedSourceIds = [];
  int cancelCalls = 0;

  _MidRunPipeline(this.repo)
      : super(
          llmService: _FakeLlmService(),
          sourceRepository: repo,
          topicRepository: TopicRepository(),
          questionRepository: _FakeQuestionRepo(),
          transcriptionModelId: 'test-model',
          localeName: 'en',
        );

  @override
  void cancelForSource(String sourceId) {
    cancelCalls++;
    cancelledSourceIds.add(sourceId);
    super.cancelForSource(sourceId);
  }

  Future<void> runToNextStageSave(Source source) async {
    await finishRun.future;
    if (cancelledSourceIds.contains(source.id)) return;
    savedSourceIds.add(source.id);
    repo._sources.removeWhere((s) => s.id == source.id);
    repo._sources.add(source);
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

Question _question(String id) => Question(
      id: id,
      text: 'Question $id',
      type: QuestionType.typedAnswer,
      subjectId: 'sub1',
      topicId: 'topic1',
      createdAt: DateTime(2024, 1, 15),
      updatedAt: DateTime(2024, 1, 15),
    );

Widget _buildWidget({
  SourceRepository? sourceRepo,
  QuestionRepository? questionRepo,
  SubjectRepository? subjectRepo,
  SourceArtifactService? artifactService,
  TestNavigatorObserver? navigatorObserver,
  WidgetBuilder? sourceDetailBuilder,
  WidgetBuilder? uploadBuilder,
  ContentPipeline? pipeline,
  String? preselectedSubjectId,
  Locale locale = const Locale('en'),
  double textScale = 1,
}) {
  final effectiveQuestionRepo = questionRepo ?? _FakeQuestionRepo();
  return ProviderScope(
    overrides: [
      if (sourceRepo != null) sourceRepositoryProvider.overrideWithValue(sourceRepo),
      questionRepositoryProvider.overrideWithValue(effectiveQuestionRepo),
      if (subjectRepo != null) subjectRepositoryProvider.overrideWithValue(subjectRepo),
      if (pipeline != null) contentPipelineProvider.overrideWithValue(pipeline),
      sourceArtifactServiceProvider
          .overrideWithValue(artifactService ?? _FakeArtifactService()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: textScale,
        maxScaleFactor: textScale,
        child: child!,
      ),
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      home: ContentLibraryScreen(preselectedSubjectId: preselectedSubjectId),
      onGenerateRoute: (settings) {
        if (settings.name == AppRoutes.sourceDetail) {
          return MaterialPageRoute(
            settings: settings,
            builder: sourceDetailBuilder ??
                (_) => const Scaffold(body: Text('Source Detail')),
          );
        }
        if (settings.name == AppRoutes.upload) {
          return MaterialPageRoute(
            settings: settings,
            builder:
                uploadBuilder ?? (_) => const Scaffold(body: Text('Upload')),
          );
        }
        return null;
      },
    ),
  );
}

void main() {
  final mockSources = [
    Source(
      id: 'src1',
      title: 'Physics Textbook',
      type: SourceType.pdf,
      subjectId: 'sub1',
      studentId: 'stu1',
      processingStatus: 'completed',
      createdAt: DateTime(2024, 1, 15),
    ),
    Source(
      id: 'src2',
      title: 'Chemistry Notes',
      type: SourceType.document,
      subjectId: 'sub2',
      studentId: 'stu1',
      processingStatus: 'pending',
      createdAt: DateTime(2024, 2, 20),
    ),
  ];

  final subjects = [
    Subject(id: 'sub1', name: 'Physics', color: 'blue', topicIds: []),
    Subject(id: 'sub2', name: 'Chemistry', color: 'green', topicIds: []),
  ];

  group('ContentLibraryScreen', () {
    testWidgets('renders content library list with mock source data', (tester) async {
      final sourceRepo = _FakeSourceRepo(mockSources);
      final subjectRepo = _FakeSubjectRepo(subjects);

      await tester.pumpWidget(_buildWidget(
        sourceRepo: sourceRepo,
        subjectRepo: subjectRepo,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Content Library'), findsOneWidget);
      expect(find.text('Physics Textbook'), findsOneWidget);
      expect(find.text('Chemistry Notes'), findsOneWidget);
      expect(find.text('Physics'), findsOneWidget);
      expect(find.text('Chemistry'), findsOneWidget);
    });

    for (final locale in const [Locale('en'), Locale('es')]) {
      testWidgets('source status wraps at 2x text on a 320 dp phone, $locale '
          '(#4202)', (tester) async {
        tester.view.physicalSize = const Size(320, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final l10n = await AppLocalizations.delegate.load(locale);
        await tester.pumpWidget(_buildWidget(
          sourceRepo: _FakeSourceRepo([
            for (final status in [
              ProcessingStatus.generatingFlashcards,
              ProcessingStatus.failed,
            ])
              Source(
                id: status.name,
                title: 'Notes',
                type: SourceType.pdf,
                subjectId: 'sub1',
                studentId: 'stu1',
                processingStatus: status.name,
              ),
          ]),
          subjectRepo: _FakeSubjectRepo(subjects),
          locale: locale,
          textScale: 2,
        ));
        await tester.pumpAndSettle();

        expect(find.text(l10n.generatingFlashcards), findsOneWidget);
        expect(find.byTooltip(l10n.reprocess).hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('upload date sort orders by createdAt, not id (#1395)', (tester) async {
      // Id order ('src_z' < 'src_a') is the opposite of the createdAt
      // order, so an id-based sort would put the older upload first.
      final sources = [
        Source(
          id: 'src_z',
          title: 'Older Upload',
          type: SourceType.pdf,
          subjectId: 'sub1',
          studentId: 'stu1',
          processingStatus: 'completed',
          createdAt: DateTime(2024, 1, 15),
        ),
        Source(
          id: 'src_a',
          title: 'Newer Upload',
          type: SourceType.pdf,
          subjectId: 'sub1',
          studentId: 'stu1',
          processingStatus: 'completed',
          createdAt: DateTime(2024, 6, 20),
        ),
      ];
      final sourceRepo = _FakeSourceRepo(sources);
      final subjectRepo = _FakeSubjectRepo(subjects);

      await tester.pumpWidget(_buildWidget(
        sourceRepo: sourceRepo,
        subjectRepo: subjectRepo,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      // Default sort is Upload date descending: the newest source must be
      // on top even though its id sorts before the older one's.
      final newerY = tester.getTopLeft(find.text('Newer Upload')).dy;
      final olderY = tester.getTopLeft(find.text('Older Upload')).dy;
      expect(newerY, lessThan(olderY));
    });

    testWidgets('renders empty state when no sources exist', (tester) async {
      final sourceRepo = _FakeSourceRepo([]);
      final subjectRepo = _FakeSubjectRepo([]);

      await tester.pumpWidget(_buildWidget(
        sourceRepo: sourceRepo,
        subjectRepo: subjectRepo,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('No sources available'), findsOneWidget);
      expect(find.byIcon(Icons.folder_open), findsOneWidget);
      expect(find.text('Upload Materials'), findsOneWidget);
    });

    testWidgets('renders error state when source repo throws', (tester) async {
      final sourceRepo = _FakeSourceRepo([]);
      sourceRepo.setThrowOnGetAll(true);
      final subjectRepo = _FakeSubjectRepo(subjects);

      await tester.pumpWidget(_buildWidget(
        sourceRepo: sourceRepo,
        subjectRepo: subjectRepo,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('renders error state when source repo returns Result.failure', (tester) async {
      final sourceRepo = _FakeSourceRepo([]);
      sourceRepo.setFailureOnGetAll(true);
      final subjectRepo = _FakeSubjectRepo(subjects);

      await tester.pumpWidget(_buildWidget(
        sourceRepo: sourceRepo,
        subjectRepo: subjectRepo,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      // A Result.failure load must not masquerade as the empty state.
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('No sources available'), findsNothing);
    });

    testWidgets('subjects Result.failure is best-effort and sources still render', (tester) async {
      final subjectRepo = _FakeSubjectRepo(subjects);
      subjectRepo.setFailureOnGetAll(true);

      await tester.pumpWidget(_buildWidget(
        sourceRepo: _FakeSourceRepo(List.of(mockSources)),
        subjectRepo: subjectRepo,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Physics Textbook'), findsOneWidget);
      expect(find.text('Chemistry Notes'), findsOneWidget);
      expect(find.text('Something went wrong'), findsNothing);
    });

    testWidgets('uses NavigatorObserver to verify navigation on source tap', (tester) async {
      final navigatorObserver = TestNavigatorObserver();
      final sourceRepo = _FakeSourceRepo(mockSources);
      final subjectRepo = _FakeSubjectRepo(subjects);

      await tester.pumpWidget(_buildWidget(
        sourceRepo: sourceRepo,
        subjectRepo: subjectRepo,
        navigatorObserver: navigatorObserver,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      await tester.tap(find.text('Physics Textbook'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(navigatorObserver.pushedRoutes, isNotEmpty);
      final hasDetail = navigatorObserver.pushedRoutes.any((r) => r.settings.name == AppRoutes.sourceDetail);
      expect(hasDetail, isTrue);
    });

    testWidgets('delete source then undo restores it to the list', (tester) async {
      await tester.pumpWidget(_buildWidget(
        sourceRepo: _FakeSourceRepo(List.of(mockSources)),
        subjectRepo: _FakeSubjectRepo(subjects),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Physics Textbook'), findsOneWidget);

      // Swipe the first source tile (src1) to trigger delete.
      await tester.drag(find.byKey(const ValueKey('src1')), const Offset(-500, 0));
      await tester.pumpAndSettle();

      // Exactly one confirmation dialog for the swipe.
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Physics Textbook'), findsNothing);
      expect(find.text('Source deleted'), findsOneWidget);

      // Undo recreates the source and adds it back to the list.
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      expect(find.text('Physics Textbook'), findsOneWidget);
    });

    testWidgets(
        'swipe delete cancels only the deleted source\'s pipeline run',
        (tester) async {
      final sourceRepo = _FakeSourceRepo(List.of(mockSources));
      final pipeline = _MidRunPipeline(sourceRepo);
      // Two runs in flight: one owns the source being deleted, the other
      // processes an unrelated source and must not be aborted (#484).
      final deletedRun = pipeline.runToNextStageSave(mockSources[0]);
      final unrelatedRun = pipeline.runToNextStageSave(mockSources[1]);

      await tester.pumpWidget(_buildWidget(
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(subjects),
        pipeline: pipeline,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      await tester.drag(find.byKey(const ValueKey('src1')), const Offset(-500, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(pipeline.cancelCalls, 1);
      expect(pipeline.cancelledSourceIds, ['src1']);
      expect(sourceRepo._sources.where((s) => s.id == 'src1'), isEmpty);

      // The deleted source's stage save must not resurrect it, while the
      // unrelated run for src2 still completes its save.
      pipeline.finishRun.complete();
      await deletedRun;
      await unrelatedRun;
      expect(sourceRepo._sources.where((s) => s.id == 'src1'), isEmpty);
      expect(pipeline.savedSourceIds, isNot(contains('src1')));
      expect(pipeline.savedSourceIds, contains('src2'));
    });

    // #1201: deleting a source must also delete the flashcards/guides/maps
    // generated from it, and Undo must put them back with the source.
    testWidgets(
        'deleting a source cascades to generated artifacts and Undo restores them',
        (tester) async {
      final artifacts = GeneratedArtifacts(flashcards: [
        Flashcard(
          id: 'fc1',
          sourceId: 'src1',
          topicId: 'topic1',
          subjectId: 'sub1',
          front: 'front',
          back: 'back',
          createdAt: DateTime(2024, 1, 1),
          updatedAt: DateTime(2024, 1, 1),
        ),
      ]);
      final artifactService = _FakeArtifactService(artifacts: artifacts);
      await tester.pumpWidget(_buildWidget(
        sourceRepo: _FakeSourceRepo(List.of(mockSources)),
        subjectRepo: _FakeSubjectRepo(subjects),
        artifactService: artifactService,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      await tester.drag(find.byKey(const ValueKey('src1')), const Offset(-500, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(artifactService.snapshotCalls, 1);
      expect(artifactService.deleteForSourceCalls, 1,
          reason: 'the generated artifacts must be deleted with the source');

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      expect(artifactService.restored, hasLength(1),
          reason: 'Undo must restore the artifacts it deleted');
      expect(artifactService.restored.single.flashcards.single.id, 'fc1');
    });

    testWidgets('undo does not clobber a source re-created after the delete',
        (tester) async {
      final sourceRepo = _FakeSourceRepo(List.of(mockSources));
      await tester.pumpWidget(_buildWidget(
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(subjects),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      await tester.drag(find.byKey(const ValueKey('src1')), const Offset(-500, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();

      // Another writer (e.g. a pipeline stage) re-created the record.
      await sourceRepo.create(
        mockSources.first.copyWith(title: 'Resurrected Textbook'),
      );

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      final live = sourceRepo._sources.where((s) => s.id == 'src1').toList();
      expect(live, hasLength(1));
      expect(live.single.title, 'Resurrected Textbook');
      expect(find.text('Undo skipped: this source already exists again.'),
          findsOneWidget);
    });

    testWidgets('undo does not restore source when recreate write fails', (tester) async {
      final sourceRepo = _FakeSourceRepo(List.of(mockSources));
      await tester.pumpWidget(_buildWidget(
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(subjects),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      await tester.drag(find.byKey(const ValueKey('src1')), const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Physics Textbook'), findsNothing);

      // Simulate a failed Hive write for the recreate.
      sourceRepo.createShouldFail = true;
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      // Failed recreate: the source stays deleted and an error is shown.
      expect(find.text('Physics Textbook'), findsNothing);
      expect(find.text('Something went wrong'), findsOneWidget);
    });

    testWidgets('delete source with also-delete-questions warns when question delete fails', (tester) async {
      final sourceWithQuestions = Source(
        id: 'src1',
        title: 'Physics Textbook',
        type: SourceType.pdf,
        subjectId: 'sub1',
        studentId: 'stu1',
        processingStatus: 'completed',
        createdAt: DateTime(2024, 1, 15),
        generatedQuestionIds: ['q1', 'q2'],
      );
      // Seed the referenced questions: the delete flow snapshots them
      // before deleting, so they must exist for the delete (and its
      // failure warning) to occur.
      final questionRepo = _FakeQuestionRepo({
        'q1': _question('q1'),
        'q2': _question('q2'),
      });
      await tester.pumpWidget(_buildWidget(
        sourceRepo: _FakeSourceRepo([sourceWithQuestions]),
        subjectRepo: _FakeSubjectRepo(subjects),
        questionRepo: questionRepo,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Physics Textbook'), findsOneWidget);

      // Swipe the source tile (src1) to trigger delete.
      await tester.drag(find.byKey(const ValueKey('src1')), const Offset(-500, 0));
      await tester.pumpAndSettle();
      // The single confirmation dialog carries the questions checkbox.
      expect(find.byType(AlertDialog), findsOneWidget);

      // Enable "also delete questions" in the delete dialog.
      await tester.tap(
        find.widgetWithText(CheckboxListTile, 'Also delete questions generated from this source'),
      );
      await tester.pumpAndSettle();

      // Simulate a failing questions box.
      questionRepo.deleteShouldFail = true;
      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();

      // The question-delete failures are surfaced, not silent.
      expect(find.text('Something went wrong'), findsOneWidget);
      // The source delete still proceeds.
      expect(find.text('Physics Textbook'), findsNothing);
      // After the warning's display time, the queued source-deleted message appears.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Source deleted'), findsOneWidget);
    });

    testWidgets('undo after also-delete-questions restores source and its questions',
        (tester) async {
      final sourceWithQuestions = Source(
        id: 'src1',
        title: 'Physics Textbook',
        type: SourceType.pdf,
        subjectId: 'sub1',
        studentId: 'stu1',
        processingStatus: 'completed',
        createdAt: DateTime(2024, 1, 15),
        generatedQuestionIds: ['q1', 'q2'],
      );
      final questionRepo = _FakeQuestionRepo({
        'q1': _question('q1'),
        'q2': _question('q2'),
      });
      await tester.pumpWidget(_buildWidget(
        sourceRepo: _FakeSourceRepo([sourceWithQuestions]),
        subjectRepo: _FakeSubjectRepo(subjects),
        questionRepo: questionRepo,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      await tester.drag(find.byKey(const ValueKey('src1')), const Offset(-500, 0));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckboxListTile, 'Also delete questions generated from this source'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Physics Textbook'), findsNothing);
      expect(questionRepo.questions, isEmpty);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      // Undo restores the source AND the questions it references.
      expect(find.text('Physics Textbook'), findsOneWidget);
      expect(questionRepo.questions.keys, containsAll(['q1', 'q2']));
    });

    testWidgets('failed source delete keeps questions when also-delete-questions checked',
        (tester) async {
      final sourceWithQuestions = Source(
        id: 'src1',
        title: 'Physics Textbook',
        type: SourceType.pdf,
        subjectId: 'sub1',
        studentId: 'stu1',
        processingStatus: 'completed',
        createdAt: DateTime(2024, 1, 15),
        generatedQuestionIds: ['q1', 'q2'],
      );
      final sourceRepo = _FakeSourceRepo([sourceWithQuestions]);
      sourceRepo.deleteShouldFail = true;
      final questionRepo = _FakeQuestionRepo({
        'q1': _question('q1'),
        'q2': _question('q2'),
      });
      await tester.pumpWidget(_buildWidget(
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(subjects),
        questionRepo: questionRepo,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      await tester.drag(find.byKey(const ValueKey('src1')), const Offset(-500, 0));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckboxListTile, 'Also delete questions generated from this source'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();

      // The source row stays and its questions were never destroyed.
      expect(find.text('Physics Textbook'), findsOneWidget);
      expect(questionRepo.questions.keys, containsAll(['q1', 'q2']));
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('cancelling the single swipe confirmation keeps the row', (tester) async {
      await tester.pumpWidget(_buildWidget(
        sourceRepo: _FakeSourceRepo(List.of(mockSources)),
        subjectRepo: _FakeSubjectRepo(subjects),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      await tester.drag(find.byKey(const ValueKey('src1')), const Offset(-500, 0));
      await tester.pumpAndSettle();

      // One swipe shows exactly one confirmation.
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Physics Textbook'), findsOneWidget);
      expect(find.text('Source deleted'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('failed source delete shows error and keeps the row', (tester) async {
      final sourceRepo = _FakeSourceRepo(List.of(mockSources));
      await tester.pumpWidget(_buildWidget(
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(subjects),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      // Simulate a failing sources box.
      sourceRepo.deleteShouldFail = true;
      await tester.drag(find.byKey(const ValueKey('src1')), const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();

      // The failure is surfaced and the row stays (no dismissed-Dismissible
      // assertion surfaced as an exception).
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Physics Textbook'), findsOneWidget);
      expect(find.text('Source deleted'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  // #3904: deleting a source must not require the swipe gesture - the row
  // carries an explicit, focusable delete button that reuses the same
  // confirmation/delete flow, while the swipe stays available as a shortcut.
  group('ContentLibraryScreen delete affordance (#3904)', () {
    Future<void> pumpLibrary(WidgetTester tester, {_FakeSourceRepo? sourceRepo}) async {
      await tester.pumpWidget(_buildWidget(
        sourceRepo: sourceRepo ?? _FakeSourceRepo(List.of(mockSources)),
        subjectRepo: _FakeSubjectRepo(subjects),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
    }

    Finder deleteButtonFor(String sourceId) => find.descendant(
          of: find.byKey(ValueKey(sourceId)),
          matching: find.widgetWithIcon(IconButton, Icons.delete_outline),
        );

    testWidgets('row exposes a focusable delete button and keeps the swipe', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpLibrary(tester);

      expect(find.byType(Dismissible), findsNWidgets(mockSources.length));
      expect(
        find.widgetWithIcon(IconButton, Icons.delete_outline),
        findsNWidgets(mockSources.length),
      );
      expect(
        tester.getSemantics(deleteButtonFor('src1')),
        isSemantics(
          tooltip: 'Delete Source',
          isButton: true,
          isFocusable: true,
          hasTapAction: true,
        ),
      );

      await tester.tap(deleteButtonFor('src1'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Physics Textbook'), findsOneWidget);
      expect(find.text('Source deleted'), findsNothing);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });

    testWidgets('delete button confirms and removes the row', (tester) async {
      final sourceRepo = _FakeSourceRepo(List.of(mockSources));
      await pumpLibrary(tester, sourceRepo: sourceRepo);

      await tester.tap(deleteButtonFor('src1'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Physics Textbook'), findsNothing);
      expect(find.text('Chemistry Notes'), findsOneWidget);
      expect(find.text('Source deleted'), findsOneWidget);
      expect(sourceRepo._sources.any((s) => s.id == 'src1'), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('delete button is keyboard focusable and activatable', (tester) async {
      await pumpLibrary(tester);

      final focusNode = Focus.of(tester.element(
        find.descendant(
          of: deleteButtonFor('src1'),
          matching: find.byIcon(Icons.delete_outline),
        ),
      ));
      focusNode.requestFocus();
      await tester.pump();
      expect(focusNode.hasFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  // #945: filter sheets must scroll on a short (640 dp) screen instead of
  // overflowing as unscrollable Columns capped at 9/16 of the height.
  group('ContentLibraryScreen filter sheets (#945)', () {
    Future<void> pumpAt640Height(WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(_buildWidget(
        sourceRepo: _FakeSourceRepo(List.of(mockSources)),
        subjectRepo: _FakeSubjectRepo(subjects),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('type filter sheet scrolls without overflow at 640dp and '
        'last type is tappable', (tester) async {
      await pumpAt640Height(tester);

      await tester.ensureVisible(find.text('All types').first);
      await tester.tap(find.text('All types').first);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final sheetList = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(ListView),
      );
      expect(sheetList, findsOneWidget);

      // The 10th type (Document) starts below the fold (ListView's cache
      // extent may already build it off-screen, so assert geometry, not
      // presence); scrolling the sheet must bring it into reach.
      final documentBefore =
          find.widgetWithText(CheckboxListTile, 'Document');
      expect(documentBefore, findsOneWidget);
      expect(
        tester.getCenter(documentBefore).dy,
        greaterThan(tester.getCenter(find.byType(BottomSheet)).dy),
      );
      await tester.drag(sheetList, const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final lastType = find.widgetWithText(CheckboxListTile, 'Document');
      expect(lastType, findsOneWidget);
      await tester.ensureVisible(lastType);
      await tester.tap(lastType);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('subject filter sheet scrolls without overflow at 640dp',
        (tester) async {
      tester.view.physicalSize = const Size(400, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final manySubjects = [
        for (var i = 1; i <= 30; i++)
          Subject(id: 'sub$i', name: 'Subject $i', color: 'blue', topicIds: []),
      ];
      await tester.pumpWidget(_buildWidget(
        sourceRepo: _FakeSourceRepo(List.of(mockSources)),
        subjectRepo: _FakeSubjectRepo(manySubjects),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      await tester.ensureVisible(find.text('All subjects').first);
      await tester.tap(find.text('All subjects').first);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final sheetList = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(ListView),
      );
      expect(sheetList, findsOneWidget);
      expect(find.text('Subject 30'), findsNothing);

      await tester.drag(sheetList, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Subject 30'), findsOneWidget);
    });

    testWidgets('status filter sheet opens without overflow at 640dp',
        (tester) async {
      await pumpAt640Height(tester);

      await tester.ensureVisible(find.text('All statuses').first);
      await tester.tap(find.text('All statuses').first);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(ListView),
        ),
        findsOneWidget,
      );
      expect(find.widgetWithText(CheckboxListTile, 'Failed'), findsOneWidget);
    });
  });

  // #2339: returning from a pushed screen must reload, not show stale rows.
  group('ContentLibraryScreen reload on return (#2339)', () {
    testWidgets('delete in source detail then pop refreshes library',
        (tester) async {
      final navigatorObserver = TestNavigatorObserver();
      final sourceRepo = _FakeSourceRepo(List.of(mockSources));
      await tester.pumpWidget(_buildWidget(
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(subjects),
        navigatorObserver: navigatorObserver,
        sourceDetailBuilder: (ctx) => Scaffold(
          body: ElevatedButton(
            onPressed: () async {
              await sourceRepo.delete('src1');
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('DeleteAndBack'),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Physics Textbook'), findsOneWidget);

      await tester.tap(find.text('Physics Textbook'));
      await tester.pumpAndSettle();
      expect(find.text('DeleteAndBack'), findsOneWidget);

      await tester.tap(find.text('DeleteAndBack'));
      await tester.pumpAndSettle();

      expect(
        navigatorObserver.poppedRoutes.any(
          (r) => r.settings.name == AppRoutes.sourceDetail,
        ),
        isTrue,
      );
      expect(find.text('Physics Textbook'), findsNothing);
      expect(find.text('Chemistry Notes'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('upload then pop refreshes empty library', (tester) async {
      final sourceRepo = _FakeSourceRepo([]);
      final uploaded = Source(
        id: 'src-new',
        title: 'Uploaded Notes',
        type: SourceType.document,
        subjectId: 'sub1',
        studentId: 'stu1',
        processingStatus: 'completed',
        createdAt: DateTime(2024, 3, 1),
      );
      await tester.pumpWidget(_buildWidget(
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(subjects),
        uploadBuilder: (ctx) => Scaffold(
          body: ElevatedButton(
            onPressed: () async {
              await sourceRepo.create(uploaded);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('UploadAndBack'),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('No sources available'), findsOneWidget);

      await tester.tap(find.text('Upload Materials'));
      await tester.pumpAndSettle();
      expect(find.text('UploadAndBack'), findsOneWidget);

      await tester.tap(find.text('UploadAndBack'));
      await tester.pumpAndSettle();

      expect(find.text('No sources available'), findsNothing);
      expect(find.text('Uploaded Notes'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('failed reload on return surfaces error, not empty state',
        (tester) async {
      final sourceRepo = _FakeSourceRepo(List.of(mockSources));
      await tester.pumpWidget(_buildWidget(
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(subjects),
        sourceDetailBuilder: (ctx) => Scaffold(
          body: ElevatedButton(
            onPressed: () {
              sourceRepo.setFailureOnGetAll(true);
              Navigator.pop(ctx);
            },
            child: const Text('FailAndBack'),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Physics Textbook'), findsOneWidget);

      await tester.tap(find.text('Physics Textbook'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('FailAndBack'));
      await tester.pumpAndSettle();

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('No sources available'), findsNothing);
      expect(find.text('Physics Textbook'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('ContentLibraryScreen browsing fixes', () {
    Future<void> pumpLibrary(
      WidgetTester tester, {
      required _FakeSourceRepo sourceRepo,
      required _FakeSubjectRepo subjectRepo,
      _FakeQuestionRepo? questionRepo,
      String? preselectedSubjectId,
    }) async {
      await tester.pumpWidget(_buildWidget(
        sourceRepo: sourceRepo,
        subjectRepo: subjectRepo,
        questionRepo: questionRepo,
        preselectedSubjectId: preselectedSubjectId,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets(
        '#1957 preselected subject is reflected in the chip and can be replaced or cleared',
        (tester) async {
      await pumpLibrary(
        tester,
        sourceRepo: _FakeSourceRepo(List.of(mockSources)),
        subjectRepo: _FakeSubjectRepo(subjects),
        preselectedSubjectId: 'sub1',
      );

      // The chip shows the applied subject instead of "All subjects".
      final subjectChip = find.byType(InputChip).first;
      expect(
        find.descendant(of: subjectChip, matching: find.text('Physics')),
        findsOneWidget,
      );
      expect(find.text('All subjects'), findsNothing);
      expect(find.text('Physics Textbook'), findsOneWidget);
      expect(find.text('Chemistry Notes'), findsNothing);

      // Picking another subject replaces the constraint instead of
      // intersecting with the preselected one.
      await tester.tap(subjectChip);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chemistry').last);
      await tester.pumpAndSettle();
      expect(find.text('Chemistry Notes'), findsOneWidget);
      expect(find.text('Physics Textbook'), findsNothing);

      // Clearing restores every source.
      await tester.tap(find.byType(InputChip).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('All subjects'));
      await tester.pumpAndSettle();
      expect(find.text('Physics Textbook'), findsOneWidget);
      expect(find.text('Chemistry Notes'), findsOneWidget);
    });

    testWidgets(
        '#1959 filtered-empty shows a no-results state with clear-filters, not the upload CTA',
        (tester) async {
      final subjectsWithUnused = [
        ...subjects,
        Subject(id: 'sub3', name: 'Biology', color: 'red', topicIds: []),
      ];
      await pumpLibrary(
        tester,
        sourceRepo: _FakeSourceRepo(List.of(mockSources)),
        subjectRepo: _FakeSubjectRepo(subjectsWithUnused),
      );

      await tester.tap(find.byType(InputChip).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Biology'));
      await tester.pumpAndSettle();

      expect(find.text('No sources match the current filters'), findsOneWidget);
      expect(find.text('No sources available'), findsNothing);
      expect(find.text('Upload Materials'), findsNothing);

      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(find.text('Physics Textbook'), findsOneWidget);
      expect(find.text('Chemistry Notes'), findsOneWidget);
      expect(find.text('No sources match the current filters'), findsNothing);
    });

    testWidgets('#1961 status filter offers every ProcessingStatus',
        (tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await pumpLibrary(
        tester,
        sourceRepo: _FakeSourceRepo(List.of(mockSources)),
        subjectRepo: _FakeSubjectRepo(subjects),
      );

      await tester.tap(find.text('All statuses').first);
      await tester.pumpAndSettle();

      for (final status in ProcessingStatus.values) {
        expect(
          find.byKey(ValueKey('status-filter-${status.name}')),
          findsOneWidget,
          reason: '${status.name} is persisted but not filterable',
        );
      }
    });

    testWidgets('#2236 pull-to-refresh reloads a short list', (tester) async {
      final sourceRepo = _FakeSourceRepo([mockSources.first]);
      await pumpLibrary(
        tester,
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(subjects),
      );
      final callsBefore = sourceRepo.getAllCalls;

      await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(sourceRepo.getAllCalls, greaterThan(callsBefore));
    });

    testWidgets('#2236 empty state supports the same pull-to-refresh gesture',
        (tester) async {
      final sourceRepo = _FakeSourceRepo([]);
      await pumpLibrary(
        tester,
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(subjects),
      );
      final callsBefore = sourceRepo.getAllCalls;

      final emptyScrollable = find.descendant(
        of: find.byType(RefreshIndicator),
        matching: find.byType(SingleChildScrollView),
      );
      expect(emptyScrollable, findsOneWidget);

      await tester.fling(emptyScrollable, const Offset(0, 300), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(sourceRepo.getAllCalls, greaterThan(callsBefore));
    });

    testWidgets(
        '#2237 partial undo keeps links to questions that were never deleted',
        (tester) async {
      final sourceWithQuestions = Source(
        id: 'src1',
        title: 'Physics Textbook',
        type: SourceType.pdf,
        subjectId: 'sub1',
        studentId: 'stu1',
        processingStatus: 'completed',
        createdAt: DateTime(2024, 1, 15),
        generatedQuestionIds: ['q1', 'q2', 'q3'],
      );
      final questionRepo = _FakeQuestionRepo({
        'q1': _question('q1'),
        'q2': _question('q2'),
        'q3': _question('q3'),
      });
      // q3's pre-delete snapshot read fails, so it is never deleted.
      questionRepo.failGetFor.add('q3');
      final sourceRepo = _FakeSourceRepo([sourceWithQuestions]);
      await pumpLibrary(
        tester,
        sourceRepo: sourceRepo,
        subjectRepo: _FakeSubjectRepo(subjects),
        questionRepo: questionRepo,
      );

      await tester.drag(find.byKey(const ValueKey('src1')), const Offset(-500, 0));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckboxListTile, 'Also delete questions generated from this source'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(questionRepo.questions.keys, contains('q3'));
      expect(questionRepo.questions.keys, isNot(contains('q1')));

      // One of the deleted questions fails to be recreated on Undo.
      questionRepo.failCreateFor.add('q2');
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      final restored = await sourceRepo.get('src1');
      expect(restored.data, isNotNull);
      // q1 was restored, q2 was deleted and not restored, and q3 was
      // never deleted so its link must survive.
      expect(restored.data!.generatedQuestionIds, ['q1', 'q3']);
    });
  });

  group('ContentLibraryScreen - locale switch', () {
    testWidgets('error message follows locale switch', (tester) async {
      final sourceRepo = _FakeSourceRepo([]);
      sourceRepo.setThrowOnGetAll(true);
      final harnessKey = GlobalKey<LocaleSwitchHarnessState>();
      await tester.pumpWidget(LocaleSwitchHarness(
        key: harnessKey,
        child: ProviderScope(
          overrides: [
            sourceRepositoryProvider.overrideWithValue(sourceRepo),
            questionRepositoryProvider.overrideWithValue(_FakeQuestionRepo()),
            subjectRepositoryProvider.overrideWithValue(_FakeSubjectRepo(subjects)),
          ],
          child: const ContentLibraryScreen(),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      harnessKey.currentState!.switchLocale(const Locale('es'));
      await tester.pumpAndSettle();

      expect(find.text('Algo salió mal'), findsOneWidget);
      expect(find.text('Something went wrong'), findsNothing);
    });
  });
}
