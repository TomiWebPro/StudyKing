import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/subjects/presentation/widgets/subject_topics_tab.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/features/subjects/presentation/dialogs/topic_edit_dialog.dart';
import 'package:studyking/features/subjects/presentation/dialogs/topic_dependency_dialog.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
import 'package:studyking/features/practice/data/repositories/topic_dependency_repository.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show topicDependencyRepositoryProvider;
import 'package:studyking/features/ingestion/providers/ingestion_providers.dart'
    show sourceArtifactServiceProvider;
import 'package:studyking/features/ingestion/services/source_artifact_service.dart';
import 'package:studyking/features/flashcards/data/repositories/concept_map_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/flashcard_repository.dart';
import 'package:studyking/features/flashcards/data/repositories/study_guide_repository.dart';
import '../../../../helpers/navigator_observer_helper.dart';

class _FakeTopicRepository extends TopicRepository {
  final Map<String, Topic> _storage = {};
  bool throwOnGetBySubject = false;
  bool throwOnCreate = false;
  bool throwOnDelete = false;
  bool createReturnsFailure = false;
  bool deleteReturnsFailure = false;
  Duration createDelay = Duration.zero;
  int _activeCreates = 0;
  int maxConcurrentCreates = 0;

  /// When set, [create] blocks until it completes so a test can dispose
  /// the tab while a save is still in flight (#1691).
  Completer<void>? createGate;

  /// Total [create] calls, including rollback writes.
  int createCalls = 0;

  /// 1-based create call that fails exactly once (later calls succeed), so a
  /// rollback write can be observed after a partially applied save (#2472).
  int? failOnCreateCall;

  void seed(Topic topic) => _storage[topic.id] = topic;
  bool hasKey(String id) => _storage.containsKey(id);

  void seedAll(List<Topic> topics) {
    for (final t in topics) {
      _storage[t.id] = t;
    }
  }

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<void>> create(Topic topic) async {
    createCalls++;
    final gate = createGate;
    if (gate != null) await gate.future;
    _activeCreates++;
    if (_activeCreates > maxConcurrentCreates) {
      maxConcurrentCreates = _activeCreates;
    }
    try {
      if (createDelay > Duration.zero) {
        await Future<void>.delayed(createDelay);
      }
      if (throwOnCreate) throw Exception('Create failed');
      if (createReturnsFailure || createCalls == failOnCreateCall) {
        return Result.failure('write failed');
      }
      _storage[topic.id] = topic;
      return Result.success(null);
    } finally {
      _activeCreates--;
    }
  }

  @override
  Future<Result<void>> putAllAtomically(List<Topic> topics) async {
    if (throwOnCreate) throw Exception('Create failed');
    if (createReturnsFailure) return Result.failure('write failed');
    for (final topic in topics) {
      _storage[topic.id] = topic;
    }
    return Result.success(null);
  }

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async {
    if (throwOnGetBySubject) return Result.failure('Get failed');
    return Result.success(
      _storage.values.where((t) => t.subjectId == subjectId).toList(),
    );
  }

  @override
  Future<Result<List<Topic>>> getAll() async {
    return Result.success(_storage.values.toList());
  }

  @override
  Future<Result<Topic?>> get(String id) async {
    return Result.success(_storage[id]);
  }

  @override
  Future<Result<void>> delete(String id) async {
    if (throwOnDelete) throw Exception('Delete failed');
    if (deleteReturnsFailure) return Result.failure('write failed');
    _storage.remove(id);
    return Result.success(null);
  }
}

class _FakeSubjectRepository extends SubjectRepository {
  final Map<String, Subject> _storage = {};
  bool throwOnAddTopic = false;
  bool addTopicReturnsFailure = false;
  bool removeTopicReturnsFailure = false;
  final List<String> addTopicCalls = [];
  final List<String> removeTopicCalls = [];

  void seed(Subject subject) => _storage[subject.id] = subject;

  @override
  Future<Result<Subject?>> get(String id) async {
    return Result.success(_storage[id]);
  }

  @override
  Future<Result<void>> addTopicToSubject(String subjectId, String topicId) async {
    if (throwOnAddTopic || addTopicReturnsFailure) {
      return Result.failure('Add topic failed');
    }
    addTopicCalls.add(topicId);
    final subject = _storage[subjectId];
    if (subject != null) {
      _storage[subjectId] = subject.copyWith(
        topicIds: [...subject.topicIds, topicId],
      );
    }
    return Result.success(null);
  }

  @override
  Future<Result<void>> removeTopicFromSubject(String subjectId, String topicId) async {
    removeTopicCalls.add(topicId);
    if (removeTopicReturnsFailure) return Result.failure('write failed');
    final subject = _storage[subjectId];
    if (subject != null) {
      _storage[subjectId] = subject.copyWith(
        topicIds: subject.topicIds.where((id) => id != topicId).toList(),
      );
    }
    return Result.success(null);
  }

  @override
  Future<Result<List<Subject>>> getAll() async {
    return Result.success(_storage.values.toList());
  }

  @override
  Future<Result<void>> create(Subject subject) async {
    _storage[subject.id] = subject;
    return Result.success(null);
  }
}

class _FakeSubjectsRepositoryNotifier extends SubjectsRepositoryNotifier {
  final SubjectRepository repo;

  _FakeSubjectsRepositoryNotifier(this.repo);

  @override
  Future<SubjectRepository> build() async => repo;
}

class _FakeTopicDependencyRepository extends TopicDependencyRepository {
  final Map<String, TopicDependency> _storage = {};
  bool getAllReturnsFailure = false;
  final Set<String> failingUpdateTopicIds = {};
  bool deleteReturnsFailure = false;
  final List<String> deleteCalls = [];

  void seed(TopicDependency dep) => _storage[dep.topicId] = dep;
  TopicDependency? stored(String topicId) => _storage[topicId];
  bool hasRow(String topicId) => _storage.containsKey(topicId);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<TopicDependency>> getTopicDependency(String topicId) async {
    return Result.success(
      _storage[topicId] ?? TopicDependency(topicId: topicId),
    );
  }

  @override
  Future<Result<void>> updateTopicDependency(TopicDependency dependency) async {
    if (failingUpdateTopicIds.contains(dependency.topicId)) {
      return Result.failure('write failed');
    }
    _storage[dependency.topicId] = dependency;
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String topicId) async {
    deleteCalls.add(topicId);
    if (deleteReturnsFailure) return Result.failure('write failed');
    _storage.remove(topicId);
    return Result.success(null);
  }

  @override
  Future<Result<List<TopicDependency>>> getAllDependencies() async {
    if (getAllReturnsFailure) return Result.failure('dependencies box broken');
    return Result.success(_storage.values.toList());
  }

  @override
  Future<Result<List<TopicDependency>>> getAll() => getAllDependencies();

  @override
  Future<Result<void>> put(String key, TopicDependency item) =>
      updateTopicDependency(item);
}

/// Renders the session-cached title map so a test can observe what
/// consumers of [topicTitlesProvider] would see.
class _TopicTitlesProbe extends ConsumerWidget {
  const _TopicTitlesProbe();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final titles =
        ref.watch(topicTitlesProvider).valueOrNull ?? const <String, String>{};
    return Text('probe:${titles['t-1'] ?? 'none'}');
  }
}

/// Records #1201 topic cascade calls without touching Hive.
class _FakeArtifactService extends SourceArtifactService {
  _FakeArtifactService()
      : super(
          flashcardRepo: FlashcardRepository(),
          studyGuideRepo: StudyGuideRepository(),
          conceptMapRepo: ConceptMapRepository(),
        );

  int deleteForTopicCalls = 0;
  String? lastTopicId;

  @override
  Future<Result<void>> deleteForTopic(String topicId) async {
    deleteForTopicCalls++;
    lastTopicId = topicId;
    return Result.success(null);
  }
}

Widget _buildTestApp({
  required _FakeTopicRepository topicRepo,
  required _FakeSubjectRepository subjectRepo,
  _FakeTopicDependencyRepository? depRepo,
  _FakeArtifactService? artifactService,
  NavigatorObserver? observer,
  bool showTitlesProbe = false,
}) {
  final tab = SubjectTopicsTab(subjectId: 'sub-1');
  return ProviderScope(
    overrides: [
      topicRepositoryProvider.overrideWithValue(topicRepo),
      subjectsRepositoryProvider.overrideWith(() {
        return _FakeSubjectsRepositoryNotifier(subjectRepo);
      }),
      if (depRepo != null)
        topicDependencyRepositoryProvider.overrideWithValue(depRepo),
      sourceArtifactServiceProvider
          .overrideWithValue(artifactService ?? _FakeArtifactService()),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: showTitlesProbe
            ? Column(
                children: [
                  const _TopicTitlesProbe(),
                  Expanded(child: tab),
                ],
              )
            : tab,
      ),
      navigatorObservers: observer != null ? [observer] : [],
    ),
  );
}

void main() {
  late _FakeTopicRepository fakeTopicRepo;
  late _FakeSubjectRepository fakeSubjectRepo;
  late _FakeTopicDependencyRepository fakeDepRepo;
  late Subject testSubject;

  setUp(() {
    fakeTopicRepo = _FakeTopicRepository();
    fakeSubjectRepo = _FakeSubjectRepository();
    fakeDepRepo = _FakeTopicDependencyRepository();

    testSubject = Subject(id: 'sub-1', name: 'Math');
    fakeSubjectRepo.seed(testSubject);
  });

  group('SubjectTopicsTab', () {
    testWidgets('shows loading indicator initially', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('shows empty state with no topics message and add button',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      expect(find.text('0 topics'), findsOneWidget);
      expect(find.byIcon(Icons.topic), findsOneWidget);
    });

    testWidgets('failed topics read shows retry instead of empty state (#2031)',
        (tester) async {
      fakeTopicRepo.throwOnGetBySubject = true;

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      // A failed read must not be rendered as "subject has no topics".
      expect(find.byType(ErrorRetryWidget), findsOneWidget);
      expect(find.text('No topics available'), findsNothing);
      expect(find.text('Retry'), findsOneWidget);

      // Retry reloads once the repository recovers.
      fakeTopicRepo.throwOnGetBySubject = false;
      fakeTopicRepo.seed(Topic(
        id: 't-1',
        subjectId: 'sub-1',
        title: 'Algebra',
        description: 'Algebra basics',
        syllabusText: 'Syllabus',
      ));
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.byType(ErrorRetryWidget), findsNothing);
      expect(find.text('Algebra'), findsOneWidget);
    });

    testWidgets('failed reload keeps existing topics displayed (#2031)',
        (tester) async {
      fakeTopicRepo.seed(Topic(
        id: 't-1',
        subjectId: 'sub-1',
        title: 'Algebra',
        description: 'Algebra basics',
        syllabusText: 'Syllabus',
      ));

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();
      expect(find.text('Algebra'), findsOneWidget);

      // Force the add-topic flow to reload after a failed subject link,
      // and make that reload fail.
      fakeSubjectRepo.addTopicReturnsFailure = true;
      fakeTopicRepo.throwOnGetBySubject = true;

      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'New Topic');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      // The already displayed topic survives the failed reload and the
      // failure is surfaced with a retry.
      expect(find.text('Algebra'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      fakeTopicRepo.throwOnGetBySubject = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsNothing);
      expect(find.text('Algebra'), findsOneWidget);
      expect(find.text('New Topic'), findsOneWidget);
    });

    testWidgets('renders topic list with cards', (tester) async {
      fakeTopicRepo.seedAll([
        Topic(
          id: 't-1',
          subjectId: 'sub-1',
          title: 'Algebra',
          description: 'Algebra basics',
          syllabusText: 'Algebra syllabus',
        ),
        Topic(
          id: 't-2',
          subjectId: 'sub-1',
          title: 'Geometry',
          description: 'Shapes',
          syllabusText: 'Geometry syllabus',
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      expect(find.text('Algebra'), findsOneWidget);
      expect(find.text('Geometry'), findsOneWidget);
      expect(find.byType(ReorderableListView), findsOneWidget);
    });

    testWidgets('shows popup menu with edit, dependencies, and delete options',
        (tester) async {
      fakeTopicRepo.seed(Topic(
        id: 't-1',
        subjectId: 'sub-1',
        title: 'Algebra',
        description: 'Algebra basics',
        syllabusText: 'Syllabus',
      ));

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();

      expect(find.text('Edit Topic'), findsOneWidget);
      expect(find.text('Dependencies'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
    });

    testWidgets('add topic button navigates to TopicEditDialog', (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
        observer: observer,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pumpAndSettle();

      expect(find.byType(TopicEditDialog), findsOneWidget);
    });

    testWidgets('add topic flow creates topic via repo', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'New Topic');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Topic "New Topic"'), findsOneWidget);
      // #2353: the created topic must carry this subject's id so the
      // subject-scoped list (getBySubject) can show it again.
      final created = await fakeTopicRepo.getBySubject('sub-1');
      expect(created.data, hasLength(1));
      expect(created.data!.single.title, 'New Topic');
      expect(created.data!.single.subjectId, 'sub-1');
      expect(fakeSubjectRepo.addTopicCalls, [created.data!.single.id]);
      expect(find.text('New Topic'), findsWidgets);
    });

    testWidgets('add topic shows failure and no success when subject link fails (#2353)',
        (tester) async {
      fakeSubjectRepo.addTopicReturnsFailure = true;

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'New Topic');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      // The discarded-Result bug masked this as success before.
      expect(find.textContaining('Failed to create topic'), findsOneWidget);
      expect(find.textContaining('Topic "New Topic" created'), findsNothing);
      // The topic itself was persisted under this subject, so the
      // reloaded list reflects what is actually stored.
      final created = await fakeTopicRepo.getBySubject('sub-1');
      expect(created.data, hasLength(1));
      expect(created.data!.single.subjectId, 'sub-1');
      expect(find.text('New Topic'), findsWidgets);
    });

    testWidgets('add topic flow lists the new topic after reload',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'New Topic');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      // The created topic carries the owning subjectId, so the
      // subject-scoped reload lists it instead of dropping it.
      expect(find.text('New Topic'), findsOneWidget);
      final listed = await fakeTopicRepo.getBySubject('sub-1');
      expect(listed.data!.map((t) => t.title), contains('New Topic'));
      expect(fakeSubjectRepo.addTopicCalls, isNotEmpty);
    });

    testWidgets('add topic shows error instead of success when subject link fails',
        (tester) async {
      fakeSubjectRepo.throwOnAddTopic = true;

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'New Topic');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      // The link failure is surfaced, not masked as success.
      expect(find.textContaining('Failed to create topic'), findsOneWidget);
      expect(find.textContaining('Topic "New Topic" created'), findsNothing);
      // The subject-topic link was never created.
      final subject = await fakeSubjectRepo.get('sub-1');
      expect(subject.data?.topicIds, isEmpty);
    });

    testWidgets('delete topic shows confirmation dialog', (tester) async {
      fakeTopicRepo.seed(Topic(
        id: 't-1',
        subjectId: 'sub-1',
        title: 'Algebra',
        description: 'Desc',
        syllabusText: 'Syllabus',
      ));

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Delete Topic'), findsOneWidget);
      expect(find.textContaining('This will remove'), findsOneWidget);
    });

    testWidgets('delete topic with confirmation removes topic',
        (tester) async {
      fakeTopicRepo.seed(Topic(
        id: 't-1',
        subjectId: 'sub-1',
        title: 'Algebra',
        description: 'Desc',
        syllabusText: 'Syllabus',
      ));
      final artifactService = _FakeArtifactService();

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
        artifactService: artifactService,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(fakeTopicRepo.hasKey('t-1'), isFalse);
      // #1201: the topic's generated flashcards/guides/maps go with it.
      expect(artifactService.deleteForTopicCalls, 1);
      expect(artifactService.lastTopicId, 't-1');
    });

    testWidgets('delete topic removes it from getBySubject results',
        (tester) async {
      fakeTopicRepo.seed(Topic(
        id: 't-1',
        subjectId: 'sub-1',
        title: 'Algebra',
        description: 'Desc',
        syllabusText: 'Syllabus',
      ));
      fakeSubjectRepo.seed(
          Subject(id: 'sub-1', name: 'Math', topicIds: ['t-1']));

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();

      // The removed topic no longer appears in subject-scoped queries.
      final remaining = await fakeTopicRepo.getBySubject('sub-1');
      expect(remaining.data, isEmpty);
      final subject = await fakeSubjectRepo.get('sub-1');
      expect(subject.data?.topicIds, isNot(contains('t-1')));
    });

    testWidgets('delete topic shows error snackbar on repo failure',
        (tester) async {
      fakeTopicRepo.seed(Topic(
        id: 't-1',
        subjectId: 'sub-1',
        title: 'Algebra',
        description: 'Desc',
        syllabusText: 'Syllabus',
      ));
      fakeTopicRepo.throwOnDelete = true;

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Failed to delete'), findsOneWidget);
    });

    testWidgets('delete topic shows failure snackbar and keeps topic when delete returns failure',
        (tester) async {
      fakeTopicRepo.seed(Topic(
        id: 't-1',
        subjectId: 'sub-1',
        title: 'Algebra',
        description: 'Desc',
        syllabusText: 'Syllabus',
      ));
      fakeSubjectRepo.seed(
          Subject(id: 'sub-1', name: 'Math', topicIds: ['t-1']));
      fakeTopicRepo.deleteReturnsFailure = true;

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();

      // Failure is surfaced, not masked as success.
      expect(find.textContaining('Failed to delete topic'), findsOneWidget);
      expect(find.text('Topic deleted'), findsNothing);
      // The topic stays persisted and linked to the subject.
      expect(fakeTopicRepo.hasKey('t-1'), isTrue);
      final subject = await fakeSubjectRepo.get('sub-1');
      expect(subject.data?.topicIds, contains('t-1'));
      expect(fakeSubjectRepo.removeTopicCalls, isEmpty);
    });

    testWidgets('a failed unlink keeps both the topic and its subject link (#2245)',
        (tester) async {
      fakeTopicRepo.seed(Topic(
        id: 't-1',
        subjectId: 'sub-1',
        title: 'Algebra',
        description: 'Desc',
        syllabusText: 'Syllabus',
      ));
      fakeSubjectRepo.seed(
          Subject(id: 'sub-1', name: 'Math', topicIds: ['t-1']));
      fakeSubjectRepo.removeTopicReturnsFailure = true;
      final artifactService = _FakeArtifactService();

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
        artifactService: artifactService,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();

      // Failure is surfaced, not masked as success.
      expect(find.textContaining('Failed to delete topic'), findsOneWidget);
      expect(find.text('Topic deleted'), findsNothing);
      // The deletion was undone, so no dangling id stays in the subject.
      expect(fakeTopicRepo.hasKey('t-1'), isTrue);
      expect(find.text('Algebra'), findsOneWidget);
      expect(artifactService.deleteForTopicCalls, 0);
      final subject = await fakeSubjectRepo.get('sub-1');
      expect(subject.data?.topicIds, contains('t-1'));
      expect(fakeSubjectRepo.removeTopicCalls, ['t-1']);
    });

    testWidgets(
        'renaming and deleting a topic refreshes the session-cached title map (#3396)',
        (tester) async {
      fakeTopicRepo.seed(Topic(
        id: 't-1',
        subjectId: 'sub-1',
        title: 'Algebra',
        description: 'Desc',
        syllabusText: 'Syllabus',
      ));

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
        showTitlesProbe: true,
      ));
      await tester.pumpAndSettle();

      // The probe reads topicTitlesProvider exactly like the Dashboard
      // and Focus cards do.
      expect(find.text('probe:Algebra'), findsOneWidget);

      // Rename through the topics tab.
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit Topic'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Algebra II');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.text('probe:Algebra II'), findsOneWidget);
      expect(find.text('probe:Algebra'), findsNothing);

      // Delete through the topics tab: the title must leave the map.
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('probe:none'), findsOneWidget);
    });

    testWidgets('edit topic opens TopicEditDialog with pre-filled data',
        (tester) async {
      fakeTopicRepo.seed(Topic(
        id: 't-1',
        subjectId: 'sub-1',
        title: 'Algebra',
        description: 'Desc',
        syllabusText: 'Syllabus',
      ));

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit Topic'));
      await tester.pumpAndSettle();

      expect(find.text('Edit Topic'), findsOneWidget);
      expect(find.text('Algebra'), findsWidgets);
    });

    testWidgets('dependencies menu item navigates to TopicDependencyDialog',
        (tester) async {
      fakeTopicRepo.seed(Topic(
        id: 't-1',
        subjectId: 'sub-1',
        title: 'Algebra',
        description: 'Desc',
        syllabusText: 'Syllabus',
      ));

      final observer = TestNavigatorObserver();
      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
        observer: observer,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dependencies'));
      await tester.pumpAndSettle();

      expect(find.byType(TopicDependencyDialog), findsOneWidget);
    });

    testWidgets('dependency dialog hides topics that already depend on it (#1985)',
        (tester) async {
      fakeTopicRepo.seedAll([
        Topic(
          id: 't-1',
          subjectId: 'sub-1',
          title: 'Algebra',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
        Topic(
          id: 't-2',
          subjectId: 'sub-1',
          title: 'Geometry',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
      ]);
      // Geometry already depends on Algebra.
      fakeDepRepo.seed(TopicDependency(topicId: 't-2', prerequisites: ['t-1']));

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dependencies'));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(TopicDependencyDialog),
          matching: find.text('Geometry'),
        ),
        findsNothing,
      );
      expect(
        find.text(
            '1 topic is hidden because it already depends on this topic.'),
        findsOneWidget,
      );
    });

    testWidgets('refuses to persist a cycle when the graph changed after the dialog opened (#1985)',
        (tester) async {
      fakeTopicRepo.seedAll([
        Topic(
          id: 't-1',
          subjectId: 'sub-1',
          title: 'Algebra',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
        Topic(
          id: 't-2',
          subjectId: 'sub-1',
          title: 'Geometry',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dependencies'));
      await tester.pumpAndSettle();

      // Geometry is selectable while the graph has no edges.
      final geometryTile = find.ancestor(
        of: find.text('Geometry'),
        matching: find.byType(CheckboxListTile),
      );
      await tester.tap(geometryTile);
      await tester.pumpAndSettle();

      // A concurrent write makes Geometry a prerequisite-holder of
      // Algebra: saving now would close the cycle.
      fakeDepRepo.seed(TopicDependency(topicId: 't-2', prerequisites: ['t-1']));

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      expect(
        find.text('Cannot save: this would create a circular dependency.'),
        findsOneWidget,
      );
      expect(fakeDepRepo.stored('t-1')?.prerequisites ?? <String>[],
          isNot(contains('t-2')));
      expect(fakeDepRepo.stored('t-2')?.downstreamTopics ?? <String>[],
          isNot(contains('t-1')));
    });

    testWidgets('error state shows snackbar on repo create failure',
        (tester) async {
      fakeTopicRepo.throwOnCreate = true;

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'New Topic');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Failed to create'), findsOneWidget);
    });

    testWidgets('add topic shows failure snackbar and skips subject link when create returns failure',
        (tester) async {
      fakeTopicRepo.createReturnsFailure = true;

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'New Topic');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      // Failure is surfaced, not masked as success.
      expect(find.textContaining('Failed to create topic'), findsOneWidget);
      expect(find.textContaining('Topic "New Topic" created'), findsNothing);
      // Downstream subject-topic link was never created.
      expect(fakeSubjectRepo.addTopicCalls, isEmpty);
      // The topic was never persisted.
      final all = await fakeTopicRepo.getAll();
      expect(all.data, isEmpty);
    });

    testWidgets('edit topic shows failure snackbar and keeps persisted title when update fails',
        (tester) async {
      fakeTopicRepo.seed(Topic(
        id: 't-1',
        subjectId: 'sub-1',
        title: 'Algebra',
        description: 'Desc',
        syllabusText: 'Syllabus',
      ));
      fakeTopicRepo.createReturnsFailure = true;

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit Topic'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'Algebra II');
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      // Failure is surfaced, not masked as success.
      expect(find.textContaining('Failed to update topic'), findsOneWidget);
      expect(find.textContaining('Topic "Algebra II" updated'), findsNothing);
      // The persisted topic keeps its original title.
      final stored = await fakeTopicRepo.get('t-1');
      expect(stored.data?.title, 'Algebra');
    });

    testWidgets('reorder shows failure snackbar and does not persist new order when create fails',
        (tester) async {
      fakeTopicRepo.seedAll([
        Topic(
          id: 't-1',
          subjectId: 'sub-1',
          title: 'Algebra',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
        Topic(
          id: 't-2',
          subjectId: 'sub-1',
          title: 'Geometry',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
      ]);
      fakeTopicRepo.createReturnsFailure = true;

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      // Drag the second topic above the first to trigger a reorder.
      final handle = find.byIcon(Icons.drag_handle).last;
      final handleCenter = tester.getRect(handle).center;
      final gesture = await tester.startGesture(handleCenter);
      await tester.pump();
      await gesture.moveBy(const Offset(0, -130));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      // The failed persistence is surfaced instead of silently lost.
      expect(find.textContaining('Failed to update topic'), findsOneWidget);
      // Stored sortOrder values are untouched by the failed reorder.
      final t1 = await fakeTopicRepo.get('t-1');
      final t2 = await fakeTopicRepo.get('t-2');
      expect(t1.data?.sortOrder, 0);
      expect(t2.data?.sortOrder, 0);
    });

    testWidgets('loads topics sorted by sortOrder (#716)', (tester) async {
      fakeTopicRepo.seedAll([
        Topic(
          id: 't-1',
          subjectId: 'sub-1',
          title: 'Algebra',
          description: 'Desc',
          syllabusText: 'Syllabus',
          sortOrder: 2,
        ),
        Topic(
          id: 't-2',
          subjectId: 'sub-1',
          title: 'Geometry',
          description: 'Desc',
          syllabusText: 'Syllabus',
          sortOrder: 0,
        ),
        Topic(
          id: 't-3',
          subjectId: 'sub-1',
          title: 'Calculus',
          description: 'Desc',
          syllabusText: 'Syllabus',
          sortOrder: 1,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      final geometryY = tester.getTopLeft(find.text('Geometry')).dy;
      final calculusY = tester.getTopLeft(find.text('Calculus')).dy;
      final algebraY = tester.getTopLeft(find.text('Algebra')).dy;
      expect(geometryY, lessThan(calculusY));
      expect(calculusY, lessThan(algebraY));
    });

    testWidgets('reorder persists per-parent sortOrder and survives reload (#716)',
        (tester) async {
      fakeTopicRepo.seedAll([
        Topic(
          id: 't-1',
          subjectId: 'sub-1',
          title: 'Algebra',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
        Topic(
          id: 't-2',
          subjectId: 'sub-1',
          title: 'Geometry',
          description: 'Desc',
          syllabusText: 'Syllabus',
          parentId: 'p-1',
        ),
        Topic(
          id: 't-3',
          subjectId: 'sub-1',
          title: 'Calculus',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      // Drag the last topic (Calculus, parentless) to the top.
      final handle = find.byIcon(Icons.drag_handle).last;
      final handleCenter = tester.getRect(handle).center;
      final gesture = await tester.startGesture(handleCenter);
      await tester.pump();
      await gesture.moveBy(const Offset(0, -260));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      // Per-parent counters: Calculus 0 (null parent), Algebra 1 (null
      // parent), Geometry 0 (parent p-1) — not flat indices 0,1,2.
      expect((await fakeTopicRepo.get('t-3')).data?.sortOrder, 0);
      expect((await fakeTopicRepo.get('t-1')).data?.sortOrder, 1);
      expect((await fakeTopicRepo.get('t-2')).data?.sortOrder, 0);

      // Re-opening (fresh widget) reads back the persisted order for the
      // parentless group: Calculus above Algebra.
      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();
      final calculusY = tester.getTopLeft(find.text('Calculus')).dy;
      final algebraY = tester.getTopLeft(find.text('Algebra')).dy;
      expect(calculusY, lessThan(algebraY));
    });

    testWidgets(
        'overlapping reorders are serialized and the latest order wins (#2356)',
        (tester) async {
      fakeTopicRepo.seedAll([
        Topic(
          id: 't-1',
          subjectId: 'sub-1',
          title: 'Algebra',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
        Topic(
          id: 't-2',
          subjectId: 'sub-1',
          title: 'Geometry',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
        Topic(
          id: 't-3',
          subjectId: 'sub-1',
          title: 'Calculus',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
      ]);
      // Slow writes so the second drag lands while the first save is
      // still awaiting Hive.
      fakeTopicRepo.createDelay = const Duration(milliseconds: 100);

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      // First drag: Calculus to the top -> [t-3, t-1, t-2].
      tester
          .widget<ReorderableListView>(find.byType(ReorderableListView))
          .onReorderItem!(2, 0);
      await tester.pump(const Duration(milliseconds: 20));
      // Second drag before the first save finishes: Geometry to the top
      // -> [t-2, t-3, t-1].
      tester
          .widget<ReorderableListView>(find.byType(ReorderableListView))
          .onReorderItem!(2, 0);
      // The queued saves are timer-driven; no frame is scheduled while
      // they await Hive writes, so pumpAndSettle alone would return
      // before they finish.
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();

      // Saves never overlap: the second save waits for the first.
      expect(fakeTopicRepo.maxConcurrentCreates, 1);

      // Persisted order matches the final on-screen order, with no
      // duplicated/stale sortOrder values.
      final persisted = (await fakeTopicRepo.getAll()).data!.toList()
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      expect(persisted.map((t) => t.id).toList(), ['t-2', 't-3', 't-1']);
      expect(persisted.map((t) => t.sortOrder).toList(), [0, 1, 2]);
    });

    testWidgets('never interleaves sibling groups in the rendered list (#2472)',
        (tester) async {
      fakeTopicRepo.seedAll([
        Topic(
          id: 't-a',
          subjectId: 'sub-1',
          title: 'RootA',
          description: 'Desc',
          syllabusText: 'Syllabus',
          sortOrder: 0,
        ),
        Topic(
          id: 't-a1',
          subjectId: 'sub-1',
          title: 'ChildA1',
          description: 'Desc',
          syllabusText: 'Syllabus',
          parentId: 't-a',
          sortOrder: 0,
        ),
        Topic(
          id: 't-b',
          subjectId: 'sub-1',
          title: 'RootB',
          description: 'Desc',
          syllabusText: 'Syllabus',
          sortOrder: 1,
        ),
        Topic(
          id: 't-a2',
          subjectId: 'sub-1',
          title: 'ChildA2',
          description: 'Desc',
          syllabusText: 'Syllabus',
          parentId: 't-a',
          sortOrder: 1,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      final y = {
        for (final title in ['RootA', 'ChildA1', 'ChildA2', 'RootB'])
          title: tester.getTopLeft(find.text(title)).dy,
      };
      // A flat sortOrder sort would render RootA, ChildA1, RootB, ChildA2.
      expect(y['RootA']!, lessThan(y['ChildA1']!));
      expect(y['ChildA1']!, lessThan(y['ChildA2']!));
      expect(y['ChildA2']!, lessThan(y['RootB']!));
    });

    testWidgets('a cross-group drag round-trips across reload (#2472)',
        (tester) async {
      fakeTopicRepo.seedAll([
        Topic(
          id: 't-a',
          subjectId: 'sub-1',
          title: 'RootA',
          description: 'Desc',
          syllabusText: 'Syllabus',
          sortOrder: 0,
        ),
        Topic(
          id: 't-a1',
          subjectId: 'sub-1',
          title: 'ChildA1',
          description: 'Desc',
          syllabusText: 'Syllabus',
          parentId: 't-a',
          sortOrder: 0,
        ),
        Topic(
          id: 't-a2',
          subjectId: 'sub-1',
          title: 'ChildA2',
          description: 'Desc',
          syllabusText: 'Syllabus',
          parentId: 't-a',
          sortOrder: 1,
        ),
        Topic(
          id: 't-b',
          subjectId: 'sub-1',
          title: 'RootB',
          description: 'Desc',
          syllabusText: 'Syllabus',
          sortOrder: 1,
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      // Drag RootB (last row) above RootA: a cross-group drop. A per-sibling
      // counter alone would let ChildA1 pop above RootA on reload.
      final handle = find.byIcon(Icons.drag_handle).last;
      final gesture = await tester.startGesture(tester.getRect(handle).center);
      await tester.pump();
      await gesture.moveBy(const Offset(0, -320));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      // RootB is now the first root; A's children keep their group order.
      expect((await fakeTopicRepo.get('t-b')).data?.sortOrder, 0);
      expect((await fakeTopicRepo.get('t-a')).data?.sortOrder, 1);
      expect((await fakeTopicRepo.get('t-a1')).data?.sortOrder, 0);
      expect((await fakeTopicRepo.get('t-a2')).data?.sortOrder, 1);

      // Reload (fresh widget) renders exactly what was dropped: RootB first,
      // then RootA with its children together, never interleaved.
      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();
      final y = {
        for (final title in ['RootB', 'RootA', 'ChildA1', 'ChildA2'])
          title: tester.getTopLeft(find.text(title)).dy,
      };
      expect(y['RootB']!, lessThan(y['RootA']!));
      expect(y['RootA']!, lessThan(y['ChildA1']!));
      expect(y['ChildA1']!, lessThan(y['ChildA2']!));
    });

    testWidgets('a write failure rolls back a half-applied reorder (#2472)',
        (tester) async {
      fakeTopicRepo.seedAll([
        Topic(
          id: 't-1',
          subjectId: 'sub-1',
          title: 'Algebra',
          description: 'Desc',
          syllabusText: 'Syllabus',
          sortOrder: 0,
        ),
        Topic(
          id: 't-2',
          subjectId: 'sub-1',
          title: 'Geometry',
          description: 'Desc',
          syllabusText: 'Syllabus',
          sortOrder: 1,
        ),
        Topic(
          id: 't-3',
          subjectId: 'sub-1',
          title: 'Calculus',
          description: 'Desc',
          syllabusText: 'Syllabus',
          sortOrder: 2,
        ),
      ]);
      // The second write fails: Calculus' new order was already written.
      fakeTopicRepo.failOnCreateCall = 2;

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      final handle = find.byIcon(Icons.drag_handle).last;
      final gesture = await tester.startGesture(tester.getRect(handle).center);
      await tester.pump();
      await gesture.moveBy(const Offset(0, -260));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.textContaining('Failed to update topic'), findsOneWidget);
      // The already-written Calculus order was rolled back, so no gap or
      // half-applied sequence remains.
      expect((await fakeTopicRepo.get('t-3')).data?.sortOrder, 2);
      expect((await fakeTopicRepo.get('t-1')).data?.sortOrder, 0);
      expect((await fakeTopicRepo.get('t-2')).data?.sortOrder, 1);
      // And the rendered list is restored to the persisted order.
      final algebraY = tester.getTopLeft(find.text('Algebra')).dy;
      final geometryY = tester.getTopLeft(find.text('Geometry')).dy;
      final calculusY = tester.getTopLeft(find.text('Calculus')).dy;
      expect(algebraY, lessThan(geometryY));
      expect(geometryY, lessThan(calculusY));
    });

    testWidgets('first prerequisite edge records downstream, no empty rows (#717)',
        (tester) async {
      fakeTopicRepo.seedAll([
        Topic(
          id: 't-1',
          subjectId: 'sub-1',
          title: 'Algebra',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
        Topic(
          id: 't-2',
          subjectId: 'sub-1',
          title: 'Geometry',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
        Topic(
          id: 't-3',
          subjectId: 'sub-1',
          title: 'Calculus',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
      ]);
      // Deliberately no seeded dependency rows.

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dependencies'));
      await tester.pumpAndSettle();

      final geometryTile = find.ancestor(
        of: find.text('Geometry'),
        matching: find.byType(CheckboxListTile),
      );
      await tester.tap(geometryTile);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      // B (Geometry) gains A (Algebra) as downstream despite having no
      // prior dependency row; unrelated Calculus gains no empty row.
      expect(fakeDepRepo.stored('t-1')?.prerequisites, contains('t-2'));
      expect(fakeDepRepo.stored('t-2')?.downstreamTopics, contains('t-1'));
      expect(fakeDepRepo.hasRow('t-3'), isFalse);
    });

    testWidgets(
        'failed dependency read blocks dialog save and leaves stored row unchanged (#1775)',
        (tester) async {
      fakeTopicRepo.seedAll([
        Topic(
          id: 't-1',
          subjectId: 'sub-1',
          title: 'Algebra',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
        Topic(
          id: 't-2',
          subjectId: 'sub-1',
          title: 'Geometry',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
      ]);
      final stored = TopicDependency(
        topicId: 't-1',
        prerequisites: const ['t-2'],
        downstreamTopics: const ['t-2'],
        syllabusWeight: 2.5,
        dependencyWeights: const {'t-2': 0.7},
        estimatedQuestions: 42,
        estimatedMinutes: 99,
        masteryThreshold: 0.6,
        isRequired: false,
      );
      fakeDepRepo.seed(stored);
      fakeDepRepo.getAllReturnsFailure = true;

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dependencies'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      // Error surfaced and the pre-existing row was not overwritten with
      // dialog defaults.
      expect(find.textContaining('Failed to update dependencies'),
          findsWidgets);
      expect(fakeDepRepo.stored('t-1'), same(stored));
      expect(fakeDepRepo.stored('t-1')?.estimatedQuestions, 42);
      expect(fakeDepRepo.stored('t-1')?.prerequisites, ['t-2']);
    });

    testWidgets('failed downstream write is reported and not shown as success (#508)',
        (tester) async {
      fakeTopicRepo.seedAll([
        Topic(
          id: 't-1',
          subjectId: 'sub-1',
          title: 'Algebra',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
        Topic(
          id: 't-2',
          subjectId: 'sub-1',
          title: 'Geometry',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
      ]);
      // The downstream write for Geometry (t-2) fails; the primary
      // write for Algebra (t-1) succeeds.
      fakeDepRepo.failingUpdateTopicIds.add('t-2');

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dependencies'));
      await tester.pumpAndSettle();

      final geometryTile = find.ancestor(
        of: find.text('Geometry'),
        matching: find.byType(CheckboxListTile),
      );
      await tester.tap(geometryTile);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pumpAndSettle();

      // Failure surfaces; the buggy fire-and-forget path showed
      // "Dependencies updated" here.
      expect(find.textContaining('Failed to update dependencies'),
          findsOneWidget);
      expect(find.text('Dependencies updated'), findsNothing);
      // Primary write persisted, downstream write did not.
      expect(fakeDepRepo.stored('t-1')?.prerequisites, contains('t-2'));
      expect(fakeDepRepo.stored('t-2')?.downstreamTopics ?? <String>[],
          isNot(contains('t-1')));
      // The reloaded list reflects the persisted graph.
      expect(find.text('1 prerequisite'), findsWidgets);
    });

    testWidgets('delete topic removes dependency record, scrubs refs and reparents children (#509)',
        (tester) async {
      fakeTopicRepo.seedAll([
        Topic(
          id: 'grand-1',
          subjectId: 'sub-1',
          title: 'Grandparent',
          description: 'Desc',
          syllabusText: 'Syllabus',
          childTopicIds: ['t-1'],
        ),
        Topic(
          id: 't-1',
          subjectId: 'sub-1',
          title: 'Algebra',
          description: 'Desc',
          syllabusText: 'Syllabus',
          parentId: 'grand-1',
        ),
        Topic(
          id: 'child-1',
          subjectId: 'sub-1',
          title: 'Child',
          description: 'Desc',
          syllabusText: 'Syllabus',
          parentId: 't-1',
        ),
        Topic(
          id: 't-2',
          subjectId: 'sub-1',
          title: 'Geometry',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
      ]);
      fakeDepRepo.seed(TopicDependency(
        topicId: 't-1',
        prerequisites: ['t-2'],
        downstreamTopics: ['t-2'],
      ));
      fakeDepRepo.seed(TopicDependency(
        topicId: 't-2',
        prerequisites: ['t-1'],
        downstreamTopics: ['t-1'],
        parentTopicId: 't-1',
      ));
      fakeSubjectRepo.seed(
          Subject(id: 'sub-1', name: 'Math', topicIds: [
        'grand-1',
        't-1',
        'child-1',
        't-2',
      ]));

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      // Delete Algebra (second topic): its popup menu.
      await tester.tap(find.byType(PopupMenuButton<String>).at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Topic deleted'), findsOneWidget);
      expect(fakeTopicRepo.hasKey('t-1'), isFalse);
      // Own dependency record removed via the new delete().
      expect(fakeDepRepo.deleteCalls, contains('t-1'));
      expect(fakeDepRepo.hasRow('t-1'), isFalse);
      // Other topics no longer reference the deleted topic.
      expect(fakeDepRepo.stored('t-2')?.prerequisites, isNot(contains('t-1')));
      expect(
          fakeDepRepo.stored('t-2')?.downstreamTopics, isNot(contains('t-1')));
      expect(fakeDepRepo.stored('t-2')?.parentTopicId, 'grand-1');
      // Child reparented to the deleted topic's parent, none dangling.
      final child = await fakeTopicRepo.get('child-1');
      expect(child.data?.parentId, 'grand-1');
      final grand = await fakeTopicRepo.get('grand-1');
      expect(grand.data?.childTopicIds, isNot(contains('t-1')));
      final subject = await fakeSubjectRepo.get('sub-1');
      expect(subject.data?.topicIds, isNot(contains('t-1')));
    });

    testWidgets('delete topic reparents children to root when deleted topic had no parent (#509)',
        (tester) async {
      fakeTopicRepo.seedAll([
        Topic(
          id: 't-1',
          subjectId: 'sub-1',
          title: 'Algebra',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
        Topic(
          id: 'child-1',
          subjectId: 'sub-1',
          title: 'Child',
          description: 'Desc',
          syllabusText: 'Syllabus',
          parentId: 't-1',
        ),
      ]);
      fakeDepRepo.seed(TopicDependency(topicId: 't-1'));
      fakeDepRepo.seed(TopicDependency(
        topicId: 'child-1',
        parentTopicId: 't-1',
      ));

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('Topic deleted'), findsOneWidget);
      final child = await fakeTopicRepo.get('child-1');
      expect(child.data?.parentId, isNull);
      expect(fakeDepRepo.stored('child-1')?.parentTopicId, isNull);
      expect(fakeDepRepo.hasRow('t-1'), isFalse);
    });

    testWidgets('delete topic reports failure when dependency cleanup fails (#509)',
        (tester) async {
      fakeTopicRepo.seed(Topic(
        id: 't-1',
        subjectId: 'sub-1',
        title: 'Algebra',
        description: 'Desc',
        syllabusText: 'Syllabus',
      ));
      fakeDepRepo.seed(TopicDependency(topicId: 't-1'));
      fakeDepRepo.deleteReturnsFailure = true;

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Failed to delete topic'), findsOneWidget);
      expect(find.text('Topic deleted'), findsNothing);
      expect(fakeDepRepo.deleteCalls, ['t-1']);
      // Subject unlink was not reached after the failed cleanup.
      expect(fakeSubjectRepo.removeTopicCalls, isEmpty);
    });

    testWidgets('disposing the tab during a pending save does not throw (#1691)',
        (tester) async {
      fakeTopicRepo.seed(Topic(
        id: 't-1',
        subjectId: 'sub-1',
        title: 'Algebra',
        description: 'Desc',
        syllabusText: 'Syllabus',
      ));

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit Topic'));
      await tester.pumpAndSettle();

      // Start a save that stays in flight...
      final gate = Completer<void>();
      fakeTopicRepo.createGate = gate;
      await tester.enterText(find.byType(TextField).first, 'Algebra II');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Save'));
      await tester.pump();

      // ...and leave the tab before it completes.
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pump();

      // Completing the save reloads the topics; on the disposed tab that
      // must be a no-op instead of setState-after-dispose.
      gate.complete();
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      // The pending save itself still completed.
      expect((await fakeTopicRepo.get('t-1')).data?.title, 'Algebra II');
    });

    testWidgets('reorder drag handle is a labeled button (#3494)',
        (tester) async {
      final semantics = tester.ensureSemantics();
      fakeTopicRepo.seed(Topic(
        id: 't-1',
        subjectId: 'sub-1',
        title: 'Algebra',
        description: 'Desc',
        syllabusText: 'Syllabus',
      ));

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      // The drag handle must be announced with a name and a button role,
      // not as a bare 24dp icon only reachable by pointer drag.
      final handleNode = tester.getSemantics(find.byIcon(Icons.drag_handle));
      expect(handleNode.label, contains('Reorder topic'));
      expect(handleNode.getSemanticsData().flagsCollection.isButton, isTrue);

      semantics.dispose();
    });

    testWidgets('move-up menu action reorders and persists topics (#3494)',
        (tester) async {
      fakeTopicRepo.seedAll([
        Topic(
          id: 't-1',
          subjectId: 'sub-1',
          title: 'Algebra',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
        Topic(
          id: 't-2',
          subjectId: 'sub-1',
          title: 'Geometry',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
        Topic(
          id: 't-3',
          subjectId: 'sub-1',
          title: 'Calculus',
          description: 'Desc',
          syllabusText: 'Syllabus',
        ),
      ]);

      await tester.pumpWidget(_buildTestApp(
        topicRepo: fakeTopicRepo,
        subjectRepo: fakeSubjectRepo,
        depRepo: fakeDepRepo,
      ));
      await tester.pumpAndSettle();

      // Open the second row's menu and move it above the first.
      await tester.tap(find.byType(PopupMenuButton<String>).at(1));
      await tester.pumpAndSettle();
      expect(find.text('Move up'), findsOneWidget);
      expect(find.text('Move down'), findsOneWidget);
      await tester.tap(find.text('Move up'));
      await tester.pumpAndSettle();

      final persisted = (await fakeTopicRepo.getAll()).data!.toList()
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      expect(persisted.map((t) => t.id).toList(), ['t-2', 't-1', 't-3']);
      expect(persisted.map((t) => t.sortOrder).toList(), [0, 1, 2]);

      // On-screen order follows the persisted order.
      expect(
        tester.getTopLeft(find.text('Geometry')).dy,
        lessThan(tester.getTopLeft(find.text('Algebra')).dy),
      );
    });
  });
}
