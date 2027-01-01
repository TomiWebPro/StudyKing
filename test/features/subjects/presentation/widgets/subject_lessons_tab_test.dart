import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/widgets/error_retry_widget.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/data/models/lesson_model.dart';
import 'package:studyking/features/lessons/data/repositories/lesson_repository.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/lessons/providers/lesson_providers.dart';
import 'package:studyking/features/subjects/presentation/widgets/subject_lessons_tab.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/navigator_observer_helper.dart';

class _FakeLessonRepository extends LessonRepository {
  final List<Lesson> _lessons;
  final bool shouldThrow;
  int failuresRemaining;
  int getAllCalls = 0;
  int getBySubjectCalls = 0;
  final List<String> requestedSubjectIds = [];

  _FakeLessonRepository(
    this._lessons, {
    this.shouldThrow = false,
    this.failuresRemaining = 0,
  });

  void addLesson(Lesson lesson) => _lessons.add(lesson);

  @override
  Future<Result<List<Lesson>>> getAll() async {
    getAllCalls++;
    if (shouldThrow) throw Exception('test error');
    return Result.success(_lessons);
  }

  @override
  Future<Result<List<Lesson>>> getBySubject(String subjectId) async {
    getBySubjectCalls++;
    requestedSubjectIds.add(subjectId);
    if (shouldThrow) throw Exception('test error');
    if (failuresRemaining > 0) {
      failuresRemaining--;
      return Result.failure('Hive read failed');
    }
    return Result.success(
      _lessons.where((l) => l.subjectId == subjectId).toList(),
    );
  }
}

class _FakeTopicRepository extends TopicRepository {
  final List<Topic> topics;

  _FakeTopicRepository(this.topics);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<Topic?>> get(String id) async {
    return Result.success(topics.where((t) => t.id == id).firstOrNull);
  }
}

Lesson _lesson({
  required String id,
  required String subjectId,
  required String title,
  int blockCount = 0,
}) {
  return Lesson(
    id: id,
    subjectId: subjectId,
    title: title,
    topicId: 'topic-1',
    blocks: List.generate(
      blockCount,
      (i) => LessonBlock(
        id: 'block-$id-$i',
        subjectId: subjectId,
        lessonId: id,
        type: LessonBlockType.text,
        content: 'content-$i',
      ),
    ),
    createdAt: DateTime(2024, 1, 1),
  );
}

Widget _buildTestApp(Widget child) {
  return ProviderScope(
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  group('SubjectLessonsTab', () {
    const testSubjectId = 'subject-1';

    testWidgets('shows loading indicator initially', (tester) async {
      final repo = _FakeLessonRepository([]);
      await tester.pumpWidget(
        _buildTestApp(
          SubjectLessonsTab(subjectId: testSubjectId, lessonRepository: repo),
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('shows empty state when no lessons', (tester) async {
      final repo = _FakeLessonRepository([]);
      await tester.pumpWidget(
        _buildTestApp(
          SubjectLessonsTab(subjectId: testSubjectId, lessonRepository: repo),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No lessons yet'), findsOneWidget);
      expect(
        find.text('Start learning by creating topics and questions'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.book_outlined), findsOneWidget);
    });

    testWidgets('shows retry state, not empty state, when repository throws', (
      tester,
    ) async {
      final repo = _FakeLessonRepository([], shouldThrow: true);
      await tester.pumpWidget(
        _buildTestApp(
          SubjectLessonsTab(subjectId: testSubjectId, lessonRepository: repo),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ErrorRetryWidget), findsOneWidget);
      expect(find.text('No lessons yet'), findsNothing);
    });

    testWidgets('shows retry state when the read fails with a Result failure', (
      tester,
    ) async {
      final repo = _FakeLessonRepository([], failuresRemaining: 1);
      await tester.pumpWidget(
        _buildTestApp(
          SubjectLessonsTab(subjectId: testSubjectId, lessonRepository: repo),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ErrorRetryWidget), findsOneWidget);
      expect(find.text('No lessons yet'), findsNothing);
    });

    testWidgets('retry re-reads and shows lessons after a failed read', (
      tester,
    ) async {
      final repo = _FakeLessonRepository([
        _lesson(id: 'l1', subjectId: testSubjectId, title: 'Algebra'),
      ], failuresRemaining: 1);
      await tester.pumpWidget(
        _buildTestApp(
          SubjectLessonsTab(subjectId: testSubjectId, lessonRepository: repo),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ErrorRetryWidget), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(repo.getBySubjectCalls, 2);
      expect(find.text('Algebra'), findsOneWidget);
      expect(find.byType(ErrorRetryWidget), findsNothing);
    });

    testWidgets('reloads lessons after returning from lesson detail', (
      tester,
    ) async {
      final repo = _FakeLessonRepository([
        _lesson(id: 'l1', subjectId: testSubjectId, title: 'Algebra'),
      ]);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            onGenerateRoute: (settings) {
              if (settings.name == AppRoutes.lessonDetail) {
                return MaterialPageRoute(
                  builder: (_) =>
                      const Scaffold(body: Text('Lesson Detail Page')),
                  settings: settings,
                );
              }
              return null;
            },
            home: Scaffold(
              body: SubjectLessonsTab(
                subjectId: testSubjectId,
                lessonRepository: repo,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Geometry'), findsNothing);

      await tester.tap(find.text('Algebra'));
      await tester.pumpAndSettle();
      expect(find.text('Lesson Detail Page'), findsOneWidget);

      // A lesson is created while the detail route is open.
      repo.addLesson(
        _lesson(id: 'l2', subjectId: testSubjectId, title: 'Geometry'),
      );

      Navigator.of(tester.element(find.text('Lesson Detail Page'))).pop();
      await tester.pumpAndSettle();

      expect(repo.getBySubjectCalls, 2);
      expect(find.text('Geometry'), findsOneWidget);
      expect(find.text('Algebra'), findsOneWidget);
    });

    testWidgets('shows lesson card with title', (tester) async {
      final repo = _FakeLessonRepository([
        _lesson(id: 'l1', subjectId: testSubjectId, title: 'Algebra Basics'),
      ]);
      await tester.pumpWidget(
        _buildTestApp(
          SubjectLessonsTab(subjectId: testSubjectId, lessonRepository: repo),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Algebra Basics'), findsOneWidget);
      expect(find.byType(ListView), findsOneWidget);
    });

    testWidgets('shows blocks count in subtitle', (tester) async {
      final repo = _FakeLessonRepository([
        _lesson(
          id: 'l1',
          subjectId: testSubjectId,
          title: 'Algebra',
          blockCount: 3,
        ),
      ]);
      await tester.pumpWidget(
        _buildTestApp(
          SubjectLessonsTab(subjectId: testSubjectId, lessonRepository: repo),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('3 blocks'), findsOneWidget);
    });

    testWidgets('shows singular blocks count for single block', (tester) async {
      final repo = _FakeLessonRepository([
        _lesson(
          id: 'l1',
          subjectId: testSubjectId,
          title: 'Algebra',
          blockCount: 1,
        ),
      ]);
      await tester.pumpWidget(
        _buildTestApp(
          SubjectLessonsTab(subjectId: testSubjectId, lessonRepository: repo),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1 block'), findsOneWidget);
    });

    testWidgets('shows book icon and chevron on lesson cards', (tester) async {
      final repo = _FakeLessonRepository([
        _lesson(id: 'l1', subjectId: testSubjectId, title: 'Algebra'),
      ]);
      await tester.pumpWidget(
        _buildTestApp(
          SubjectLessonsTab(subjectId: testSubjectId, lessonRepository: repo),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.book), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    });

    testWidgets('renders multiple lessons', (tester) async {
      final repo = _FakeLessonRepository([
        _lesson(id: 'l1', subjectId: testSubjectId, title: 'Algebra'),
        _lesson(id: 'l2', subjectId: testSubjectId, title: 'Geometry'),
        _lesson(id: 'l3', subjectId: testSubjectId, title: 'Calculus'),
      ]);
      await tester.pumpWidget(
        _buildTestApp(
          SubjectLessonsTab(subjectId: testSubjectId, lessonRepository: repo),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Algebra'), findsOneWidget);
      expect(find.text('Geometry'), findsOneWidget);
      expect(find.text('Calculus'), findsOneWidget);
      expect(find.byType(Card), findsNWidgets(3));
    });

    testWidgets('reads lessons for the tab subject via getBySubject', (
      tester,
    ) async {
      final repo = _FakeLessonRepository([
        _lesson(id: 'l1', subjectId: testSubjectId, title: 'Correct Subject'),
        _lesson(id: 'l2', subjectId: 'other-subject', title: 'Wrong Subject'),
      ]);
      await tester.pumpWidget(
        _buildTestApp(
          SubjectLessonsTab(subjectId: testSubjectId, lessonRepository: repo),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Correct Subject'), findsOneWidget);
      expect(find.text('Wrong Subject'), findsNothing);
      expect(repo.requestedSubjectIds, [testSubjectId]);
    });

    testWidgets('navigates to lesson detail on tap', (tester) async {
      final repo = _FakeLessonRepository([
        _lesson(id: 'l1', subjectId: testSubjectId, title: 'Algebra'),
      ]);

      final observer = TestNavigatorObserver();
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            navigatorObservers: [observer],
            onGenerateRoute: (settings) {
              if (settings.name == '/lesson-detail') {
                return MaterialPageRoute(
                  builder: (_) =>
                      const Scaffold(body: Text('Lesson Detail Page')),
                  settings: settings,
                );
              }
              return null;
            },
            home: Scaffold(
              body: SubjectLessonsTab(
                subjectId: testSubjectId,
                lessonRepository: repo,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Algebra'));
      await tester.pumpAndSettle();

      expect(observer.pushedRoutes, hasLength(2));
      expect(observer.pushedRoutes.last.settings.name, '/lesson-detail');
    });

    testWidgets('does not show lessons from other subjects', (tester) async {
      final repo = _FakeLessonRepository([
        _lesson(id: 'l1', subjectId: 'other', title: 'Other Lesson'),
      ]);
      await tester.pumpWidget(
        _buildTestApp(
          SubjectLessonsTab(subjectId: testSubjectId, lessonRepository: repo),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No lessons yet'), findsOneWidget);
    });

    testWidgets(
      'navigates to lesson detail with the topic title, not the lesson title',
      (tester) async {
        final repo = _FakeLessonRepository([
          _lesson(id: 'l1', subjectId: testSubjectId, title: 'Algebra Basics'),
        ]);
        final topicRepo = _FakeTopicRepository([
          Topic(
            id: 'topic-1',
            subjectId: testSubjectId,
            title: 'Atomic Structure',
            description: '',
            syllabusText: '',
          ),
        ]);

        LessonDetailArgs? capturedArgs;
        final observer = TestNavigatorObserver();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              topicRepositoryProvider.overrideWithValue(topicRepo),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              navigatorObservers: [observer],
              onGenerateRoute: (settings) {
                if (settings.name == AppRoutes.lessonDetail) {
                  capturedArgs = settings.arguments as LessonDetailArgs;
                  return MaterialPageRoute(
                    builder: (_) =>
                        const Scaffold(body: Text('Lesson Detail Page')),
                    settings: settings,
                  );
                }
                return null;
              },
              home: Scaffold(
                body: SubjectLessonsTab(
                  subjectId: testSubjectId,
                  lessonRepository: repo,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Algebra Basics'));
        await tester.pumpAndSettle();

        expect(observer.pushedRoutes, hasLength(2));
        expect(capturedArgs, isNotNull);
        expect(capturedArgs!.lessonId, 'l1');
        expect(capturedArgs!.topicId, 'topic-1');
        expect(capturedArgs!.subjectId, testSubjectId);
        // #2598: the tutor receives the topic title; the lesson title is
        // only the lesson's own name.
        expect(capturedArgs!.topicTitle, 'Atomic Structure');
      },
    );

    testWidgets('shows "0 blocks" for lesson with no blocks', (tester) async {
      final repo = _FakeLessonRepository([
        _lesson(
          id: 'l1',
          subjectId: testSubjectId,
          title: 'Empty Lesson',
          blockCount: 0,
        ),
      ]);
      await tester.pumpWidget(
        _buildTestApp(
          SubjectLessonsTab(subjectId: testSubjectId, lessonRepository: repo),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('0 blocks'), findsOneWidget);
    });

    testWidgets('works with lessonRepository from provider override', (
      tester,
    ) async {
      final repo = _FakeLessonRepository([
        _lesson(id: 'l1', subjectId: testSubjectId, title: 'Provider Lesson'),
      ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [lessonRepositoryProvider.overrideWithValue(repo)],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: SubjectLessonsTab(subjectId: testSubjectId)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Provider Lesson'), findsOneWidget);
    });

    testWidgets('renders lesson card with chevron and book icon', (
      tester,
    ) async {
      final repo = _FakeLessonRepository([
        _lesson(
          id: 'l1',
          subjectId: testSubjectId,
          title: 'Test Lesson',
          blockCount: 2,
        ),
      ]);
      await tester.pumpWidget(
        _buildTestApp(
          SubjectLessonsTab(subjectId: testSubjectId, lessonRepository: repo),
        ),
      );
      await tester.pumpAndSettle();

      final card = tester.widget<Card>(find.byType(Card).first);
      expect(card.margin, isNotNull);
    });

    testWidgets('renders multiple lessons each in a card', (tester) async {
      final repo = _FakeLessonRepository([
        _lesson(
          id: 'l1',
          subjectId: testSubjectId,
          title: 'Lesson A',
          blockCount: 1,
        ),
        _lesson(
          id: 'l2',
          subjectId: testSubjectId,
          title: 'Lesson B',
          blockCount: 2,
        ),
        _lesson(
          id: 'l3',
          subjectId: testSubjectId,
          title: 'Lesson C',
          blockCount: 3,
        ),
      ]);
      await tester.pumpWidget(
        _buildTestApp(
          SubjectLessonsTab(subjectId: testSubjectId, lessonRepository: repo),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(Card), findsNWidgets(3));
      expect(find.text('Lesson A'), findsOneWidget);
      expect(find.text('Lesson B'), findsOneWidget);
      expect(find.text('Lesson C'), findsOneWidget);
    });

    testWidgets('lesson title uses bold font weight', (tester) async {
      final repo = _FakeLessonRepository([
        _lesson(id: 'l1', subjectId: testSubjectId, title: 'Bold Title'),
      ]);
      await tester.pumpWidget(
        _buildTestApp(
          SubjectLessonsTab(subjectId: testSubjectId, lessonRepository: repo),
        ),
      );
      await tester.pumpAndSettle();

      final titleText = tester.widget<Text>(find.text('Bold Title'));
      expect(titleText.style?.fontWeight, FontWeight.w600);
    });

    testWidgets('shows empty state when all lessons filtered out by subjectId', (
      tester,
    ) async {
      final repo = _FakeLessonRepository([
        _lesson(id: 'l1', subjectId: 'other', title: 'Other'),
      ]);
      await tester.pumpWidget(
        _buildTestApp(
          SubjectLessonsTab(subjectId: testSubjectId, lessonRepository: repo),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No lessons yet'), findsOneWidget);
      expect(find.byType(Card), findsNothing);
    });

    testWidgets('does not call getAll - reads are scoped to the subject', (
      tester,
    ) async {
      final repo = _FakeLessonRepository([
        _lesson(id: 'l1', subjectId: testSubjectId, title: 'Algebra'),
      ]);
      await tester.pumpWidget(
        _buildTestApp(
          SubjectLessonsTab(subjectId: testSubjectId, lessonRepository: repo),
        ),
      );
      await tester.pumpAndSettle();

      expect(repo.getBySubjectCalls, 1);
      expect(repo.getAllCalls, 0);
    });

    testWidgets('parent rebuild reuses the cached future (no re-read)', (
      tester,
    ) async {
      final repo = _FakeLessonRepository([
        _lesson(id: 'l1', subjectId: testSubjectId, title: 'Algebra'),
      ]);
      late StateSetter rebuildParent;

      await tester.pumpWidget(
        _buildTestApp(
          StatefulBuilder(
            builder: (context, setState) {
              rebuildParent = setState;
              return SubjectLessonsTab(
                subjectId: testSubjectId,
                lessonRepository: repo,
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(repo.getBySubjectCalls, 1);
      expect(find.text('Algebra'), findsOneWidget);

      rebuildParent(() {});
      await tester.pump();

      // Same future: no loading flash and no additional Hive read.
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(repo.getBySubjectCalls, 1);
      expect(find.text('Algebra'), findsOneWidget);
    });

    testWidgets('re-reads lessons when the subject changes', (tester) async {
      final repo = _FakeLessonRepository([
        _lesson(id: 'l1', subjectId: 'subject-1', title: 'First Subject'),
        _lesson(id: 'l2', subjectId: 'subject-2', title: 'Second Subject'),
      ]);

      await tester.pumpWidget(
        _buildTestApp(
          SubjectLessonsTab(subjectId: 'subject-1', lessonRepository: repo),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('First Subject'), findsOneWidget);

      await tester.pumpWidget(
        _buildTestApp(
          SubjectLessonsTab(subjectId: 'subject-2', lessonRepository: repo),
        ),
      );
      await tester.pumpAndSettle();

      expect(repo.requestedSubjectIds, ['subject-1', 'subject-2']);
      expect(find.text('Second Subject'), findsOneWidget);
      expect(find.text('First Subject'), findsNothing);
    });
  });
}
