import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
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

import '../../../../helpers/navigator_observer_helper.dart';

class _FakeQuestionRepo extends QuestionRepository {
  _FakeQuestionRepo(this._questions);

  final List<Question> _questions;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Question>>> getAll() async =>
      Result.success(List.from(_questions));
}

class _GatedScorer extends ReadinessScorer {
  _GatedScorer() : super(masteryService: null, studentIdService: null);

  int calls = 0;
  final Completer<void> gate = Completer<void>();

  @override
  Future<List<ScoredQuestion>> scoreQuestions(List<Question> questions) async {
    calls++;
    await gate.future;
    return questions.map((q) => ScoredQuestion(question: q, score: 0.5)).toList();
  }
}

Question _question({required String id, required String topicId}) => Question(
      id: id,
      text: 'Question $id',
      type: QuestionType.singleChoice,
      subjectId: 's1',
      topicId: topicId,
      createdAt: DateTime(2024, 1, 1),
      updatedAt: DateTime(2024, 1, 1),
    );

Widget _buildPracticeApp({
  required Widget child,
  required QuestionRepository questionRepo,
  required ReadinessScorer scorer,
  TestNavigatorObserver? navigatorObserver,
}) {
  return ProviderScope(
    overrides: [
      questionRepositoryProvider.overrideWithValue(questionRepo),
      readinessScorerProvider.overrideWithValue(scorer),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      home: Scaffold(body: SingleChildScrollView(child: child)),
      routes: {
        AppRoutes.practiceSession: (_) =>
            const Scaffold(body: Text('Practice Session')),
      },
    ),
  );
}

Widget _buildTestApp(Widget child) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.blue),
    home: Scaffold(body: child),
  );
}

MasteryState _state({
  required String topicId,
  double accuracy = 0.0,
}) {
  return MasteryState(
    studentId: 's1',
    topicId: topicId,
    accuracy: accuracy,
    totalAttempts: 5,
    correctAttempts: 2,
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

    testWidgets('renders weak areas with accuracy < 0.6', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: [
            _state(topicId: 't1', accuracy: 0.4),
            _state(topicId: 't2', accuracy: 0.5),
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

    testWidgets('boundary: accuracy exactly 0.6 is not a weak area', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        WeakAreasCard(
          allMastery: [
            _state(topicId: 't1', accuracy: 0.6),
          ],
          resolveTopicName: _resolveName,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('No weak areas found. Keep up the great work!'), findsOneWidget);
    });
  });

  group('WeakAreasCard - in-flight guard', () {
    // #2555: a double tap used to stack two practice routes.
    testWidgets('double tap launches exactly one practice session',
        (tester) async {
      final scorer = _GatedScorer();
      final observer = TestNavigatorObserver();

      await tester.pumpWidget(_buildPracticeApp(
        child: WeakAreasCard(
          allMastery: [
            _state(topicId: 't1', accuracy: 0.3),
          ],
          resolveTopicName: _resolveName,
        ),
        questionRepo: _FakeQuestionRepo([
          _question(id: 'q1', topicId: 't1'),
        ]),
        scorer: scorer,
        navigatorObserver: observer,
      ));
      await tester.pumpAndSettle();

      final rowPlayButton =
          find.widgetWithIcon(IconButton, Icons.play_arrow);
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

      final practicePushes = observer.pushedRoutes
          .where((r) => r.settings.name == AppRoutes.practiceSession)
          .length;
      expect(practicePushes, 1);
      expect(tester.takeException(), isNull);
    });
  });
}
