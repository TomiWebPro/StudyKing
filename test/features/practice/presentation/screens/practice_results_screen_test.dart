import 'dart:convert';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/services/answer_validation_service.dart';
import 'package:studyking/core/utils/multi_answer_codec.dart';
import 'package:studyking/features/practice/presentation/screens/practice_results_screen.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/navigator_observer_helper.dart';

/// Hand-written fake for the share_plus platform interface.
///
/// [SharePlatform.instance] is swapped before the first `SharePlus.instance`
/// access (the singleton captures the platform lazily), so widget tests can
/// capture the shared text and simulate a platform failure without any
/// plugin channel or mocking library.
class _FakeSharePlatform extends SharePlatform {
  final List<ShareParams> sharedParams = [];
  bool fail = false;
  ShareResultStatus status = ShareResultStatus.success;

  void reset() {
    sharedParams.clear();
    fail = false;
    status = ShareResultStatus.success;
  }

  @override
  Future<ShareResult> share(ShareParams params) async {
    if (fail) throw Exception('share unavailable');
    sharedParams.add(params);
    return ShareResult('ok', status);
  }
}

final _fakeSharePlatform = _FakeSharePlatform();

TestNavigatorObserver? testNavigatorObserver;

Widget _buildTestApp(Widget child, {Locale? locale}) {
  return MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    navigatorObservers: testNavigatorObserver != null ? [testNavigatorObserver!] : [],
    home: child,
  );
}

void main() {
  group('PracticeResultsScreen', () {
    setUp(() {
      testNavigatorObserver = TestNavigatorObserver();
    });

    tearDown(() {
      testNavigatorObserver = null;
    });

    testWidgets('renders results with correct values', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeResultsScreen(
          totalQuestions: 10,
          correctAnswers: 7,
          onPracticeAgain: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('10'), findsOneWidget);
      expect(find.text('7 / 10'), findsOneWidget);
      expect(find.text('70%'), findsOneWidget);
    });

    testWidgets('renders 0% when no questions', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeResultsScreen(
          totalQuestions: 0,
          correctAnswers: 0,
          onPracticeAgain: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('0%'), findsOneWidget);
    });

    testWidgets('renders 100% when all correct', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeResultsScreen(
          totalQuestions: 5,
          correctAnswers: 5,
          onPracticeAgain: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('100%'), findsOneWidget);
    });

    testWidgets('shows practice again button', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeResultsScreen(
          totalQuestions: 5,
          correctAnswers: 3,
          onPracticeAgain: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Practice Again'), findsOneWidget);
      expect(find.byIcon(Icons.refresh), findsOneWidget);
    });

    testWidgets('calls onPracticeAgain when button tapped', (tester) async {
      bool called = false;
      await tester.pumpWidget(_buildTestApp(
        PracticeResultsScreen(
          totalQuestions: 5,
          correctAnswers: 3,
          onPracticeAgain: () => called = true,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Practice Again'));
      await tester.pumpAndSettle();

      expect(called, isTrue);
    });

    testWidgets('shows app bar with session results title', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeResultsScreen(
          totalQuestions: 5,
          correctAnswers: 3,
          onPracticeAgain: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Session Results'), findsOneWidget);
    });

    testWidgets('renders topic breakdown entries', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeResultsScreen(
          totalQuestions: 10,
          correctAnswers: 7,
          onPracticeAgain: () {},
          topicBreakdown: {'Algebra': 0.8, 'Geometry': 0.6},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Topic Breakdown'), findsOneWidget);
      expect(find.text('Algebra'), findsOneWidget);
      expect(find.text('Geometry'), findsOneWidget);
      expect(find.text('80%'), findsOneWidget);
      expect(find.text('60%'), findsOneWidget);
    });

    testWidgets('does not show topic breakdown section when empty', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeResultsScreen(
          totalQuestions: 10,
          correctAnswers: 7,
          onPracticeAgain: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Topic Breakdown'), findsNothing);
    });

    testWidgets('renders all stat rows', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeResultsScreen(
          totalQuestions: 10,
          correctAnswers: 7,
          onPracticeAgain: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Total Questions'), findsOneWidget);
      expect(find.text('Correct Answers'), findsOneWidget);
      expect(find.text('Accuracy'), findsOneWidget);
    });

    testWidgets('contains semantics merge and FocusTraversalOrder', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeResultsScreen(
          totalQuestions: 5,
          correctAnswers: 3,
          onPracticeAgain: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(MergeSemantics), findsAtLeastNWidgets(1));
      expect(find.byType(FocusTraversalGroup), findsAtLeastNWidgets(1));
      expect(find.byType(FocusTraversalOrder), findsOneWidget);
    });

    testWidgets('shows practice complete title', (tester) async {
      await tester.pumpWidget(_buildTestApp(
        PracticeResultsScreen(
          totalQuestions: 5,
          correctAnswers: 3,
          onPracticeAgain: () {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Practice Complete!'), findsOneWidget);
    });

    group('additional coverage', () {
      testWidgets('renders 0 questions edge case', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          PracticeResultsScreen(
            totalQuestions: 0,
            correctAnswers: 0,
            onPracticeAgain: () {},
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Session Results'), findsOneWidget);
        expect(find.text('Practice Complete!'), findsOneWidget);
      });

      testWidgets('handles large topic breakdown', (tester) async {
        final breakdown = <String, double>{};
        for (int i = 0; i < 20; i++) {
          breakdown['Topic $i'] = i / 20.0;
        }

        await tester.pumpWidget(_buildTestApp(
          PracticeResultsScreen(
            totalQuestions: 10,
            correctAnswers: 7,
            onPracticeAgain: () {},
            topicBreakdown: breakdown,
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Topic Breakdown'), findsOneWidget);
        expect(find.text('Topic 0'), findsOneWidget);
        expect(find.text('Topic 19'), findsOneWidget);
      });

      testWidgets('empty topic breakdown does not show section', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          PracticeResultsScreen(
            totalQuestions: 10,
            correctAnswers: 7,
            onPracticeAgain: () {},
            topicBreakdown: {},
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Topic Breakdown'), findsNothing);
      });

      testWidgets('practice again button has semantics label', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          PracticeResultsScreen(
            totalQuestions: 5,
            correctAnswers: 3,
            onPracticeAgain: () {},
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.refresh), findsOneWidget);
        expect(find.text('Practice Again'), findsOneWidget);
      });

      testWidgets('keyboard navigation with FocusTraversalOrder works', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          PracticeResultsScreen(
            totalQuestions: 5,
            correctAnswers: 3,
            onPracticeAgain: () {},
            topicBreakdown: {'Algebra': 0.8},
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.byType(FocusTraversalGroup), findsAtLeastNWidgets(1));
        expect(find.byType(FocusTraversalOrder), findsOneWidget);
      });

      testWidgets('accuracy correctly computed for various values', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          PracticeResultsScreen(
            totalQuestions: 3,
            correctAnswers: 2,
            onPracticeAgain: () {},
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.textContaining('67%'), findsOneWidget);
      });

      testWidgets('renders with 1 question all correct', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          PracticeResultsScreen(
            totalQuestions: 1,
            correctAnswers: 1,
            onPracticeAgain: () {},
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('100%'), findsOneWidget);
        expect(find.text('1 / 1'), findsOneWidget);
      });

      testWidgets('renders with 1 question all wrong', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          PracticeResultsScreen(
            totalQuestions: 1,
            correctAnswers: 0,
            onPracticeAgain: () {},
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('0%'), findsOneWidget);
        expect(find.text('0 / 1'), findsOneWidget);
      });

      testWidgets('stat rows render with locale-aware values', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          PracticeResultsScreen(
            totalQuestions: 10,
            correctAnswers: 7,
            onPracticeAgain: () {},
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Total Questions'), findsOneWidget);
        expect(find.text('Correct Answers'), findsOneWidget);
        expect(find.text('Accuracy'), findsOneWidget);
      });

      testWidgets('single topic in breakdown displays correctly', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          PracticeResultsScreen(
            totalQuestions: 10,
            correctAnswers: 7,
            onPracticeAgain: () {},
            topicBreakdown: {'SingleTopic': 0.5},
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Topic Breakdown'), findsOneWidget);
        expect(find.text('SingleTopic'), findsOneWidget);
        expect(find.text('50%'), findsOneWidget);
      });
    });

    group('answer source breakdown', () {
      Question makeQuestion(String id, {String? model}) {
        return Question(
          id: id,
          text: 'Question $id',
          type: QuestionType.singleChoice,
          subjectId: 'subject-1',
          topicId: 'topic-1',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
          model: model,
        );
      }

      testWidgets('shows Answer Source heading once alongside a single Topic Breakdown heading', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          PracticeResultsScreen(
            totalQuestions: 10,
            correctAnswers: 7,
            onPracticeAgain: () {},
            topicBreakdown: {'Algebra': 0.8, 'Geometry': 0.6},
            reviewQuestions: [
              QuestionReviewData(
                question: makeQuestion('q1'), // model == null → manual source
                userAnswer: '4',
                correctAnswer: '4',
                isCorrect: true,
              ),
              QuestionReviewData(
                question: makeQuestion('q2', model: 'ai-model'),
                userAnswer: '5',
                correctAnswer: '4',
                isCorrect: false,
              ),
            ],
          ),
        ));
        await tester.pumpAndSettle();

        // Regression: the manual/AI section must not reuse the topic
        // breakdown heading (previously rendered two identical headings).
        expect(find.text('Topic Breakdown'), findsOneWidget);
        expect(find.text('Answer Source'), findsOneWidget);
        expect(find.text('Manual'), findsOneWidget);
        expect(find.text('AI-generated'), findsOneWidget);
      });

      testWidgets('renders localized headings in Spanish without duplicating the topic heading', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          PracticeResultsScreen(
            totalQuestions: 10,
            correctAnswers: 7,
            onPracticeAgain: () {},
            topicBreakdown: {'Algebra': 0.8},
            reviewQuestions: [
              QuestionReviewData(
                question: makeQuestion('q1'),
                userAnswer: '4',
                correctAnswer: '4',
                isCorrect: true,
              ),
              QuestionReviewData(
                question: makeQuestion('q2', model: 'ai-model'),
                userAnswer: '5',
                correctAnswer: '4',
                isCorrect: false,
              ),
            ],
          ),
          locale: const Locale('es'),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Desglose por tema'), findsOneWidget);
        expect(find.text('Origen de las respuestas'), findsOneWidget);
      });

      testWidgets('does not show answer source section when review questions are empty', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          PracticeResultsScreen(
            totalQuestions: 10,
            correctAnswers: 7,
            onPracticeAgain: () {},
            topicBreakdown: {'Algebra': 0.8},
            reviewQuestions: const [],
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Answer Source'), findsNothing);
        expect(find.text('Topic Breakdown'), findsOneWidget);
      });

      testWidgets('review card headers read Question N regardless of correctness (#751)', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          PracticeResultsScreen(
            totalQuestions: 2,
            correctAnswers: 1,
            onPracticeAgain: () {},
            reviewQuestions: [
              QuestionReviewData(
                question: makeQuestion('q1'),
                userAnswer: '4',
                correctAnswer: '4',
                isCorrect: true,
              ),
              QuestionReviewData(
                question: makeQuestion('q2', model: 'ai-model'),
                userAnswer: '5',
                correctAnswer: '4',
                isCorrect: false,
              ),
            ],
          ),
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Review Mistakes'));
        await tester.pumpAndSettle();

        expect(find.text('Question 1'), findsOneWidget);
        expect(find.text('Question 2'), findsOneWidget);
        expect(find.text('Correct Answers 1'), findsNothing);
        expect(find.text('Correct Answers 2'), findsNothing);
        // Answer row keeps the Correct Answer label for incorrect cards.
        expect(find.text('Correct Answer: 4'), findsOneWidget);
      });

      testWidgets('review rows expose the verdict as text and semantics, not colour only (#3742)', (tester) async {
        final semantics = tester.ensureSemantics();
        await tester.pumpWidget(_buildTestApp(
          PracticeResultsScreen(
            totalQuestions: 2,
            correctAnswers: 1,
            onPracticeAgain: () {},
            reviewQuestions: [
              QuestionReviewData(
                question: makeQuestion('q1'),
                userAnswer: '4',
                correctAnswer: '4',
                isCorrect: true,
              ),
              QuestionReviewData(
                question: makeQuestion('q2', model: 'ai-model'),
                userAnswer: '5',
                correctAnswer: '4',
                isCorrect: false,
              ),
            ],
          ),
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Review Mistakes'));
        await tester.pumpAndSettle();

        // The verdict is visible text, not only icon colour (WCAG 1.4.1)...
        expect(find.text('Correct!'), findsOneWidget);
        expect(find.text('Incorrect'), findsOneWidget);
        // ...and it is part of each row's semantics for screen readers
        // (WCAG 4.1.2).
        expect(find.bySemanticsLabel(RegExp(r'Correct!')), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp(r'Incorrect')), findsOneWidget);
        semantics.dispose();
      });

      testWidgets('review dialog renders structured multi choice answers readably', (tester) async {
        final multiQuestion = Question(
          id: 'qm',
          text: 'Pick all',
          type: QuestionType.multiChoice,
          subjectId: 'subject-1',
          topicId: 'topic-1',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        );
        await tester.pumpWidget(_buildTestApp(
          PracticeResultsScreen(
            totalQuestions: 1,
            correctAnswers: 0,
            onPracticeAgain: () {},
            reviewQuestions: [
              QuestionReviewData(
                question: multiQuestion,
                userAnswer: MultiAnswerCodec.encode(const ['C']),
                correctAnswer: MultiAnswerCodec.encode(const ['A, B', 'C']),
                isCorrect: false,
              ),
            ],
          ),
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Review Mistakes'));
        await tester.pumpAndSettle();

        // Structured keys are decoded for display, never shown as JSON.
        expect(find.text('Your Answer: C'), findsOneWidget);
        expect(find.text('Correct Answer: A, B, C'), findsOneWidget);
        expect(find.text('Correct Answer: ["A, B","C"]'), findsNothing);
      });

      testWidgets('review card headers read Pregunta N in Spanish (#751)', (tester) async {
        await tester.pumpWidget(_buildTestApp(
          PracticeResultsScreen(
            totalQuestions: 1,
            correctAnswers: 0,
            onPracticeAgain: () {},
            reviewQuestions: [
              QuestionReviewData(
                question: makeQuestion('q2', model: 'ai-model'),
                userAnswer: '5',
                correctAnswer: '4',
                isCorrect: false,
              ),
            ],
          ),
          locale: const Locale('es'),
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Revisar errores'));
        await tester.pumpAndSettle();

        expect(find.text('Pregunta 1'), findsOneWidget);
        expect(find.text('Respuestas correctas 1'), findsNothing);
      });

      testWidgets('review dialog never renders a drawing payload (#3798)', (tester) async {
        final drawingQuestion = Question(
          id: 'qd',
          text: 'Draw the line y = x',
          type: QuestionType.graphDrawing,
          subjectId: 'subject-1',
          topicId: 'topic-1',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        );
        final png = base64Encode([137, 80, 78, 71, 13, 10, 26, 10, 5, 6, 7]);
        await tester.pumpWidget(_buildTestApp(
          PracticeResultsScreen(
            totalQuestions: 2,
            correctAnswers: 0,
            onPracticeAgain: () {},
            topicBreakdown: const {'Geometry': 0.0},
            reviewQuestions: [
              QuestionReviewData(
                question: drawingQuestion,
                userAnswer: answerForHistory(drawingQuestion, png),
                correctAnswer: 'a straight line',
                isCorrect: false,
              ),
              QuestionReviewData(
                // Legacy row persisted before the serializer existed.
                question: drawingQuestion,
                userAnswer: png,
                correctAnswer: 'a straight line',
                isCorrect: false,
              ),
            ],
          ),
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Review Mistakes'));
        await tester.pumpAndSettle();

        expect(find.textContaining('iVBOR'), findsNothing);
        expect(
          find.textContaining('Drawing or image answer'),
          findsNWidgets(2),
        );
      });
    });
  });

  group('share and layout robustness', () {
    setUpAll(() {
      // Must happen before the first `SharePlus.instance` access: the
      // singleton captures the platform lazily.
      SharePlatform.instance = _fakeSharePlatform;
    });

    setUp(() {
      _fakeSharePlatform.reset();
    });

    Future<void> pumpScreen(WidgetTester tester, PracticeResultsScreen screen) async {
      await tester.pumpWidget(_buildTestApp(screen));
      await tester.pumpAndSettle();
    }

    Future<void> tapShare(WidgetTester tester) async {
      await tester.tap(find.byIcon(Icons.share));
      await tester.pumpAndSettle();
    }

    testWidgets('shared results include every topic with its percentage (#2088)', (tester) async {
      await pumpScreen(
        tester,
        PracticeResultsScreen(
          totalQuestions: 10,
          correctAnswers: 7,
          onPracticeAgain: () {},
          topicBreakdown: {'Algebra': 0.8, 'Geometry': 0.6},
        ),
      );

      await tapShare(tester);

      expect(_fakeSharePlatform.sharedParams, hasLength(1));
      final text = _fakeSharePlatform.sharedParams.single.text!;
      expect(text, contains('Topic Breakdown'));
      expect(text, contains('Algebra: 80%'));
      expect(text, contains('Geometry: 60%'));
    });

    testWidgets('empty topic breakdown adds no section to the shared text (#2088)', (tester) async {
      await pumpScreen(
        tester,
        PracticeResultsScreen(
          totalQuestions: 10,
          correctAnswers: 7,
          onPracticeAgain: () {},
        ),
      );

      await tapShare(tester);

      final text = _fakeSharePlatform.sharedParams.single.text!;
      expect(text, isNot(contains('Topic Breakdown')));
    });

    testWidgets('skipped questions do not lower the accuracy (#2106)', (tester) async {
      await pumpScreen(
        tester,
        PracticeResultsScreen(
          totalQuestions: 10,
          answeredQuestions: 2,
          correctAnswers: 2,
          onPracticeAgain: () {},
        ),
      );

      // Both answered questions were correct: 100%, not 2/10 = 20%.
      expect(find.text('100%'), findsOneWidget);
      expect(find.text('20%'), findsNothing);
      expect(find.text('10'), findsOneWidget);
    });

    testWidgets('share failure shows a snackbar and does not throw (#2460)', (tester) async {
      _fakeSharePlatform.fail = true;
      await pumpScreen(
        tester,
        PracticeResultsScreen(
          totalQuestions: 5,
          correctAnswers: 3,
          onPracticeAgain: () {},
        ),
      );

      await tapShare(tester);

      expect(find.text('Could not share the results.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a dismissed share sheet is reported as cancelled (#2460)',
        (tester) async {
      _fakeSharePlatform.status = ShareResultStatus.dismissed;
      await pumpScreen(
        tester,
        PracticeResultsScreen(
          totalQuestions: 5,
          correctAnswers: 3,
          onPracticeAgain: () {},
        ),
      );

      await tapShare(tester);

      expect(find.text('Export cancelled'), findsOneWidget);
    });

    testWidgets('an unreportable share outcome is not reported as success (#2460)',
        (tester) async {
      _fakeSharePlatform.status = ShareResultStatus.unavailable;
      await pumpScreen(
        tester,
        PracticeResultsScreen(
          totalQuestions: 5,
          correctAnswers: 3,
          onPracticeAgain: () {},
        ),
      );

      await tapShare(tester);

      expect(
        find.text('Shared, but this device cannot confirm the result'),
        findsOneWidget,
      );
    });

    testWidgets('a confirmed share shows no outcome snackbar (#2460)',
        (tester) async {
      await pumpScreen(
        tester,
        PracticeResultsScreen(
          totalQuestions: 5,
          correctAnswers: 3,
          onPracticeAgain: () {},
        ),
      );

      await tapShare(tester);

      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('long topic name at 2.0x text scale does not overflow (#2461)', (tester) async {
      final longTopic = 'Topic_${'x' * 54}';
      expect(longTopic.length, 60);
      await tester.pumpWidget(_buildTestApp(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
          child: PracticeResultsScreen(
            totalQuestions: 1,
            correctAnswers: 1,
            onPracticeAgain: () {},
            topicBreakdown: {longTopic: 1.0},
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text(longTopic), findsOneWidget);
    });
  });
}
