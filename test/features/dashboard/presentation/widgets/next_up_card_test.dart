import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/widgets/loading_indicator.dart';
import 'package:studyking/features/dashboard/presentation/widgets/next_up_card.dart';
import 'package:studyking/features/dashboard/data/models/dashboard_models.dart';
import 'package:studyking/features/dashboard/providers/dashboard_data_providers.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/features/planner/providers/planner_providers.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show masteryGraphServiceProvider;
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/navigator_observer_helper.dart';

class _FakeSubjectRepo extends SubjectRepository {
  final List<Subject> subjects;
  _FakeSubjectRepo(this.subjects);

  @override
  Future<Result<List<Subject>>> getAll() async => Result.success(subjects);
}

class _FakeMasteryService extends MasteryGraphService {
  final List<MasteryState> weakTopics;

  _FakeMasteryService({this.weakTopics = const []});

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async {
    return Result.success(weakTopics);
  }

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(
    String studentId, {
    String? subjectId,
  }) async {
    return Result.success(weakTopics);
  }
}

class _FlakyPlannerService extends PlannerService {
  int calls = 0;
  Completer<void>? gate;

  @override
  Future<Result<List<Session>>> getScheduledLessons() async {
    await gate?.future;
    if (++calls == 1) return Result.failure('box closed');
    return Result.success([_makeSession()]);
  }
}

class _FakePlannerService extends PlannerService {
  final List<Session> scheduledLessons;

  _FakePlannerService({this.scheduledLessons = const []});

  @override
  Future<Result<List<Session>>> getScheduledLessons() async =>
      Result.success(scheduledLessons);
}

Session _makeSession({String id = 's1', String studentId = 'test', String topicTitle = 'Algebra 101'}) {
  return Session(
    id: id,
    studentId: studentId,
    startTime: DateTime.now().add(const Duration(hours: 1)),
    plannedDurationMinutes: 30,
    type: SessionType.practice,
    tutorMetadata: TutorMetadata(topicTitle: topicTitle),
  );
}

MasteryState _weakTopic({
  required String topicId,
  String subjectId = '',
  double accuracy = 0.4,
}) {
  return MasteryState(
    studentId: 'test',
    topicId: topicId,
    subjectId: subjectId,
    accuracy: accuracy,
    totalAttempts: 5,
    lastAttempt: DateTime.now(),
    lastUpdated: DateTime.now(),
  );
}

Route<dynamic>? _onGenerateRoute(RouteSettings settings) {
  if (settings.name == AppRoutes.practiceSession) {
    return MaterialPageRoute(
      settings: settings,
      builder: (_) => const Scaffold(body: Text('Practice Session Page')),
    );
  }
  if (settings.name == AppRoutes.planner) {
    return MaterialPageRoute(
      settings: settings,
      builder: (_) => const Scaffold(body: Text('Planner Page')),
    );
  }
  return null;
}

List<Route<dynamic>> _pushesTo(
  TestNavigatorObserver observer,
  String routeName,
) {
  return observer.pushedRoutes
      .where((route) => route.settings.name == routeName)
      .toList();
}

Widget _buildTestApp({
  List<Subject> subjects = const [],
  int dueCount = 0,
  List<SubjectDueCount> dueBreakdown = const [],
  List<MasteryState> weakTopics = const [],
  List<Session> scheduledLessons = const [],
  Future<DueReviewsData> Function()? dueReviews,
  Map<String, String> topicTitles = const {},
  NavigatorObserver? observer,
}) {
  return ProviderScope(
    overrides: [
      subjectRepositoryProvider.overrideWith(
        (ref) => _FakeSubjectRepo(subjects),
      ),
      subjectListProvider.overrideWith((ref) async => subjects),
      topicTitlesProvider.overrideWith((ref) async => topicTitles),
      dashboardInitProvider.overrideWith((ref) => Future.value()),
        masteryGraphServiceProvider.overrideWithValue(
        _FakeMasteryService(weakTopics: weakTopics),
      ),
      plannerServiceProvider.overrideWith(
        (ref) => _FakePlannerService(scheduledLessons: scheduledLessons),
      ),
      dashboardDueReviewsProvider.overrideWith(
        (ref, id) => dueReviews != null
            ? dueReviews()
            : Future.value(DueReviewsData(
                totalDue: dueCount,
                subjectBreakdown: dueBreakdown,
              )),
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      navigatorObservers: [if (observer != null) observer],
      onGenerateRoute: _onGenerateRoute,
      home: Scaffold(body: NextUpCard(studentId: 'test')),
    ),
  );
}

void main() {
  group('NextUpCard', () {
    testWidgets("a failed lessons read offers a retry, not All caught up (#217)", (
      tester,
    ) async {
      final planner = _FlakyPlannerService()..gate = Completer<void>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subjectListProvider.overrideWith((ref) async => const []),
            topicTitlesProvider.overrideWith((ref) async => const {}),
            dashboardInitProvider.overrideWith((ref) => Future.value()),
            masteryGraphServiceProvider.overrideWithValue(
              _FakeMasteryService(),
            ),
            plannerServiceProvider.overrideWith((ref) => planner),
            dashboardDueReviewsProvider.overrideWith(
              (ref, id) async => const DueReviewsData(totalDue: 0, subjectBreakdown: []),
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: NextUpCard(studentId: "test")),
          ),
        ),
      );
      await tester.pump();
      final l10n = lookupAppLocalizations(const Locale("en"));
      expect(find.text(l10n.allCaughtUp), findsNothing);

      planner.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text(l10n.allCaughtUp), findsNothing);
      expect(find.text(l10n.nextUpLessonsUnavailable), findsOneWidget);

      await tester.tap(find.text(l10n.retry));
      await tester.pumpAndSettle();
      expect(find.text("Algebra 101"), findsOneWidget);
      expect(find.text(l10n.nextUpLessonsUnavailable), findsNothing);
    });

    testWidgets('renders with empty state when no data', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(Card), findsOneWidget);
      expect(find.text('All caught up!'), findsOneWidget);
    });

    testWidgets('renders NextUpCard without crashing', (tester) async {
      await tester.pumpWidget(_buildTestApp());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(NextUpCard), findsOneWidget);
    });

    testWidgets('renders upcoming lesson tile when lessons exist', (
      tester,
    ) async {
      final lessons = [
        _makeSession(id: 'other', studentId: 'other', topicTitle: 'Private'),
        _makeSession(),
      ];
      await tester.pumpWidget(
        _buildTestApp(
          subjects: [Subject(id: 's1', name: 'Math', topicIds: [])],
          scheduledLessons: lessons,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Next Up'), findsOneWidget);
      expect(find.text('Algebra 101'), findsOneWidget);
      expect(find.text('1 upcoming lesson'), findsOneWidget);
    });

    testWidgets('renders multiple upcoming lesson counts', (tester) async {
      final lessons = [
        _makeSession(id: 's1', topicTitle: 'Algebra 101'),
        _makeSession(id: 's2', topicTitle: 'Geometry'),
      ];
      await tester.pumpWidget(
        _buildTestApp(
          subjects: [Subject(id: 's1', name: 'Math', topicIds: [])],
          scheduledLessons: lessons,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('2 upcoming lessons'), findsOneWidget);
    });

    testWidgets('renders due review count when dueCount > 0', (tester) async {
      await tester.pumpWidget(
        _buildTestApp(
          subjects: [Subject(id: 's1', name: 'Math', topicIds: [])],
          dueCount: 3,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('3 reviews due'), findsOneWidget);
      expect(find.text('Due for spaced repetition review'), findsOneWidget);
    });

    testWidgets('renders weak topics count when weak topics exist', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildTestApp(
          subjects: [Subject(id: 's1', name: 'Math', topicIds: [])],
          weakTopics: [
            MasteryState(
              studentId: 'test',
              topicId: 't1',
              accuracy: 0.4,
              totalAttempts: 5,
              lastAttempt: DateTime.now(),
              lastUpdated: DateTime.now(),
              reviewUrgency: 0.8,
              readinessScore: 0.3,
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('1 weak topic'), findsOneWidget);
    });

    testWidgets('navigates to planner when lesson tile is tapped', (
      tester,
    ) async {
      final observer = TestNavigatorObserver();
      final lessons = [_makeSession()];
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          navigatorObservers: [observer],
          home: ProviderScope(
            overrides: [
              subjectRepositoryProvider.overrideWith(
                (ref) => _FakeSubjectRepo([
                  Subject(id: 's1', name: 'Math', topicIds: []),
                ]),
              ),
              topicTitlesProvider.overrideWith(
                (ref) async => const <String, String>{},
              ),
              dashboardInitProvider.overrideWith((ref) => Future.value()),
        masteryGraphServiceProvider.overrideWithValue(
                _FakeMasteryService(),
              ),
              plannerServiceProvider.overrideWith(
                (ref) => _FakePlannerService(scheduledLessons: lessons),
              ),
              dashboardDueReviewsProvider.overrideWith(
                (ref, id) async =>
                    DueReviewsData(totalDue: 0, subjectBreakdown: const []),
              ),
            ],
            child: const NextUpCard(studentId: 'test'),
          ),
          onGenerateRoute: (settings) {
            if (settings.name == AppRoutes.planner) {
              return MaterialPageRoute(
                settings: settings,
                builder: (_) => const Scaffold(body: Text('Planner Page')),
              );
            }
            return null;
          },
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.text('Algebra 101'));
      await tester.pumpAndSettle();

      expect(observer.pushedRoutes.last.settings.name, AppRoutes.planner);
    });
    testWidgets('never flashes All caught up while due reviews load',
        (tester) async {
      final gate = Completer<DueReviewsData>();
      await tester.pumpWidget(_buildTestApp(dueReviews: () => gate.future));
      await tester.pump();

      expect(find.text('All caught up!'), findsNothing);
      expect(find.byType(LoadingIndicator), findsOneWidget);
      // #4126: the dashboard skeleton already announces once (#260) - the
      // card placeholder must not queue a second "Loading" live region.
      final placeholderLiveRegions = tester
          .widgetList<Semantics>(
            find.descendant(
              of: find.byType(LoadingIndicator),
              matching: find.byType(Semantics),
            ),
          )
          .where((s) => s.properties.liveRegion == true);
      expect(placeholderLiveRegions, isEmpty);

      gate.complete(DueReviewsData(totalDue: 0, subjectBreakdown: const []));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('All caught up!'), findsOneWidget);
    });

    testWidgets('renders nothing instead of All caught up on due reviews error',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        dueReviews: () async {
          throw StateError('due reviews failed');
        },
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(NextUpCard), findsOneWidget);
      expect(find.text('All caught up!'), findsNothing);
    });

    testWidgets('due tile navigates to the only subject owning due reviews', (
      tester,
    ) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(
        _buildTestApp(
          subjects: [Subject(id: 's1', name: 'Math', topicIds: [])],
          dueCount: 3,
          dueBreakdown: [
            const SubjectDueCount(
              subjectId: 's1',
              subjectName: 'Math',
              dueCount: 3,
            ),
          ],
          observer: observer,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.text('3 reviews due'));
      await tester.pumpAndSettle();

      final pushes = _pushesTo(observer, AppRoutes.practiceSession);
      expect(pushes, hasLength(1));
      final args = pushes.single.settings.arguments as PracticeSessionArgs;
      expect(args.subjectId, 's1');
      expect(args.isSpacedRepetition, isTrue);
      expect(args.topicId, isNull);
    });

    testWidgets(
      'due tile with several subjects opens a picker, never the first subject',
      (tester) async {
        final observer = TestNavigatorObserver();
        await tester.pumpWidget(
          _buildTestApp(
            subjects: [
              Subject(id: 's1', name: 'Math', topicIds: []),
              Subject(id: 's2', name: 'Science', topicIds: []),
            ],
            dueCount: 5,
            dueBreakdown: [
              const SubjectDueCount(
                subjectId: 's1',
                subjectName: 'Math',
                dueCount: 2,
              ),
              const SubjectDueCount(
                subjectId: 's2',
                subjectName: 'Science',
                dueCount: 3,
              ),
            ],
            observer: observer,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        await tester.tap(find.text('5 reviews due'));
        await tester.pumpAndSettle();

        expect(_pushesTo(observer, AppRoutes.practiceSession), isEmpty);
        expect(find.text('Math'), findsOneWidget);
        expect(find.text('Science'), findsOneWidget);
        expect(find.text('2 due'), findsOneWidget);
        expect(find.text('3 due'), findsOneWidget);

        await tester.tap(find.text('Science'));
        await tester.pumpAndSettle();

        final pushes = _pushesTo(observer, AppRoutes.practiceSession);
        expect(pushes, hasLength(1));
        final args = pushes.single.settings.arguments as PracticeSessionArgs;
        expect(args.subjectId, 's2');
        expect(args.isSpacedRepetition, isTrue);
      },
    );

    testWidgets('due tile without any subject keeps the add-subject message', (
      tester,
    ) async {
      await tester.pumpWidget(_buildTestApp(dueCount: 3));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.text('3 reviews due'));
      await tester.pump();

      expect(
        find.text('Add a subject first to start practicing'),
        findsOneWidget,
      );
    });

    testWidgets(
      'weak topics across subjects open a picker grouped by subject and topic',
      (tester) async {
        final observer = TestNavigatorObserver();
        await tester.pumpWidget(
          _buildTestApp(
            subjects: [
              Subject(id: 's1', name: 'Math', topicIds: []),
              Subject(id: 's2', name: 'Science', topicIds: []),
            ],
            weakTopics: [
              _weakTopic(topicId: 't1', subjectId: 's1'),
              _weakTopic(topicId: 't2', subjectId: 's2', accuracy: 0.3),
            ],
            topicTitles: const {'t1': 'Algebra', 't2': 'Cells'},
            observer: observer,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        await tester.tap(find.text('2 weak topics'));
        await tester.pumpAndSettle();

        expect(_pushesTo(observer, AppRoutes.practiceSession), isEmpty);
        expect(find.text('Math'), findsOneWidget);
        expect(find.text('Science'), findsOneWidget);
        expect(find.text('Algebra'), findsOneWidget);
        expect(find.text('Cells'), findsOneWidget);

        await tester.tap(find.text('Cells'));
        await tester.pumpAndSettle();

        final pushes = _pushesTo(observer, AppRoutes.practiceSession);
        expect(pushes, hasLength(1));
        final args = pushes.single.settings.arguments as PracticeSessionArgs;
        expect(args.subjectId, 's2');
        expect(args.topicId, 't2');
      },
    );

    testWidgets(
      'weak topic picker re-reads topic titles after the cache is invalidated',
      (tester) async {
        final titles = <String, String>{'t1': 'Algebra', 't2': 'Cells'};
        await tester.pumpWidget(
          _buildTestApp(
            subjects: [
              Subject(id: 's1', name: 'Math', topicIds: []),
              Subject(id: 's2', name: 'Science', topicIds: []),
            ],
            weakTopics: [
              _weakTopic(topicId: 't1', subjectId: 's1'),
              _weakTopic(topicId: 't2', subjectId: 's2', accuracy: 0.3),
            ],
            topicTitles: titles,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        await tester.tap(find.text('2 weak topics'));
        await tester.pumpAndSettle();
        expect(find.text('Algebra'), findsOneWidget);

        // Close the picker, rename the topic elsewhere and invalidate the
        // session cache: the card must hand the fresh map to the next
        // picker instead of keeping the stale title.
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await tester.pumpAndSettle();
        titles['t1'] = 'Algebra II';
        ProviderScope.containerOf(
          tester.element(find.byType(NextUpCard)),
          listen: false,
        ).invalidate(topicTitlesProvider);
        await tester.pumpAndSettle();

        await tester.tap(find.text('2 weak topics'));
        await tester.pumpAndSettle();
        expect(find.text('Algebra II'), findsOneWidget);
        expect(find.text('Algebra'), findsNothing);
      },
    );

    testWidgets('a single weak subject navigates with its only weak topic', (
      tester,
    ) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(
        _buildTestApp(
          subjects: [Subject(id: 's1', name: 'Math', topicIds: [])],
          weakTopics: [_weakTopic(topicId: 't1', subjectId: 's1')],
          observer: observer,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.text('1 weak topic'));
      await tester.pumpAndSettle();

      final pushes = _pushesTo(observer, AppRoutes.practiceSession);
      expect(pushes, hasLength(1));
      final args = pushes.single.settings.arguments as PracticeSessionArgs;
      expect(args.subjectId, 's1');
      expect(args.topicId, 't1');
      expect(args.isSpacedRepetition, isFalse);
    });

    testWidgets(
      'a single weak subject with several topics navigates subject-only',
      (tester) async {
        final observer = TestNavigatorObserver();
        await tester.pumpWidget(
          _buildTestApp(
            subjects: [Subject(id: 's1', name: 'Math', topicIds: [])],
            weakTopics: [
              _weakTopic(topicId: 't1', subjectId: 's1'),
              _weakTopic(topicId: 't2', subjectId: 's1', accuracy: 0.2),
            ],
            observer: observer,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        await tester.tap(find.text('2 weak topics'));
        await tester.pumpAndSettle();

        final pushes = _pushesTo(observer, AppRoutes.practiceSession);
        expect(pushes, hasLength(1));
        final args = pushes.single.settings.arguments as PracticeSessionArgs;
        expect(args.subjectId, 's1');
        expect(args.topicId, isNull);
      },
    );

    testWidgets('double tap on the lesson tile opens exactly one route',
        (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(
        _buildTestApp(
          subjects: [Subject(id: 's1', name: 'Math', topicIds: [])],
          scheduledLessons: [_makeSession()],
          observer: observer,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Two taps before the first frame: the second is dropped by the
      // shared in-flight guard.
      await tester.tap(find.text('Algebra 101'));
      // The tile is disabled while the first push is in flight; the second
      // tap must miss it instead of starting another route.
      await tester.tap(find.text('Algebra 101'), warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(_pushesTo(observer, AppRoutes.planner), hasLength(1));
    });

    testWidgets('double tap on the reviews tile opens exactly one route',
        (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(
        _buildTestApp(
          subjects: [Subject(id: 's1', name: 'Math', topicIds: [])],
          dueCount: 3,
          dueBreakdown: [
            const SubjectDueCount(
              subjectId: 's1',
              subjectName: 'Math',
              dueCount: 3,
            ),
          ],
          observer: observer,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.text('3 reviews due'));
      // The tile is disabled while the first push is in flight; the second
      // tap must miss it instead of starting another route.
      await tester.tap(find.text('3 reviews due'), warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(_pushesTo(observer, AppRoutes.practiceSession), hasLength(1));
    });
  });
}
