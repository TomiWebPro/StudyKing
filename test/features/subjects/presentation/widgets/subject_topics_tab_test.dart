import 'package:flutter/material.dart';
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
import 'package:studyking/features/subjects/presentation/dialogs/topic_edit_dialog.dart';
import 'package:studyking/features/subjects/presentation/dialogs/topic_dependency_dialog.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
import 'package:studyking/features/practice/data/repositories/topic_dependency_repository.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show topicDependencyRepositoryProvider;
import '../../../../helpers/navigator_observer_helper.dart';

class _FakeTopicRepository extends TopicRepository {
  final Map<String, Topic> _storage = {};
  bool throwOnGetBySubject = false;
  bool throwOnCreate = false;
  bool throwOnDelete = false;
  bool createReturnsFailure = false;
  bool deleteReturnsFailure = false;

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
    if (throwOnCreate) throw Exception('Create failed');
    if (createReturnsFailure) return Result.failure('write failed');
    _storage[topic.id] = topic;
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
    if (throwOnAddTopic) return Result.failure('Add topic failed');
    addTopicCalls.add(topicId);
    final subject = _storage[subjectId];
    // Mirror SubjectRepository: re-adding a linked topic is a no-op.
    if (subject != null && !subject.topicIds.contains(topicId)) {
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
  bool updateReturnsFailure = false;
  bool getAllReturnsFailure = false;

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
    if (updateReturnsFailure) return Result.failure('write failed');
    _storage[dependency.topicId] = dependency;
    return Result.success(null);
  }

  @override
  Future<Result<List<TopicDependency>>> getAllDependencies() async {
    if (getAllReturnsFailure) return Result.failure('read failed');
    return Result.success(_storage.values.toList());
  }
}

Widget _buildTestApp({
  required _FakeTopicRepository topicRepo,
  required _FakeSubjectRepository subjectRepo,
  _FakeTopicDependencyRepository? depRepo,
  NavigatorObserver? observer,
}) {
  return ProviderScope(
    overrides: [
      topicRepositoryProvider.overrideWithValue(topicRepo),
      subjectsRepositoryProvider.overrideWith(() {
        return _FakeSubjectsRepositoryNotifier(subjectRepo);
      }),
      if (depRepo != null)
        topicDependencyRepositoryProvider.overrideWithValue(depRepo),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SubjectTopicsTab(subjectId: 'sub-1'),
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

      expect(fakeTopicRepo.hasKey('t-1'), isFalse);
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
      // Unlink runs before delete, so the failed delete rolls the subject
      // link back: the topic stays persisted and linked to the subject.
      expect(fakeTopicRepo.hasKey('t-1'), isTrue);
      final subject = await fakeSubjectRepo.get('sub-1');
      expect(subject.data?.topicIds, contains('t-1'));
      expect(fakeSubjectRepo.removeTopicCalls, ['t-1']);
      expect(fakeSubjectRepo.addTopicCalls, ['t-1']);
    });

    testWidgets('delete topic shows failure snackbar and keeps topic intact when unlink fails',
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
      fakeSubjectRepo.seed(
          Subject(id: 'sub-1', name: 'Math', topicIds: ['t-1', 't-2']));
      fakeSubjectRepo.removeTopicReturnsFailure = true;
      fakeDepRepo.seed(TopicDependency(
        topicId: 't-2',
        prerequisites: ['t-1'],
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

      // Failure is surfaced, not masked as success.
      expect(find.textContaining('Failed to delete topic'), findsOneWidget);
      expect(find.text('Topic deleted'), findsNothing);
      // No dangling id: the topic is still persisted and still linked to
      // the subject, and its dependency rows were rolled back.
      expect(fakeTopicRepo.hasKey('t-1'), isTrue);
      final subject = await fakeSubjectRepo.get('sub-1');
      expect(subject.data?.topicIds, contains('t-1'));
      expect(fakeSubjectRepo.removeTopicCalls, ['t-1']);
      expect(fakeSubjectRepo.addTopicCalls, isEmpty);
      expect(fakeDepRepo.stored('t-2')?.prerequisites, contains('t-1'));
      expect(find.text('Algebra'), findsOneWidget);
    });

    testWidgets('delete topic aborts before unlink when dependency update fails',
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
      fakeSubjectRepo.seed(
          Subject(id: 'sub-1', name: 'Math', topicIds: ['t-1', 't-2']));
      fakeDepRepo.seed(TopicDependency(
        topicId: 't-2',
        prerequisites: ['t-1'],
      ));
      fakeDepRepo.updateReturnsFailure = true;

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

      // The dependency failure is propagated, not dropped as success.
      expect(find.textContaining('Failed to delete topic'), findsOneWidget);
      expect(find.text('Topic deleted'), findsNothing);
      // Nothing was unlinked or deleted; the dependency row is unchanged.
      expect(fakeTopicRepo.hasKey('t-1'), isTrue);
      final subject = await fakeSubjectRepo.get('sub-1');
      expect(subject.data?.topicIds, contains('t-1'));
      expect(fakeSubjectRepo.removeTopicCalls, isEmpty);
      expect(fakeDepRepo.stored('t-2')?.prerequisites, contains('t-1'));
    });

    testWidgets('delete topic aborts before unlink when dependency load fails',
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
      fakeDepRepo.getAllReturnsFailure = true;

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
      expect(fakeTopicRepo.hasKey('t-1'), isTrue);
      final subject = await fakeSubjectRepo.get('sub-1');
      expect(subject.data?.topicIds, contains('t-1'));
      expect(fakeSubjectRepo.removeTopicCalls, isEmpty);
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
  });
}
