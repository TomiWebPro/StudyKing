import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/practice/data/repositories/mastery_graph_repository.dart';
import 'package:studyking/features/planner/presentation/widgets/syllabus_progress_card.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

import '../../../../helpers/navigator_observer_helper.dart';

void main() {
  final goal = SyllabusGoal(
    subjectId: 'math-101',
    subjectTitle: 'Mathematics',
  );

  Widget buildApp(Widget widget, {Locale locale = const Locale('en')}) {
    return MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: Scaffold(body: widget),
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
          'Aún no ha practicado Mathematics. '
          'Empiece subiendo materiales o programando una lección.',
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

      expect(find.text('Mathematics syllabus'), findsOneWidget);
      expect(find.byIcon(Icons.menu_book), findsOneWidget);
    });

    testWidgets(
        'embedded renders no inner Card and no repeated subject header',
        (tester) async {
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
      ];

      await tester.pumpWidget(buildApp(
        SyllabusProgressCard(
          studentId: 'student-1',
          goal: goal,
          embedded: true,
          masteryStatesOverride: states,
          totalTopicsOverride: 2,
        ),
      ));

      // The parent provides the card surface and padding: no nested Card.
      expect(find.byType(Card), findsNothing);
      expect(find.text('Mathematics syllabus'), findsNothing);
      // Icon, mastered count and percent stay visible.
      expect(find.byIcon(Icons.menu_book), findsOneWidget);
      expect(find.textContaining('1 / 2'), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
    });

    testWidgets('falls back to the bare syllabus label without a subject',
        (tester) async {
      await tester.pumpWidget(buildApp(
        SyllabusProgressCard(
          studentId: 'student-1',
          goal: const SyllabusGoal(subjectId: 'math-101', subjectTitle: ''),
          masteryStatesOverride: const [],
          totalTopicsOverride: 1,
        ),
      ));

      expect(find.text('Syllabus'), findsOneWidget);
    });

    testWidgets('localizes the subject syllabus title at 375px and 2.0x (#246)',
        (tester) async {
      tester.view.physicalSize = const Size(375, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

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

      for (final (locale, subject, expected) in [
        (const Locale('en'), 'Physics', 'Physics syllabus'),
        (const Locale('es'), 'Física', 'Plan de estudios de Física'),
      ]) {
        await tester.pumpWidget(buildApp(
          Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(2.0),
              ),
              child: SyllabusProgressCard(
                studentId: 'student-1',
                goal: SyllabusGoal(subjectId: 'subj-1', subjectTitle: subject),
                masteryStatesOverride: states,
                totalTopicsOverride: 1,
              ),
            ),
          ),
          locale: locale,
        ));
        await tester.pumpAndSettle();

        final title = find.text(expected);
        expect(title, findsOneWidget);
        // The title wraps instead of truncating: no maxLines/ellipsis is set,
        // and the 375px/2.0x pump above would surface any row overflow.
        final text = tester.widget<Text>(title);
        expect(text.maxLines, isNull);
        expect(text.overflow, isNull);
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('SyllabusProgressCard action chips (#971)', () {
    Widget buildRoutedApp(Widget widget, TestNavigatorObserver observer) {
      return MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        navigatorObservers: [observer],
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const Scaffold(body: Text('pushed-route')),
        ),
        home: Scaffold(body: widget),
      );
    }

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

    testWidgets(
        'Start lesson opens the first topic of a subject without mastery '
        '(#4188)', (tester) async {
      final now = DateTime.now();
      // No mastery at all, then only another subject's.
      for (final states in [
        <MasteryState>[],
        [
          MasteryState(
            studentId: 'student-1',
            topicId: 'physics-t1',
            masteryLevel: MasteryLevel.proficient,
            lastAttempt: now,
            lastUpdated: now,
          ),
        ],
      ]) {
        final observer = TestNavigatorObserver();
        await tester.pumpWidget(buildRoutedApp(
          SyllabusProgressCard(
            key: UniqueKey(),
            studentId: 'student-1',
            goal: SyllabusGoal(subjectId: 'math-101', subjectTitle: 'Math'),
            topicRepository: _FakeTopicRepository(_seedTopics()),
            masteryGraphRepository: _FakeMasteryGraphRepository(states),
          ),
          observer,
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Start Lesson'));
        await tester.pumpAndSettle();

        final pushed = observer.pushedRoutes
            .where((r) => r.settings.name == AppRoutes.tutor)
            .toList();
        expect(pushed, hasLength(1));
        expect(
          (pushed.single.settings.arguments! as TutorArgs).topicId,
          'math-t1',
        );
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('Upload materials chip navigates to the upload route',
        (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(
        buildRoutedApp(cardWithChips(withTopic: true), observer),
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
        buildRoutedApp(cardWithChips(withTopic: true), observer),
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
        buildRoutedApp(cardWithChips(withTopic: true), observer),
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
        buildRoutedApp(cardWithChips(withTopic: false), observer),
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
    final topicRepo = _FakeTopicRepository(_seedTopics());
    final masteryRepo = _FakeMasteryGraphRepository(_seedMasteryStates());

    testWidgets(
        'shows an error with retry instead of 0% when the topic read fails',
        (tester) async {
      var calls = 0;
      await tester.pumpWidget(buildApp(
        SyllabusProgressCard(
          studentId: 'student-1',
          goal: goal,
          topicRepository: _FailingTopicRepository(() => calls++),
          masteryGraphRepository: masteryRepo,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.textContaining('0%'), findsNothing);

      final before = calls;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(calls, greaterThan(before));
    });

    testWidgets(
        'counts only this subject\'s mastered topics so progress never exceeds 100%',
        (tester) async {
      await tester.pumpWidget(buildApp(
        SyllabusProgressCard(
          studentId: 'student-1',
          goal: goal,
          topicRepository: topicRepo,
          masteryGraphRepository: masteryRepo,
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
          topicRepository: topicRepo,
          masteryGraphRepository: masteryRepo,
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
          topicRepository: topicRepo,
          masteryGraphRepository: masteryRepo,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.textContaining('1 / 2'), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);
      expect(find.textContaining('2 / 2'), findsNothing);
      expect(find.text('100%'), findsNothing);
    });
  });

  group('SyllabusProgressCard progress color (#243)', () {
    List<MasteryState> masteryStates({required int mastered, int total = 10}) {
      final now = DateTime.now();
      return [
        for (var i = 0; i < total; i++)
          MasteryState(
            studentId: 'student-1',
            topicId: 'topic-$i',
            masteryLevel:
                i < mastered ? MasteryLevel.proficient : MasteryLevel.novice,
            lastAttempt: now,
            lastUpdated: now,
          ),
      ];
    }

    Future<void> pumpAtWidth(
      WidgetTester tester,
      Widget widget, {
      required ThemeData theme,
      required double width,
      Locale locale = const Locale('en'),
    }) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
          home: Scaffold(body: widget),
        ),
      );
    }

    /// Asserts the bar and the percent label both carry the shared progress
    /// ramp color for [progress] - and that it is never the error color.
    void expectProgressColor(
      WidgetTester tester,
      String percentLabel, {
      required double progress,
    }) {
      final context = tester.element(find.byType(SyllabusProgressCard));
      final expected = AppTheme.progressColor(progress, context);
      expect(expected, isNot(Theme.of(context).colorScheme.error));

      final indicator = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(indicator.valueColor!.value, expected);

      final label = tester.widget<Text>(find.text(percentLabel));
      expect(label.style?.color, expected);
    }

    testWidgets('1/3 mastery: bar and label share a non-error color at 375px',
        (tester) async {
      await pumpAtWidth(
        tester,
        SyllabusProgressCard(
          studentId: 'student-1',
          goal: goal,
          masteryStatesOverride: masteryStates(mastered: 1, total: 3),
          totalTopicsOverride: 3,
        ),
        theme: AppTheme.lightTheme(),
        width: 375,
      );

      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expectProgressColor(tester, '33%', progress: 1 / 3);
    });

    testWidgets('1/3 mastery: same shared ramp in dark theme at 1200px',
        (tester) async {
      await pumpAtWidth(
        tester,
        SyllabusProgressCard(
          studentId: 'student-1',
          goal: goal,
          masteryStatesOverride: masteryStates(mastered: 1, total: 3),
          totalTopicsOverride: 3,
        ),
        theme: AppTheme.darkTheme(),
        width: 1200,
      );

      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expectProgressColor(tester, '33%', progress: 1 / 3);
    });

    testWidgets('es locale: percent label carries the same color as the bar',
        (tester) async {
      await pumpAtWidth(
        tester,
        SyllabusProgressCard(
          studentId: 'student-1',
          goal: goal,
          masteryStatesOverride: masteryStates(mastered: 1, total: 3),
          totalTopicsOverride: 3,
        ),
        theme: AppTheme.lightTheme(),
        width: 375,
        locale: const Locale('es'),
      );

      // es percent pattern separates the number and the sign with a
      // non-breaking space.
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expectProgressColor(tester, '33\u00a0%', progress: 1 / 3);
    });

    for (final (mastered, label) in [(0, '0%'), (6, '60%'), (10, '100%')]) {
      testWidgets('boundary $label matches the shared ramp', (tester) async {
        await pumpAtWidth(
          tester,
          SyllabusProgressCard(
            studentId: 'student-1',
            goal: goal,
            masteryStatesOverride: masteryStates(mastered: mastered),
            totalTopicsOverride: 10,
          ),
          theme: AppTheme.lightTheme(),
          width: 375,
        );

        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        expectProgressColor(tester, label, progress: mastered / 10);
      });
    }
  });

  group('SyllabusProgressCard repository load lifecycle (#2502)', () {
    List<Topic> mathTopics() => [
          Topic(
            id: 'math-t1',
            subjectId: 'math-101',
            title: 'Algebra',
            description: '',
            syllabusText: '',
          ),
          Topic(
            id: 'math-t2',
            subjectId: 'math-101',
            title: 'Geometry',
            description: '',
            syllabusText: '',
          ),
        ];

    testWidgets('does not restart the repository load on a parent rebuild',
        (tester) async {
      final topicRepo = _CountingTopicRepository(mathTopics());
      final masteryRepo = _CountingMasteryRepository(const []);

      Widget card() => buildApp(
            SyllabusProgressCard(
              studentId: 'student-1',
              goal: goal,
              topicRepository: topicRepo,
              masteryGraphRepository: masteryRepo,
            ),
          );

      await tester.pumpWidget(card());
      await tester.pumpAndSettle();
      expect(topicRepo.getBySubjectCalls, 1);
      expect(masteryRepo.getAllCalls, 1);

      // Same subject/student: rebuilding must reuse the memoized future
      // instead of re-reading Hive and flashing the loading state.
      await tester.pumpWidget(card());
      await tester.pumpAndSettle();
      expect(topicRepo.getBySubjectCalls, 1);
      expect(masteryRepo.getAllCalls, 1);

      // A different subject is a different input and must reload.
      await tester.pumpWidget(buildApp(
        SyllabusProgressCard(
          studentId: 'student-1',
          goal: const SyllabusGoal(
            subjectId: 'chem-101',
            subjectTitle: 'Chemistry',
          ),
          topicRepository: topicRepo,
          masteryGraphRepository: masteryRepo,
        ),
      ));
      await tester.pumpAndSettle();
      expect(topicRepo.getBySubjectCalls, 2);
      expect(masteryRepo.getAllCalls, 2);
    });

    testWidgets(
        'a failed repository read renders an error with retry, not the empty card',
        (tester) async {
      final topicRepo =
          _CountingTopicRepository(mathTopics(), failGetBySubject: true);
      final masteryRepo = _CountingMasteryRepository(const []);

      await tester.pumpWidget(buildApp(
        SyllabusProgressCard(
          studentId: 'student-1',
          goal: goal,
          topicRepository: topicRepo,
          masteryGraphRepository: masteryRepo,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('No data uploaded'), findsNothing);

      // Retry re-runs the load and recovers once the read succeeds.
      topicRepo.failGetBySubject = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(topicRepo.getBySubjectCalls, 2);
      expect(find.text('Something went wrong'), findsNothing);
      expect(find.text('No progress yet'), findsOneWidget);
    });
  });
}

class _FakeTopicRepository extends TopicRepository {
  _FakeTopicRepository(this._topics);

  final List<Topic> _topics;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async =>
      Result.success(_topics.where((t) => t.subjectId == subjectId).toList());
}

class _FailingTopicRepository extends TopicRepository {
  _FailingTopicRepository(this.onRead);

  final void Function() onRead;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async {
    onRead();
    return Result.failure('topics box unavailable');
  }
}

class _FakeMasteryGraphRepository extends MasteryGraphRepository {
  _FakeMasteryGraphRepository(this._states);

  final List<MasteryState> _states;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getAllMasteryStates(
    String studentId, {
    String? subjectId,
  }) async =>
      Result.success(_states.where((s) => s.studentId == studentId).toList());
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

class _CountingTopicRepository extends TopicRepository {
  final List<Topic> _topics;
  bool failGetBySubject;
  int initCalls = 0;
  int getBySubjectCalls = 0;

  _CountingTopicRepository(this._topics, {this.failGetBySubject = false});

  @override
  Future<Result<void>> init() async {
    initCalls++;
    return Result.success(null);
  }

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async {
    getBySubjectCalls++;
    if (failGetBySubject) return Result.failure('topics read failed');
    return Result.success(
      _topics.where((t) => t.subjectId == subjectId).toList(),
    );
  }
}

class _CountingMasteryRepository extends MasteryGraphRepository {
  final List<MasteryState> _states;
  int initCalls = 0;
  int getAllCalls = 0;

  _CountingMasteryRepository(this._states);

  @override
  Future<Result<void>> init() async {
    initCalls++;
    return Result.success(null);
  }

  @override
  Future<Result<List<MasteryState>>> getAllMasteryStates(
    String studentId, {
    String? subjectId,
  }) async {
    getAllCalls++;
    return Result.success(
      _states.where((s) => s.studentId == studentId).toList(),
    );
  }
}
