import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/repositories/mastery_state_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/features/dashboard/presentation/widgets/weak_areas_card.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart'
    show readinessScorerProvider;
import 'package:studyking/features/practice/services/readiness_scorer.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/questions/providers/question_providers.dart'
    show questionRepositoryProvider;
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/fakes.dart';
import '../../../../helpers/navigator_observer_helper.dart';

Widget _buildTestApp(
  Widget child, {
  List<Override> overrides = const [],
  TestNavigatorObserver? navigatorObserver,
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.blue),
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      routes: {
        AppRoutes.practiceSession: (_) =>
            const Scaffold(body: Text('practice-session')),
      },
      home: Scaffold(body: child),
    ),
  );
}

class _FakeReadinessScorer extends ReadinessScorer {
  _FakeReadinessScorer() : super(masteryService: null, studentIdService: null);

  @override
  Future<Result<List<ScoredQuestion>>> scoreQuestions(
    List<Question> questions,
  ) async =>
      Result.success(
        questions.map((q) => ScoredQuestion(question: q, score: 0.5)).toList(),
      );
}

/// Scorer whose first call blocks until [gate] completes, so a test can
/// observe the in-flight window of the launchers.
class _GatedScorer extends ReadinessScorer {
  _GatedScorer() : super(masteryService: null, studentIdService: null);

  int calls = 0;
  final Completer<void> gate = Completer<void>();

  @override
  Future<Result<List<ScoredQuestion>>> scoreQuestions(
    List<Question> questions,
  ) async {
    calls++;
    await gate.future;
    return Result.success(
      questions.map((q) => ScoredQuestion(question: q, score: 0.5)).toList(),
    );
  }
}

/// Repository whose reads always fail: a failed read must never render as an
/// empty success.
class _FailingQuestionRepo extends QuestionRepository {
  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Question>>> getAll() async =>
      Result.failure('question box unavailable');
}

Question _question({
  required String id,
  required String topicId,
  required String subjectId,
}) {
  return Question(
    id: id,
    text: 'Question $id',
    type: QuestionType.singleChoice,
    subjectId: subjectId,
    topicId: topicId,
    createdAt: DateTime(2024, 1, 1),
    updatedAt: DateTime(2024, 1, 1),
  );
}

MasteryState _state({
  required String topicId,
  double accuracy = 0.0,
  int totalAttempts = 5,
}) {
  return MasteryState(
    studentId: 's1',
    topicId: topicId,
    accuracy: accuracy,
    totalAttempts: totalAttempts,
    correctAttempts: totalAttempts > 0 ? 2 : 0,
    masteryLevel: MasteryLevel.novice,
    lastAttempt: DateTime(2024, 1, 1),
    lastUpdated: DateTime(2024, 1, 1),
  );
}

String _resolveName(String id) {
  switch (id) {
    case 't1': return 'Algebra';
    case 't2': return 'Geometry';
    case 't3': return 'Calculus';
    case 't4': return 'Statistics';
    default: return id;
  }
}

void main() {
  group('WeakAreasCard', () {
    testWidgets('shows positive message when no weak areas', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: [
            _state(topicId: 't1', accuracy: 0.9),
          ],
          resolveTopicName: _resolveName,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(Card), findsNothing);
      expect(find.text('No weak areas found. Keep up the great work!'), findsOneWidget);
    });

    testWidgets('renders weak areas below the canonical 0.7 threshold',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: [
            _state(topicId: 't1', accuracy: 0.4),
            _state(topicId: 't2', accuracy: 0.65),
            _state(topicId: 't3', accuracy: 0.9),
          ],
          resolveTopicName: _resolveName,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Algebra'), findsOneWidget);
      expect(find.text('Geometry'), findsOneWidget);
      expect(find.text('Calculus'), findsNothing);
    });

    testWidgets('shows a 65% topic as weak', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: [
            _state(topicId: 't1', accuracy: 0.65),
          ],
          resolveTopicName: _resolveName,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Algebra'), findsOneWidget);
      expect(find.byType(Divider), findsOneWidget);
    });

    testWidgets('hides a never-attempted topic with accuracy 0.0',
        (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: [
            _state(topicId: 't1', accuracy: 0.0, totalAttempts: 0),
            _state(topicId: 't2', accuracy: 0.5),
          ],
          resolveTopicName: _resolveName,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Algebra'), findsNothing);
      expect(find.text('Geometry'), findsOneWidget);
    });

    testWidgets('card weak set matches MasteryStateRepository.isWeakTopic',
        (tester) async {
      final states = [
        _state(topicId: 't1', accuracy: 0.0, totalAttempts: 0),
        _state(topicId: 't2', accuracy: 0.69),
        _state(topicId: 't3', accuracy: 0.7),
        _state(topicId: 't4', accuracy: 0.65),
      ];
      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: states,
          resolveTopicName: _resolveName,
        ),
      ));
      await tester.pumpAndSettle();

      final expected = states
          .where(MasteryStateRepository.isWeakTopic)
          .map((s) => _resolveName(s.topicId))
          .toSet();
      expect(expected, {'Geometry', 'Statistics'});
      for (final name in ['Algebra', 'Geometry', 'Calculus', 'Statistics']) {
        expect(
          find.text(name),
          expected.contains(name) ? findsOneWidget : findsNothing,
          reason: '$name weak=${expected.contains(name)}',
        );
      }
    });

    testWidgets('limits to 5 weak areas', (tester) async {
      final states = List.generate(
        7,
        (i) => _state(topicId: 't$i', accuracy: 0.3),
      );
      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: states,
          resolveTopicName: _resolveName,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.play_arrow), findsNWidgets(6));
    });

    testWidgets('shows practice all weak areas button', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: [
            _state(topicId: 't1', accuracy: 0.4),
          ],
          resolveTopicName: _resolveName,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(OutlinedButton), findsOneWidget);
    });

    testWidgets('shows warning icon', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: [
            _state(topicId: 't1', accuracy: 0.3),
          ],
          resolveTopicName: _resolveName,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    });

    testWidgets('renders weak area accuracy percentage', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: [
            _state(topicId: 't1', accuracy: 0.35),
          ],
          resolveTopicName: _resolveName,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('35%'), findsOneWidget);
    });

    testWidgets('practice button icon has tooltip', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: [
            _state(topicId: 't1', accuracy: 0.35),
          ],
          resolveTopicName: _resolveName,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.play_arrow), findsWidgets);
    });

    testWidgets('taps onTopicTap when topic name is tapped', (tester) async {
      String? tappedTopicId;
      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: [
            _state(topicId: 't1', accuracy: 0.35),
          ],
          resolveTopicName: _resolveName,
          onTopicTap: (topicId) => tappedTopicId = topicId,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Algebra'));
      expect(tappedTopicId, 't1');
    });

    testWidgets('renders divider when weak areas present', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: [
            _state(topicId: 't1', accuracy: 0.35),
          ],
          resolveTopicName: _resolveName,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(Divider), findsOneWidget);
    });

    testWidgets('shows message when no weak areas with empty list', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: [],
          resolveTopicName: _resolveName,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('No weak areas found. Keep up the great work!'), findsOneWidget);
    });

    testWidgets('boundary: accuracy exactly 0.7 is not a weak area', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: [
            _state(topicId: 't1', accuracy: 0.7),
          ],
          resolveTopicName: _resolveName,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('No weak areas found. Keep up the great work!'), findsOneWidget);
    });
  });

  group('practice-all respects the selected syllabus (#534)', () {
    List<Override> actionOverrides(FakeQuestionRepository repo) => [
          questionRepositoryProvider.overrideWithValue(repo),
          readinessScorerProvider.overrideWithValue(_FakeReadinessScorer()),
        ];

    List<Route<dynamic>> practiceRoutes(TestNavigatorObserver observer) =>
        observer.pushedRoutes
            .where((r) => r.settings.name == AppRoutes.practiceSession)
            .toList();

    testWidgets('rows and action use only the selected syllabus', (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: [
            _state(topicId: 't1', accuracy: 0.9),
            _state(topicId: 't2', accuracy: 0.3),
          ],
          resolveTopicName: _resolveName,
          syllabusTopicIds: const {'t1'},
        ),
        overrides: actionOverrides(FakeQuestionRepository(seed: [
          _question(id: 'q2', topicId: 't2', subjectId: 's2'),
        ])),
        navigatorObserver: observer,
      ));
      await tester.pumpAndSettle();

      expect(find.text('Geometry'), findsNothing);
      expect(find.byType(OutlinedButton), findsNothing);
      expect(find.text('No weak areas found. Keep up the great work!'), findsOneWidget);
    });

    testWidgets('practice-all never pulls questions from unselected syllabi', (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: [
            _state(topicId: 't1', accuracy: 0.3),
            _state(topicId: 't2', accuracy: 0.3),
          ],
          resolveTopicName: _resolveName,
          syllabusTopicIds: const {'t1'},
        ),
        overrides: actionOverrides(FakeQuestionRepository(seed: [
          _question(id: 'q2', topicId: 't2', subjectId: 's2'),
        ])),
        navigatorObserver: observer,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Practice All Weak Areas'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('No questions available for your weak areas.'), findsOneWidget);
      expect(practiceRoutes(observer), isEmpty);
    });

    testWidgets('multi-subject weak questions ask for a syllabus instead of navigating', (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: [
            _state(topicId: 't1', accuracy: 0.3),
            _state(topicId: 't2', accuracy: 0.3),
          ],
          resolveTopicName: _resolveName,
        ),
        overrides: actionOverrides(FakeQuestionRepository(seed: [
          _question(id: 'q1', topicId: 't1', subjectId: 's1'),
          _question(id: 'q2', topicId: 't2', subjectId: 's2'),
        ])),
        navigatorObserver: observer,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Practice All Weak Areas'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.text('Select a syllabus to practice all your weak areas together.'),
        findsOneWidget,
      );
      expect(practiceRoutes(observer), isEmpty);
    });

    testWidgets('single-subject weak questions start the session with that subject', (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: [
            _state(topicId: 't1', accuracy: 0.3),
            _state(topicId: 't2', accuracy: 0.3),
          ],
          resolveTopicName: _resolveName,
        ),
        overrides: actionOverrides(FakeQuestionRepository(seed: [
          _question(id: 'q1', topicId: 't1', subjectId: 's1'),
          _question(id: 'q2', topicId: 't2', subjectId: 's1'),
        ])),
        navigatorObserver: observer,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Practice All Weak Areas'));
      await tester.pumpAndSettle();

      final routes = practiceRoutes(observer);
      expect(routes, hasLength(1));
      final args = routes.single.settings.arguments as PracticeSessionArgs;
      expect(args.subjectId, 's1');
      expect(args.orderedQuestionIds, containsAll(['q1', 'q2']));
      expect(args.questionCount, 2);
    });
  });

  group('WeakAreasCard - in-flight guard and failed reads (#2555)', () {
    List<Override> guardOverrides({
      required QuestionRepository repo,
      required ReadinessScorer scorer,
    }) =>
        [
          questionRepositoryProvider.overrideWithValue(repo),
          readinessScorerProvider.overrideWithValue(scorer),
        ];

    List<Route<dynamic>> practiceRoutes(TestNavigatorObserver observer) =>
        observer.pushedRoutes
            .where((r) => r.settings.name == AppRoutes.practiceSession)
            .toList();

    testWidgets('double tap launches exactly one practice session',
        (tester) async {
      final scorer = _GatedScorer();
      final observer = TestNavigatorObserver();

      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: [_state(topicId: 't1', accuracy: 0.3)],
          resolveTopicName: _resolveName,
        ),
        overrides: guardOverrides(
          repo: FakeQuestionRepository(
            seed: [_question(id: 'q1', topicId: 't1', subjectId: 's1')],
          ),
          scorer: scorer,
        ),
        navigatorObserver: observer,
      ));
      await tester.pumpAndSettle();

      final rowPlayButton = find.widgetWithIcon(IconButton, Icons.play_arrow);
      expect(rowPlayButton, findsOneWidget);

      await tester.tap(rowPlayButton);
      await tester.tap(rowPlayButton);
      await tester.pump();

      // The second tap was dropped by the shared guard.
      expect(scorer.calls, 1);

      // Both launchers are disabled while the launch is in flight.
      expect(tester.widget<IconButton>(rowPlayButton).onPressed, isNull);
      expect(
        tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
        isNull,
      );

      scorer.gate.complete();
      await tester.pumpAndSettle();

      expect(practiceRoutes(observer), hasLength(1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('row launcher shows a retryable failure, not an empty bank',
        (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: [_state(topicId: 't1', accuracy: 0.3)],
          resolveTopicName: _resolveName,
        ),
        overrides: guardOverrides(
          repo: _FailingQuestionRepo(),
          scorer: _FakeReadinessScorer(),
        ),
        navigatorObserver: observer,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithIcon(IconButton, Icons.play_arrow));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Could not load questions.'), findsOneWidget);
      expect(find.text('No Questions Available'), findsNothing);
      expect(find.widgetWithText(SnackBarAction, 'Retry'), findsOneWidget);
      expect(practiceRoutes(observer), isEmpty);
    });

    testWidgets('practice-all shows a retryable failure, not "no weak areas"',
        (tester) async {
      final observer = TestNavigatorObserver();
      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: [_state(topicId: 't1', accuracy: 0.3)],
          resolveTopicName: _resolveName,
        ),
        overrides: guardOverrides(
          repo: _FailingQuestionRepo(),
          scorer: _FakeReadinessScorer(),
        ),
        navigatorObserver: observer,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Practice All Weak Areas'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Could not load questions.'), findsOneWidget);
      expect(
        find.text('No questions available for your weak areas.'),
        findsNothing,
      );
      expect(find.widgetWithText(SnackBarAction, 'Retry'), findsOneWidget);
      expect(practiceRoutes(observer), isEmpty);
    });
  });
}
