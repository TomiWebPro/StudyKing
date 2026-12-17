import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider;
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/presentation/widgets/syllabus_progress_card.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart'
    show topicRepositoryProvider;
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

import '../../../../helpers/navigator_observer_helper.dart';

/// Hand-written topic repository fake: the card must receive its
/// repositories from Riverpod instead of opening Hive itself (#1474).
class _FakeTopicRepo extends TopicRepository {
  _FakeTopicRepo(this._topics);

  final List<Topic> _topics;
  int getBySubjectCalls = 0;
  bool fail = false;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async {
    getBySubjectCalls++;
    if (fail) return Result.failure('topics unavailable');
    return Result.success(
      _topics.where((t) => t.subjectId == subjectId).toList(),
    );
  }
}

class _FakeMasteryService extends MasteryGraphService {
  _FakeMasteryService(this._states);

  final List<MasteryState> _states;
  int getAllCalls = 0;
  bool fail = false;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async {
    getAllCalls++;
    if (fail) return Result.failure('mastery unavailable');
    return Result.success(
      _states.where((s) => s.studentId == studentId).toList(),
    );
  }
}

/// Rebuilds its child with a fresh widget instance, like a parent setState.
class _RebuildProbe extends StatefulWidget {
  final Widget child;

  const _RebuildProbe({required this.child});

  @override
  State<_RebuildProbe> createState() => _RebuildProbeState();
}

class _RebuildProbeState extends State<_RebuildProbe> {
  int _generation = 0;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        TextButton(
          onPressed: () => setState(() => _generation++),
          child: const Text('rebuild'),
        ),
        Text('generation $_generation'),
        widget.child,
      ],
    );
  }
}

void main() {
  final goal = SyllabusGoal(
    subjectId: 'math-101',
    subjectTitle: 'Mathematics',
  );

  Widget buildApp(
    Widget widget, {
    Locale locale = const Locale('en'),
    TopicRepository? topicRepo,
    MasteryGraphService? masteryService,
    TestNavigatorObserver? observer,
  }) {
    return ProviderScope(
      overrides: [
        topicRepositoryProvider.overrideWithValue(
          topicRepo ?? _FakeTopicRepo(_seedTopics()),
        ),
        masteryGraphServiceProvider.overrideWithValue(
          masteryService ?? _FakeMasteryService(_seedMasteryStates()),
        ),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        navigatorObservers: observer != null ? [observer] : [],
        onGenerateRoute: observer == null
            ? null
            : (settings) => MaterialPageRoute<void>(
                settings: settings,
                builder: (_) => const Scaffold(body: Text('pushed-route')),
              ),
        home: Scaffold(body: widget),
      ),
    );
  }

  group('SyllabusProgressCard', () {
    testWidgets('shows loading state when no overrides provided', (tester) async {
      await tester.pumpWidget(buildApp(
        SyllabusProgressCard(
          studentId: 'student-1',
          goal: goal,
        ),
      ));

      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('shows empty state when no data', (tester) async {
      await tester.pumpWidget(buildApp(
        SyllabusProgressCard(
          studentId: 'student-1',
          goal: goal,
          masteryStatesOverride: [],
          totalTopicsOverride: 0,
        ),
      ));

      expect(find.text('No progress yet'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);
    });

    testWidgets('shows 0% progress when nothing mastered', (tester) async {
      final now = DateTime.now();
      final states = [
        MasteryState(
          studentId: 'student-1',
          topicId: 'topic-1',
          masteryLevel: MasteryLevel.novice,
          lastAttempt: now,
          lastUpdated: now,
        ),
        MasteryState(
          studentId: 'student-1',
          topicId: 'topic-2',
          masteryLevel: MasteryLevel.browsing,
          lastAttempt: now,
          lastUpdated: now,
        ),
      ];

      await tester.pumpWidget(buildApp(
        SyllabusProgressCard(
          studentId: 'student-1',
          goal: goal,
          masteryStatesOverride: states,
          totalTopicsOverride: 2,
        ),
      ));

      expect(find.text('No progress yet'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);
    });

    testWidgets('localizes the empty-progress text for the es locale',
        (tester) async {
      await tester.pumpWidget(buildApp(
        SyllabusProgressCard(
          studentId: 'student-1',
          goal: goal,
          masteryStatesOverride: [],
          totalTopicsOverride: 2,
        ),
        locale: const Locale('es'),
      ));

      expect(find.text('Sin progreso aún'), findsOneWidget);
      expect(
        find.text(
          'Aún no has practicado Mathematics. '
          'Empieza subiendo materiales o programando una lección.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('shows partial progress when some topics mastered', (tester) async {
      final now = DateTime.now();
      final states = [
        MasteryState(
          studentId: 'student-1',
          topicId: 'topic-1',
          masteryLevel: MasteryLevel.proficient,
          lastAttempt: now,
          lastUpdated: now,
        ),
        MasteryState(
          studentId: 'student-1',
          topicId: 'topic-2',
          masteryLevel: MasteryLevel.novice,
          lastAttempt: now,
          lastUpdated: now,
        ),
        MasteryState(
          studentId: 'student-1',
          topicId: 'topic-3',
          masteryLevel: MasteryLevel.expert,
          lastAttempt: now,
          lastUpdated: now,
        ),
      ];

      await tester.pumpWidget(buildApp(
        SyllabusProgressCard(
          studentId: 'student-1',
          goal: goal,
          masteryStatesOverride: states,
          totalTopicsOverride: 10,
        ),
      ));

      expect(find.textContaining('2 / 10'), findsOneWidget);
      expect(find.text('20%'), findsOneWidget);
    });

    testWidgets('shows 100% progress when all topics mastered', (tester) async {
      final now = DateTime.now();
      final states = List.generate(5, (i) => MasteryState(
        studentId: 'student-1',
        topicId: 'topic-$i',
        masteryLevel: MasteryLevel.proficient,
        lastAttempt: now,
        lastUpdated: now,
      ));

      await tester.pumpWidget(buildApp(
        SyllabusProgressCard(
          studentId: 'student-1',
          goal: goal,
          masteryStatesOverride: states,
          totalTopicsOverride: 5,
        ),
      ));

      expect(find.textContaining('5 / 5'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
    });

    testWidgets('shows subject title and syllabus label', (tester) async {
      final now = DateTime.now();
      final states = [
        MasteryState(
          studentId: 'student-1',
          topicId: 'topic-1',
          masteryLevel: MasteryLevel.novice,
          lastAttempt: now,
          lastUpdated: now,
        ),
      ];

      await tester.pumpWidget(buildApp(
        SyllabusProgressCard(
          studentId: 'student-1',
          goal: goal,
          masteryStatesOverride: states,
          totalTopicsOverride: 1,
        ),
      ));

      expect(find.text('Mathematics Syllabus'), findsOneWidget);
      expect(find.byIcon(Icons.menu_book), findsOneWidget);
    });
  });

  group('SyllabusProgressCard action chips (#971)', () {
    SyllabusProgressCard cardWithChips({required bool withTopic}) {
      final now = DateTime.now();
      return SyllabusProgressCard(
        studentId: 'student-1',
        goal: goal,
        masteryStatesOverride: withTopic
            ? [
                MasteryState(
                  studentId: 'student-1',
                  topicId: 'topic-1',
                  masteryLevel: MasteryLevel.novice,
                  lastAttempt: now,
                  lastUpdated: now,
                ),
              ]
            : const [],
        totalTopicsOverride: 2,
      );
    }

    testWidgets('Upload materials chip navigates to the upload route',
        (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(
        buildApp(cardWithChips(withTopic: true),
            observer: observer),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Upload Materials'));
      await tester.pumpAndSettle();

      expect(observer.pushedRoutes.last.settings.name, AppRoutes.upload);
      expect(observer.pushedRoutes.last.settings.arguments, 'math-101');
    });

    testWidgets('Practice questions chip navigates to practice session',
        (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(
        buildApp(cardWithChips(withTopic: true),
            observer: observer),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Practice Questions'));
      await tester.pumpAndSettle();

      expect(
        observer.pushedRoutes.last.settings.name,
        AppRoutes.practiceSession,
      );
      final args = observer.pushedRoutes.last.settings.arguments
          as PracticeSessionArgs;
      expect(args.subjectId, 'math-101');
    });

    testWidgets('Start lesson chip navigates to the tutor for the topic',
        (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(
        buildApp(cardWithChips(withTopic: true),
            observer: observer),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Start Lesson'));
      await tester.pumpAndSettle();

      expect(observer.pushedRoutes.last.settings.name, AppRoutes.tutor);
      final args =
          observer.pushedRoutes.last.settings.arguments as TutorArgs;
      expect(args.topicId, 'topic-1');
      expect(args.subjectId, 'math-101');
    });

    testWidgets(
        'Start lesson chip is disabled (not a dead handler) when no topic '
        'is known, while upload/practice stay enabled', (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(
        buildApp(cardWithChips(withTopic: false),
            observer: observer),
      );
      await tester.pumpAndSettle();

      ActionChip chipFor(String label) => tester.widget<ActionChip>(
            find.ancestor(
              of: find.text(label),
              matching: find.byType(ActionChip),
            ),
          );

      expect(chipFor('Start Lesson').onPressed, isNull);
      expect(chipFor('Upload Materials').onPressed, isNotNull);
      expect(chipFor('Practice Questions').onPressed, isNotNull);
    });
  });

  group('SyllabusProgressCard._loadProgress subject scoping', () {
    testWidgets(
        'counts only this subject\'s mastered topics so progress never exceeds 100%',
        (tester) async {
      await tester.pumpWidget(buildApp(
        SyllabusProgressCard(
          studentId: 'student-1',
          goal: goal,
        ),
      ));
      await tester.pumpAndSettle();

      // Math has 2 topics, 1 of them proficient. The 2 proficient
      // physics topics must not be counted against math's total.
      expect(find.textContaining('1 / 2'), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);
      expect(find.textContaining('3 / 2'), findsNothing);
      expect(find.text('150%'), findsNothing);

      final indicator = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(indicator.value, lessThanOrEqualTo(1.0));
    });

    testWidgets('shows 100% when every topic of the subject is mastered',
        (tester) async {
      await tester.pumpWidget(buildApp(
        SyllabusProgressCard(
          studentId: 'student-1',
          goal: const SyllabusGoal(
            subjectId: 'chem-101',
            subjectTitle: 'Chemistry',
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.textContaining('1 / 1'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);

      final indicator = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(indicator.value, 1.0);
    });

    testWidgets('does not count another student\'s mastery states',
        (tester) async {
      // student-2 has a proficient state on math-t2; the card is for
      // student-2, who only mastered math-t2 (not student-1's math-t1).
      await tester.pumpWidget(buildApp(
        SyllabusProgressCard(
          studentId: 'student-2',
          goal: goal,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.textContaining('1 / 2'), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);
      expect(find.textContaining('2 / 2'), findsNothing);
      expect(find.text('100%'), findsNothing);
    });
  });

  group('SyllabusProgressCard cached reads (#1474)', () {
    testWidgets('a parent rebuild does not re-run topic/mastery queries',
        (tester) async {
      final topicRepo = _FakeTopicRepo(_seedTopics());
      final masteryService = _FakeMasteryService(_seedMasteryStates());

      await tester.pumpWidget(buildApp(
        _RebuildProbe(
          child: SyllabusProgressCard(studentId: 'student-1', goal: goal),
        ),
        topicRepo: topicRepo,
        masteryService: masteryService,
      ));
      await tester.pumpAndSettle();

      expect(find.text('generation 0'), findsOneWidget);
      expect(topicRepo.getBySubjectCalls, 1);
      expect(masteryService.getAllCalls, 1);

      await tester.tap(find.text('rebuild'));
      await tester.pumpAndSettle();

      expect(find.text('generation 1'), findsOneWidget);
      expect(topicRepo.getBySubjectCalls, 1);
      expect(masteryService.getAllCalls, 1);
    });

    testWidgets('read failures show an error with retry instead of 0%',
        (tester) async {
      final topicRepo = _FakeTopicRepo(_seedTopics())..fail = true;
      final masteryService = _FakeMasteryService(_seedMasteryStates());

      await tester.pumpWidget(buildApp(
        SyllabusProgressCard(studentId: 'student-1', goal: goal),
        topicRepo: topicRepo,
        masteryService: masteryService,
      ));
      await tester.pumpAndSettle();

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('0%'), findsNothing);

      topicRepo.fail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('50%'), findsOneWidget);
      expect(find.text('Something went wrong'), findsNothing);
      expect(topicRepo.getBySubjectCalls, 2);
    });
  });
}

List<Topic> _seedTopics() {
  return [
    Topic(
      id: 'math-t1',
      subjectId: 'math-101',
      title: 'Algebra',
      description: 'Algebra',
      syllabusText: '',
    ),
    Topic(
      id: 'math-t2',
      subjectId: 'math-101',
      title: 'Geometry',
      description: 'Geometry',
      syllabusText: '',
    ),
    Topic(
      id: 'phys-t1',
      subjectId: 'phys-101',
      title: 'Mechanics',
      description: 'Mechanics',
      syllabusText: '',
    ),
    Topic(
      id: 'phys-t2',
      subjectId: 'phys-101',
      title: 'Thermodynamics',
      description: 'Thermodynamics',
      syllabusText: '',
    ),
    Topic(
      id: 'phys-t3',
      subjectId: 'phys-101',
      title: 'Optics',
      description: 'Optics',
      syllabusText: '',
    ),
    Topic(
      id: 'chem-t1',
      subjectId: 'chem-101',
      title: 'Stoichiometry',
      description: 'Stoichiometry',
      syllabusText: '',
    ),
  ];
}

List<MasteryState> _seedMasteryStates() {
  final now = DateTime(2026, 5, 12);
  return [
    // student-1: one proficient math topic, two proficient physics topics,
    // one proficient chemistry topic.
    MasteryState(
      studentId: 'student-1',
      topicId: 'math-t1',
      masteryLevel: MasteryLevel.proficient,
      lastAttempt: now,
      lastUpdated: now,
    ),
    MasteryState(
      studentId: 'student-1',
      topicId: 'phys-t1',
      masteryLevel: MasteryLevel.proficient,
      lastAttempt: now,
      lastUpdated: now,
    ),
    MasteryState(
      studentId: 'student-1',
      topicId: 'phys-t2',
      masteryLevel: MasteryLevel.expert,
      lastAttempt: now,
      lastUpdated: now,
    ),
    MasteryState(
      studentId: 'student-1',
      topicId: 'chem-t1',
      masteryLevel: MasteryLevel.proficient,
      lastAttempt: now,
      lastUpdated: now,
    ),
    // student-2: proficient on a math topic (must stay scoped to student-2).
    MasteryState(
      studentId: 'student-2',
      topicId: 'math-t2',
      masteryLevel: MasteryLevel.proficient,
      lastAttempt: now,
      lastUpdated: now,
    ),
  ];
}
