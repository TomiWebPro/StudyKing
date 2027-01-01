import 'dart:async';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/extraction/ocr_extractor.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/providers/app_providers.dart';
import 'package:studyking/core/providers/service_providers.dart'
    show visionInterpretationServiceProvider;
import 'package:studyking/core/services/vision_interpretation_service.dart';
import 'package:studyking/core/utils/multi_answer_codec.dart';
import 'package:studyking/features/practice/presentation/widgets/practice_session_question_card.dart';
import 'package:studyking/features/questions/presentation/widgets/canvas_drawing_widget.dart';
import 'package:studyking/features/questions/presentation/widgets/graph_drawing_widget.dart';
import 'package:studyking/features/questions/presentation/widgets/math_input_toolbar.dart';
import 'package:studyking/features/questions/presentation/widgets/single_answer_widget.dart';
import 'package:studyking/features/settings/data/models/settings_box.dart';
import 'package:studyking/features/settings/data/repositories/settings_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import '../../../../helpers/locale_switch_harness.dart';

/// Hand-written fake whose [pickFiles] resolves immediately with
/// image bytes, so vision-pick flows run without the platform
/// channel.
class _FakeImageFilePickerPlatform extends FilePickerPlatform {
  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
    bool cancelUploadOnWindowBlur = true,
  }) async =>
      FilePickerResult([
        PlatformFile(name: 'work.png', bytes: Uint8List(16), size: 16),
      ]);
}

/// Hand-written fake that parks [interpretImage] on a caller-controlled
/// future so widget tests can dispose the card mid-interpretation.
class FakeVisionInterpretationService extends VisionInterpretationService {
  FakeVisionInterpretationService(this._interpretation)
      : super(ocrExtractor: OcrExtractor(modelId: 'test-model', localeName: 'en'));

  final Future<Result<String>> _interpretation;

  @override
  Future<Result<String>> interpretImage(Uint8List image) => _interpretation;
}

class _FakeSettingsRepository extends SettingsRepository {
  @override
  Future<Result<SettingsBox>> getSettings() async => Result.success(SettingsBox());
}

void main() {
  Widget buildApp(Widget widget, {List<Override> overrides = const []}) {
    return ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          (ref) => SettingsController(_FakeSettingsRepository()),
        ),
        ...overrides,
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(body: SingleChildScrollView(child: widget)),
      ),
    );
  }

  Question question({
    String id = 'q1',
    String text = 'What is 2+2?',
    QuestionType type = QuestionType.singleChoice,
    String correctAnswer = '4',
    List<String> options = const ['3', '4', '5', '6'],
    ValidationStatus validationStatus = ValidationStatus.pending,
    AnswerVerification answerVerification = AnswerVerification.unverified,
  }) {
    return Question(
      id: id,
      text: text,
      type: type,
      subjectId: 'subj-1',
      topicId: 'topic-1',
      markscheme: Markscheme(questionId: id, correctAnswer: correctAnswer),
      options: options,
      validationStatus: validationStatus,
      answerVerification: answerVerification,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
  }

  group('PracticeSessionQuestionCard', () {
    testWidgets('renders question text and type badge', (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));

      expect(find.text('What is 2+2?'), findsOneWidget);
      expect(find.text('Multiple Choice'), findsOneWidget);
    });

    testWidgets('marks an unreviewed AI-generated question', (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(validationStatus: ValidationStatus.pending),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));

      expect(find.text('AI-generated · not yet reviewed'), findsOneWidget);
    });

    testWidgets('still marks an approved but unverified question (#3309)',
        (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(validationStatus: ValidationStatus.approved),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));

      // Approval alone says nothing about the answer key.
      expect(find.text('AI-generated · not yet reviewed'), findsOneWidget);
    });

    testWidgets('does not mark a key-verified question (#3309)',
        (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(
            validationStatus: ValidationStatus.approved,
            answerVerification: AnswerVerification.verified,
          ),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));

      expect(find.text('AI-generated · not yet reviewed'), findsNothing);
    });

    testWidgets('renders multi choice options', (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.multiChoice),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));

      expect(find.text('Multiple Select'), findsOneWidget);
    });

    testWidgets('calls onAnswerSelected when multi choice option tapped', (tester) async {
      String? captured;
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(
            type: QuestionType.multiChoice,
            options: ['Option A', 'Option B', 'Option C'],
            correctAnswer: 'Option B',
          ),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (v) => captured = v,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Option B'));
      expect(captured, 'Option B');
    });

    testWidgets(
        'multi choice selection round-trips an answer containing a separator',
        (tester) async {
      String? captured;
      Widget build() => buildApp(
            PracticeSessionQuestionCard(
              question: question(
                type: QuestionType.multiChoice,
                options: ['A, B', 'C'],
                correctAnswer: MultiAnswerCodec.encode(['A, B', 'C']),
              ),
              currentAnswer: captured,
              isSubmitted: false,
              isFeedbackVisible: false,
              onAnswerSelected: (v) => captured = v,
            ),
          );
      await tester.pumpWidget(build());
      await tester.pumpAndSettle();

      await tester.tap(find.text('A, B'));
      await tester.pump();
      await tester.pumpWidget(build());
      await tester.tap(find.text('C'));
      expect(MultiAnswerCodec.decode(captured!), ['A, B', 'C']);
    });

    testWidgets('restores multi choice selections from a structured answer',
        (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(
            type: QuestionType.multiChoice,
            options: ['A, B', 'C', 'D'],
            correctAnswer: MultiAnswerCodec.encode(['A, B']),
          ),
          currentAnswer: MultiAnswerCodec.encode(['A, B', 'D']),
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      CheckboxListTile tileFor(String option) =>
          tester.widget<CheckboxListTile>(
              find.widgetWithText(CheckboxListTile, option));
      expect(tileFor('A, B').value, isTrue);
      expect(tileFor('C').value, isFalse);
      expect(tileFor('D').value, isTrue);
    });

    testWidgets(
        'joins two multi-choice selections with the canonical comma separator',
        (tester) async {
      // #1887: the widget must emit the shared codec's encoding, not the
      // legacy '||' join, so grading decodes the same selection.
      String? captured;
      Widget card(String? currentAnswer) => PracticeSessionQuestionCard(
            question: question(
              type: QuestionType.multiChoice,
              options: ['Alpha', 'Beta', 'Gamma'],
              correctAnswer: 'Alpha,Beta',
            ),
            currentAnswer: currentAnswer,
            isSubmitted: false,
            isFeedbackVisible: false,
            onAnswerSelected: (v) => captured = v,
          );

      await tester.pumpWidget(buildApp(card(null)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Alpha'));
      expect(captured, 'Alpha');

      // Rebuild as the controlled parent would, with the new answer.
      await tester.pumpWidget(buildApp(card(captured)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Beta'));
      expect(captured, 'Alpha,Beta');
    });

    testWidgets('restores a legacy ||-joined draft and heals option case',
        (tester) async {
      String? captured;
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(
            type: QuestionType.multiChoice,
            options: ['Alpha', 'Beta', 'Gamma'],
            correctAnswer: 'Alpha,Beta',
          ),
          // Stored by an older widget: legacy separator + case drift.
          currentAnswer: 'alpha||BETA',
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (v) => captured = v,
        ),
      ));
      await tester.pumpAndSettle();

      final checkboxes = tester
          .widgetList<Checkbox>(find.byType(Checkbox))
          .map((c) => c.value)
          .toList();
      expect(checkboxes, [true, true, false]);

      await tester.tap(find.text('Gamma'));
      expect(captured, 'Alpha,Beta,Gamma');
    });

    testWidgets('does not call onAnswerSelected when submitted for multi choice', (tester) async {
      String? captured;
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(
            type: QuestionType.multiChoice,
            options: ['Option A', 'Option B'],
            correctAnswer: 'Option A',
          ),
          currentAnswer: 'Option A',
          isSubmitted: true,
          isFeedbackVisible: true,
          onAnswerSelected: (v) => captured = v,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Option A'));
      expect(captured, isNull);
    });

    testWidgets('shows feedback when submitted and feedback is visible for multi choice', (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(
            type: QuestionType.multiChoice,
            options: ['Option A', 'Option B'],
            correctAnswer: 'Option A',
          ),
          currentAnswer: 'Option A',
          isSubmitted: true,
          isFeedbackVisible: true,
          onAnswerSelected: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(CheckboxListTile), findsNWidgets(2));
    });

    testWidgets('renders typed answer input', (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.typedAnswer),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));

      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('renders essay input with character count', (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.essay),
          currentAnswer: 'Hello',
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));

      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('typed answer field is disabled after submit', (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.typedAnswer),
          currentAnswer: 'my answer',
          isSubmitted: true,
          isFeedbackVisible: true,
          onAnswerSelected: (_) {},
        ),
      ));

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.enabled, isFalse);
    });

    testWidgets('essay field is disabled after submit', (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.essay),
          currentAnswer: 'my essay',
          isSubmitted: true,
          isFeedbackVisible: true,
          onAnswerSelected: (_) {},
        ),
      ));

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.enabled, isFalse);
    });

    testWidgets('renders file upload button for fileUpload type', (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.fileUpload),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));

      expect(find.textContaining('Upload file'), findsOneWidget);
    });

    testWidgets('renders audio recording button for audioRecording type', (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.audioRecording),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));

      expect(find.textContaining('Start recording'), findsOneWidget);
    });

    testWidgets('onAnswerSelected is called for typed answer', (tester) async {
      String? captured;
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.typedAnswer),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (v) => captured = v,
        ),
      ));

      await tester.enterText(find.byType(TextField), 'my answer');
      expect(captured, 'my answer');
    });

    // #1727: clearing a typed answer must emit null, not ''. Emitting ''
    // enabled Submit (and hid Skip) and recorded an empty wrong attempt.
    testWidgets('clearing a typed answer emits null', (tester) async {
      final calls = <String?>[];
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.typedAnswer),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: calls.add,
        ),
      ));

      await tester.enterText(find.byType(TextField), 'my answer');
      await tester.pump();
      expect(calls.last, 'my answer');

      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      expect(calls.last, isNull);
    });

    testWidgets('whitespace-only typed answer emits null', (tester) async {
      final calls = <String?>[];
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.essay),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: calls.add,
        ),
      ));

      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();
      expect(calls.last, isNull);
    });

    testWidgets('shows selected answer for single choice', (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(),
          currentAnswer: '4',
          isSubmitted: true,
          isFeedbackVisible: true,
          onAnswerSelected: (_) {},
        ),
      ));

      expect(find.text('What is 2+2?'), findsOneWidget);
      expect(find.text('Multiple Choice'), findsOneWidget);
      expect(find.byType(SingleAnswerWidget), findsOneWidget);
    });

    testWidgets('renders math expression question type', (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.mathExpression),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Math'), findsOneWidget);
      expect(find.text('What is 2+2?'), findsOneWidget);
    });

    testWidgets('renders math expression answer input with toolbar',
        (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.mathExpression),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsOneWidget);
      expect(find.byType(MathInputToolbar), findsOneWidget);
    });

    testWidgets('typing a math answer reaches onAnswerSelected',
        (tester) async {
      String? captured;
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.mathExpression),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (v) => captured = v,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'x^2 + 1');
      await tester.pump();

      expect(captured, 'x^2 + 1');
    });

    testWidgets('toolbar symbol insert reaches onAnswerSelected',
        (tester) async {
      String? captured;
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.mathExpression),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (v) => captured = v,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'x');
      await tester.pump();
      expect(captured, 'x');

      await tester.tap(find.text('xⁿ'));
      await tester.pump();

      expect(captured, 'x^');
    });

    // #2454: after submit the toolbar must not edit the graded math answer.
    testWidgets('toolbar cannot edit a submitted math answer', (tester) async {
      String? captured;
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.mathExpression),
          currentAnswer: 'x^2',
          isSubmitted: true,
          isFeedbackVisible: true,
          onAnswerSelected: (v) => captured = v,
        ),
      ));
      await tester.pumpAndSettle();

      final toolbar =
          tester.widget<MathInputToolbar>(find.byType(MathInputToolbar));
      expect(toolbar.enabled, isFalse);
      final textField = tester.widget<TextField>(find.byType(TextField));
      expect(textField.enabled, isFalse);

      await tester.tap(find.text('xⁿ'));
      await tester.pump();

      expect(captured, isNull);
      expect(textField.controller!.text, 'x^2');
    });

    testWidgets('shows no options available for single choice without options', (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.singleChoice, options: []),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('No options available'), findsOneWidget);
    });

    testWidgets('calls onAnswerSelected when single choice option tapped', (tester) async {
      String? captured;
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(
            type: QuestionType.singleChoice,
            options: ['3', '4', '5'],
            correctAnswer: '4',
          ),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (v) => captured = v,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('4'));
      expect(captured, '4');
    });

    testWidgets('renders canvas drawing question type', (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.canvas),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Canvas'), findsOneWidget);
      expect(find.text('What is 2+2?'), findsAtLeastNWidgets(1));
    });

    testWidgets('canvas onDrawingComplete calls onAnswerSelected with base64 encoded data', (tester) async {
      String? captured;
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.canvas),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (v) => captured = v,
        ),
      ));
      await tester.pumpAndSettle();

      final canvas = tester.widget<CanvasDrawingWidget>(find.byType(CanvasDrawingWidget));
      canvas.onDrawingComplete(Uint8List(0));

      expect(captured, equals(''));
    });

    testWidgets('canvas onTextRecognized routes recognized handwriting to onAnswerSelected', (tester) async {
      String? captured;
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.canvas),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (v) => captured = v,
        ),
      ));
      await tester.pumpAndSettle();

      final canvas = tester.widget<CanvasDrawingWidget>(find.byType(CanvasDrawingWidget));
      canvas.onTextRecognized?.call('3x + 2');

      expect(captured, equals('3x + 2'));
    });

    testWidgets('shows image vision upload affordance for canvas questions', (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.canvas),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Upload a photo of your work'), findsOneWidget);
    });

    testWidgets('renders graph drawing question type', (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.graphDrawing),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Graph Drawing'), findsOneWidget);
      expect(find.text('What is 2+2?'), findsAtLeastNWidgets(1));
      expect(find.byType(GraphDrawingWidget), findsOneWidget);
    });

    testWidgets('graph onDrawingComplete calls onAnswerSelected with base64 encoded data', (tester) async {
      String? captured;
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.graphDrawing),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (v) => captured = v,
        ),
      ));
      await tester.pumpAndSettle();

      final graph = tester.widget<GraphDrawingWidget>(find.byType(GraphDrawingWidget));
      graph.onDrawingComplete(Uint8List(0));

      expect(captured, equals(''));
    });

    testWidgets('graph question offers the non-pointer alternatives (#3738)', (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.graphDrawing),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Upload a photo of your work'), findsOneWidget);
    });

    testWidgets('canvas question restores the stored answer and submitted state', (tester) async {
      const storedAnswer =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.canvas),
          currentAnswer: storedAnswer,
          isSubmitted: true,
          isFeedbackVisible: true,
          onAnswerSelected: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      final canvas = tester.widget<CanvasDrawingWidget>(
        find.byType(CanvasDrawingWidget),
      );
      expect(canvas.initialDrawing, storedAnswer);
      expect(canvas.isSubmitted, isTrue);
    });

    testWidgets('graph typed description reaches onAnswerSelected (#3738)', (tester) async {
      String? captured;
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.graphDrawing),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (v) => captured = v,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'a line through the origin');
      await tester.pump();

      expect(captured, equals('a line through the origin'));
    });

    testWidgets('clearing the graph description reports a null answer (#3738)', (tester) async {
      String? captured = 'stale';
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.graphDrawing),
          currentAnswer: 'x',
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (v) => captured = v,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();

      expect(captured, isNull);
    });

    testWidgets('graph photo of work reaches onAnswerSelected as base64 image (#3738)', (tester) async {
      final previousPlatform = FilePickerPlatform.instance;
      FilePickerPlatform.instance = _FakeImageFilePickerPlatform();
      addTearDown(() => FilePickerPlatform.instance = previousPlatform);

      String? captured;
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.graphDrawing),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (v) => captured = v,
        ),
      ));
      await tester.pumpAndSettle();

      final button = find.widgetWithText(OutlinedButton, 'Upload a photo of your work');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();

      expect(captured, equals(base64Encode(Uint8List(16))));
    });

    testWidgets('graph question restores the stored answer and submitted state', (tester) async {
      const storedAnswer = '[[{"x":10,"y":20}]]';
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.graphDrawing),
          currentAnswer: storedAnswer,
          isSubmitted: true,
          isFeedbackVisible: true,
          onAnswerSelected: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      final graph = tester.widget<GraphDrawingWidget>(
        find.byType(GraphDrawingWidget),
      );
      expect(graph.initialDrawing, storedAnswer);
      expect(graph.isSubmitted, isTrue);
    });

    testWidgets('renders step by step input', (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.stepByStep),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('shows no options for multi choice with empty options', (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(
            type: QuestionType.multiChoice,
            options: [],
            correctAnswer: '4',
          ),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('No options available'), findsOneWidget);
    });

    testWidgets('handles multi choice deselecting an option', (tester) async {
      String? captured;
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(
            type: QuestionType.multiChoice,
            options: ['Option A', 'Option B'],
            correctAnswer: 'Option A',
          ),
          currentAnswer: 'Option A||Option B',
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (v) => captured = v,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Option A'));
      expect(captured, 'Option B');
    });

    testWidgets('shows restored draft in typed answer field', (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.typedAnswer),
          currentAnswer: 'saved draft',
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, 'saved draft');

      // A parent-driven answer change on the same card instance (same
      // question restored in place) is synced into the field too.
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.typedAnswer),
          currentAnswer: 'changed draft',
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'changed draft',
      );
    });

    testWidgets('shows restored draft in step-by-step answer field',
        (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.stepByStep),
          currentAnswer: 'step draft',
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'step draft',
      );
    });

    testWidgets('shows restored draft in essay field', (tester) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.essay),
          currentAnswer: 'long essay draft',
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
      ));
      await tester.pumpAndSettle();

      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'long essay draft',
      );
    });

    testWidgets('typed draft survives navigating away and back',
        (tester) async {
      String? captured;
      Widget cardFor(String id, String keyId, String? answer) {
        return PracticeSessionQuestionCard(
          key: ValueKey(keyId),
          question: question(id: id, text: 'Question $id?', type: QuestionType.typedAnswer),
          currentAnswer: answer,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (v) => captured = v,
        );
      }

      await tester.pumpWidget(buildApp(cardFor('q1', 'question_0', null)));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'draft one');
      expect(captured, 'draft one');

      // Navigate Next: the next question starts empty.
      await tester.pumpWidget(buildApp(cardFor('q2', 'question_1', null)));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '',
      );

      // Navigate Back: the parent restores the saved draft. It must be
      // visible in the field, and editing continues from that text (so a
      // submit after restore submits the visible text).
      await tester.pumpWidget(buildApp(cardFor('q1', 'question_0', captured)));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'draft one',
      );

      await tester.enterText(find.byType(TextField), 'draft one updated');
      expect(captured, 'draft one updated');
    });

    testWidgets('handles essay onChanged callback', (tester) async {
      String? captured;
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.essay),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (v) => captured = v,
        ),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'my essay');
      expect(captured, 'my essay');
    });

    // The file_picker platform channel the canvas answer's image
    // upload goes through.
    const pickerChannel = MethodChannel('miguelruivo.flutter.plugins.filepicker');

    testWidgets(
      'does not setState after dispose when the file picker resolves after the card is disposed',
      (tester) async {
        final logs = <String>[];
        final previousDebugPrint = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) {
          if (message != null) logs.add(message);
        };
        addTearDown(() {
          tester.binding.defaultBinaryMessenger
              .setMockMethodCallHandler(pickerChannel, null);
        });
        try {
          final pick = Completer<List<Map<Object?, Object?>?>?>();
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            pickerChannel,
            (call) => pick.future,
          );
          await tester.pumpWidget(buildApp(
            PracticeSessionQuestionCard(
              question: question(type: QuestionType.canvas),
              currentAnswer: null,
              isSubmitted: false,
              isFeedbackVisible: false,
              onAnswerSelected: (_) {},
            ),
          ));
          await tester.pumpAndSettle();

          await tester.tap(find.text('Upload a photo of your work'));
          await tester.pump();

          // The user leaves the practice session while the native
          // picker is still in flight, then cancels it.
          await tester.pumpWidget(const SizedBox());
          logs.clear();
          pick.complete(null);
          await tester.pump();

          expect(
            logs.where((line) => line.contains('CanvasAnswerWithVision')),
            isEmpty,
          );
          expect(tester.takeException(), isNull);
        } finally {
          debugPrint = previousDebugPrint;
        }
      },
    );

    testWidgets(
      'does not setState after dispose when image interpretation completes after the card is disposed',
      (tester) async {
        final logs = <String>[];
        final previousDebugPrint = debugPrint;
        debugPrint = (String? message, {int? wrapWidth}) {
          if (message != null) logs.add(message);
        };
        addTearDown(() {
          tester.binding.defaultBinaryMessenger
              .setMockMethodCallHandler(pickerChannel, null);
        });
        try {
          final interpretation = Completer<Result<String>>();
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            pickerChannel,
            (call) async => <Map<Object?, Object?>>[
              <Object?, Object?>{
                'name': 'work.png',
                'path': '/work.png',
                'bytes': Uint8List.fromList(<int>[1, 2, 3]),
                'size': 3,
              },
            ],
          );
          await tester.pumpWidget(buildApp(
            PracticeSessionQuestionCard(
              question: question(type: QuestionType.canvas),
              currentAnswer: null,
              isSubmitted: false,
              isFeedbackVisible: false,
              onAnswerSelected: (_) {},
            ),
            overrides: [
              visionInterpretationServiceProvider.overrideWithValue(
                FakeVisionInterpretationService(interpretation.future),
              ),
            ],
          ));
          await tester.pumpAndSettle();

          await tester.tap(find.text('Upload a photo of your work'));
          await tester.pump();

          // The OCR/LLM interpretation is still running when the card
          // is disposed (session exit), then it completes.
          await tester.pumpWidget(const SizedBox());
          logs.clear();
          interpretation.complete(Result.success('4'));
          await tester.pump();

          expect(
            logs.where((line) => line.contains('CanvasAnswerWithVision')),
            isEmpty,
          );
          expect(tester.takeException(), isNull);
        } finally {
          debugPrint = previousDebugPrint;
        }
      },
    );
  });

  group('PracticeSessionQuestionCard - #3678 vision outcome live region',
      () {
    Future<void> pumpCanvasAndTapUpload(
      WidgetTester tester,
      Completer<Result<String>> interpretation,
    ) async {
      await tester.pumpWidget(buildApp(
        PracticeSessionQuestionCard(
          question: question(type: QuestionType.canvas),
          currentAnswer: null,
          isSubmitted: false,
          isFeedbackVisible: false,
          onAnswerSelected: (_) {},
        ),
        overrides: [
          visionInterpretationServiceProvider.overrideWithValue(
            FakeVisionInterpretationService(interpretation.future),
          ),
        ],
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Upload a photo of your work'));
      await tester.pump();
    }

    Finder liveRegionAncestorOf(Finder child) => find.ancestor(
          of: child,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics &&
                widget.properties.liveRegion == true,
          ),
        );

    testWidgets('announces a successful recognition in a live region',
        (tester) async {
      final handle = tester.ensureSemantics();
      final previousPlatform = FilePickerPlatform.instance;
      FilePickerPlatform.instance = _FakeImageFilePickerPlatform();
      final interpretation = Completer<Result<String>>();
      try {
        await pumpCanvasAndTapUpload(tester, interpretation);
        interpretation.complete(Result.success('4'));
        await tester.pumpAndSettle();

        final preview = find.text('Recognized from image: 4');
        expect(preview, findsOneWidget);
        expect(liveRegionAncestorOf(preview), findsOneWidget);
        expect(
          tester.getSemantics(preview),
          isSemantics(isLiveRegion: true),
        );
      } finally {
        FilePickerPlatform.instance = previousPlatform;
        handle.dispose();
      }
    });

    testWidgets('announces a failed interpretation in a live region',
        (tester) async {
      final handle = tester.ensureSemantics();
      final previousPlatform = FilePickerPlatform.instance;
      FilePickerPlatform.instance = _FakeImageFilePickerPlatform();
      final interpretation = Completer<Result<String>>();
      try {
        await pumpCanvasAndTapUpload(tester, interpretation);
        interpretation.complete(Result.failure('vision unavailable'));
        await tester.pumpAndSettle();

        final failure = find.text(
          'Could not read the image. Please try again or type your answer.',
        );
        expect(failure, findsOneWidget);
        expect(liveRegionAncestorOf(failure), findsOneWidget);
        expect(
          tester.getSemantics(failure),
          isSemantics(isLiveRegion: true),
        );
      } finally {
        FilePickerPlatform.instance = previousPlatform;
        handle.dispose();
      }
    });
  });

  group('PracticeSessionQuestionCard - locale switch', () {
    testWidgets('vision error message follows locale switch',
        (tester) async {
      final previousPlatform = FilePickerPlatform.instance;
      FilePickerPlatform.instance = _FakeImageFilePickerPlatform();
      final interpretation = Completer<Result<String>>();
      try {
        final harnessKey = GlobalKey<LocaleSwitchHarnessState>();
        await tester.pumpWidget(LocaleSwitchHarness(
          key: harnessKey,
          child: ProviderScope(
            overrides: [
              settingsProvider.overrideWith(
                (ref) => SettingsController(_FakeSettingsRepository()),
              ),
              visionInterpretationServiceProvider.overrideWithValue(
                FakeVisionInterpretationService(interpretation.future),
              ),
            ],
            child: Scaffold(
              body: SingleChildScrollView(
                child: PracticeSessionQuestionCard(
                  question: question(type: QuestionType.canvas),
                  currentAnswer: null,
                  isSubmitted: false,
                  isFeedbackVisible: false,
                  onAnswerSelected: (_) {},
                ),
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();

        final button = find.widgetWithText(
          OutlinedButton,
          'Upload a photo of your work',
        );
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pump();

        interpretation.complete(Result.failure('vision unavailable'));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Could not read the image. Please try again or type your answer.',
          ),
          findsOneWidget,
        );

        harnessKey.currentState!.switchLocale(const Locale('es'));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'No se pudo leer la imagen. Inténtelo de nuevo o escriba su respuesta.',
          ),
          findsOneWidget,
        );
        expect(
          find.text(
            'Could not read the image. Please try again or type your answer.',
          ),
          findsNothing,
        );
      } finally {
        FilePickerPlatform.instance = previousPlatform;
      }
    });
  });
}
