import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'dart:ui' show CheckedState;

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/core/utils/label_helpers.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/questions/providers/question_providers.dart'
    show
        questionRepositoryProvider,
        questionVariantServiceProvider,
        sourceRepositoryProvider;
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/repositories/question_mastery_state_repository.dart';
import 'package:studyking/features/practice/data/repositories/question_evaluation_repository.dart';
import 'package:studyking/features/practice/providers/practice_providers.dart';
import 'package:studyking/features/questions/data/models/question_evaluation_model.dart';
import 'package:studyking/features/questions/presentation/question_bank_screen.dart';
import 'package:studyking/features/questions/services/question_variant_service.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import '../../../helpers/locale_switch_harness.dart';
import '../../../helpers/navigator_observer_helper.dart';

class _FakeQuestionRepo extends QuestionRepository {
  final List<Question> _questions;
  bool _shouldThrow = false;
  bool _saveShouldFail = false;

  _FakeQuestionRepo(this._questions);

  void setShouldThrow(bool v) => _shouldThrow = v;

  set saveShouldFail(bool v) => _saveShouldFail = v;

  bool _createShouldFail = false;

  set createShouldFail(bool v) => _createShouldFail = v;

  bool _getAllShouldFail = false;

  set getAllShouldFail(bool v) => _getAllShouldFail = v;

  final Set<String> _deleteFailIds = {};

  set deleteFailIds(Set<String> ids) {
    _deleteFailIds
      ..clear()
      ..addAll(ids);
  }

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Question>>> getAll() async {
    if (_shouldThrow) throw Exception('Question repo failed');
    if (_getAllShouldFail) return Result.failure('Hive read failed');
    return Result.success(List.from(_questions));
  }

  @override
  Future<Result<Question?>> get(String key) async =>
      Result.success(_questions.where((q) => q.id == key).firstOrNull);

  @override
  Future<Result<void>> save(String key, Question item) async {
    if (_saveShouldFail) return Result.failure('Hive write failed');
    final index = _questions.indexWhere((q) => q.id == key);
    if (index != -1) {
      _questions[index] = item;
    } else {
      _questions.add(item);
    }
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String key) async {
    if (_deleteFailIds.contains(key)) {
      return Result.failure('Hive write failed');
    }
    _questions.removeWhere((q) => q.id == key);
    return Result.success(null);
  }

  @override
  Future<Result<void>> create(Question question) async {
    if (_createShouldFail) return Result.failure('Hive write failed');
    _questions.add(question);
    return Result.success(null);
  }

  /// When set, creates stay pending until the test completes it, so a test
  /// can attempt a second import while the first save loop is in flight.
  Completer<bool>? createGate;

  @override
  Future<Result<bool>> createIfTextUnique(Question question) async {
    final gate = createGate;
    if (gate != null) {
      await gate.future;
    }
    if (_createShouldFail) return Result.failure('Hive write failed');
    final text = question.text.trim().toLowerCase();
    if (_questions.any((q) => q.text.trim().toLowerCase() == text)) {
      return Result.success(false);
    }
    _questions.add(question);
    return Result.success(true);
  }

  @override
  Future<Result<void>> setValidationStatus(
    String questionId,
    ValidationStatus status, {
    AnswerVerification? answerVerification,
    VerificationSource? verificationSource,
  }) async {
    final index = _questions.indexWhere((q) => q.id == questionId);
    if (index == -1) return Result.failure('Question_not_found');
    _questions[index] = _questions[index].copyWith(
      validationStatus: status,
      answerVerification: answerVerification,
      verificationSource: verificationSource,
    );
    return Result.success(null);
  }
}

class _FakeSubjectRepo extends SubjectRepository {
  final List<Subject> _subjects;
  bool getAllShouldFail = false;

  _FakeSubjectRepo(this._subjects);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Subject>>> getAll() async => getAllShouldFail
      ? Result.failure('Hive read failed')
      : Result.success(List.from(_subjects));

  @override
  Future<Result<Subject?>> get(String key) async =>
      Result.success(_subjects.where((s) => s.id == key).firstOrNull);
}

class _FakeTopicRepo extends TopicRepository {
  final List<Topic> _topics;

  _FakeTopicRepo(this._topics);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Topic>>> getAll() async =>
      Result.success(List.from(_topics));

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async =>
      Result.success(_topics.where((t) => t.subjectId == subjectId).toList());
}

class _FakeSourceRepo extends SourceRepository {
  final List<Source> _sources;
  final List<Source> saved = [];
  bool saveShouldFail = false;

  _FakeSourceRepo(this._sources);

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Source>>> getAll() async =>
      Result.success(List.from(_sources));

  @override
  Future<Result<void>> save(String key, Source item) async {
    if (saveShouldFail) return Result.failure('Hive write failed');
    final index = _sources.indexWhere((s) => s.id == key);
    if (index == -1) {
      _sources.add(item);
    } else {
      _sources[index] = item;
    }
    saved.add(item);
    return Result.success(null);
  }
}

/// Minimal [LlmService] stand-in: the fake variant service below overrides
/// every method the screen calls, so members are never reached.
class _DummyLlmService implements LlmService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Hand-written fake that records calls and lets each test decide how the
/// generation future resolves (a parked [Completer] models the in-flight run).
class _FakeVariantService extends QuestionVariantService {
  _FakeVariantService(this._onGenerate)
    : super(
        questionRepo: _FakeQuestionRepo([]),
        llmService: _DummyLlmService(),
        modelId: 'test-model',
      );

  final Future<Result<List<Question>>> Function(Question source) _onGenerate;
  final List<Question> generateCalls = [];

  @override
  Future<Result<List<Question>>> generateVariants(
    Question source, {
    int count = 3,
    String? taskType,
  }) {
    generateCalls.add(source);
    return _onGenerate(source);
  }
}

/// Points path_provider at a real temp directory so the export writes a file.
class _FakePathProvider extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  _FakePathProvider(this.temporaryPath);

  final String temporaryPath;

  @override
  Future<String?> getTemporaryPath() async => temporaryPath;
}

/// Captures what the export hands to share_plus instead of opening a share UI.
class _CapturingSharePlatform extends SharePlatform {
  final calls = <ShareParams>[];

  /// Contents of the shared files, read while the share sheet still has
  /// them: the export utility deletes the temporary file afterwards.
  final sharedContents = <String>[];

  @override
  Future<ShareResult> share(ShareParams params) async {
    calls.add(params);
    for (final file in params.files ?? []) {
      if (file.path.isNotEmpty && File(file.path).existsSync()) {
        sharedContents.add(File(file.path).readAsStringSync());
      }
    }
    return const ShareResult('shared', ShareResultStatus.success);
  }
}

Finder _dialogField(String label) => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.labelText == label,
);

Future<void> _chooseDialogDropdown(
  WidgetTester tester,
  int index,
  String label,
) async {
  final fields = find.descendant(
    of: find.byType(AlertDialog),
    matching: find.byType(DropdownButton<String>),
  );
  await tester.ensureVisible(fields.at(index));
  await tester.pumpAndSettle();
  await tester.tap(fields.at(index));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

class _FakeMasteryStateRepo extends QuestionMasteryStateRepository {
  _FakeMasteryStateRepo(this.rows);

  final List<QuestionMasteryState> rows;

  @override
  Future<Result<List<QuestionMasteryState>>> deleteByQuestionId(
    String questionId,
  ) async {
    final removed = rows.where((r) => r.questionId == questionId).toList();
    rows.removeWhere((r) => r.questionId == questionId);
    return Result.success(removed);
  }

  @override
  Future<Result<void>> updateQuestionMasteryState(
    QuestionMasteryState state,
  ) async {
    rows.add(state);
    return Result.success(null);
  }
}

class _FakeEvaluationRepo extends QuestionEvaluationRepository {
  final deleted = <String>[];

  @override
  Future<Result<QuestionEvaluation?>> deleteByQuestionId(
    String questionId,
  ) async {
    deleted.add(questionId);
    return Result.success(null);
  }
}

Widget _buildWidget({
  QuestionMasteryStateRepository? masteryRepo,
  QuestionEvaluationRepository? evaluationRepo,
  QuestionRepository? questionRepo,
  SubjectRepository? subjectRepo,
  TopicRepository? topicRepo,
  SourceRepository? sourceRepo,
  QuestionVariantService? variantService,
  TestNavigatorObserver? navigatorObserver,
  String? initialQuestionId,
}) {
  return ProviderScope(
    overrides: [
      if (masteryRepo != null)
        questionMasteryStateRepositoryProvider.overrideWithValue(masteryRepo),
      if (evaluationRepo != null)
        questionEvaluationRepositoryProvider.overrideWithValue(evaluationRepo),
      if (questionRepo != null)
        questionRepositoryProvider.overrideWithValue(questionRepo),
      if (subjectRepo != null)
        subjectRepositoryProvider.overrideWithValue(subjectRepo),
      if (topicRepo != null)
        topicRepositoryProvider.overrideWithValue(topicRepo),
      if (sourceRepo != null)
        sourceRepositoryProvider.overrideWithValue(sourceRepo),
      if (variantService != null)
        questionVariantServiceProvider.overrideWithValue(variantService),
    ],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
      navigatorObservers: navigatorObserver != null ? [navigatorObserver] : [],
      home: QuestionBankScreen(initialQuestionId: initialQuestionId),
    ),
  );
}

final mockQuestions = [
  Question(
    id: 'q1',
    text: 'What is Newton\'s first law?',
    type: QuestionType.singleChoice,
    difficulty: 2,
    subjectId: 'sub1',
    topicId: 't1',
    sourceIds: ['src1'],
    difficultyText: 'medium',
    validationStatus: ValidationStatus.approved,
    createdAt: DateTime(2024, 1, 15),
    updatedAt: DateTime(2024, 1, 15),
  ),
  Question(
    id: 'q2',
    text: 'What is the chemical formula for water?',
    type: QuestionType.typedAnswer,
    difficulty: 1,
    subjectId: 'sub2',
    topicId: 't2',
    difficultyText: 'easy',
    validationStatus: ValidationStatus.approved,
    createdAt: DateTime(2024, 2, 20),
    updatedAt: DateTime(2024, 2, 20),
  ),
  Question(
    id: 'q3',
    text: 'Solve for x: 2x + 3 = 7',
    type: QuestionType.mathExpression,
    difficulty: 3,
    subjectId: 'sub1',
    topicId: 't1',
    sourceIds: ['src2', 'src3'],
    difficultyText: 'hard',
    validationStatus: ValidationStatus.approved,
    createdAt: DateTime(2024, 3, 10),
    updatedAt: DateTime(2024, 3, 10),
  ),
];

final subjects = [
  Subject(id: 'sub1', name: 'Physics', color: 'blue', topicIds: []),
  Subject(id: 'sub2', name: 'Chemistry', color: 'green', topicIds: []),
];

final topics = [
  Topic(
    id: 't1',
    subjectId: 'sub1',
    title: 'Mechanics',
    description: '',
    sortOrder: 1,
    syllabusText: '',
  ),
  Topic(
    id: 't2',
    subjectId: 'sub2',
    title: 'Water Chemistry',
    description: '',
    sortOrder: 1,
    syllabusText: '',
  ),
];

final sources = [
  Source(
    id: 'src1',
    title: 'Physics Textbook',
    type: SourceType.textbook,
    subjectId: 'sub1',
    studentId: 'stu1',
    createdAt: DateTime(2024, 1, 1),
  ),
  Source(
    id: 'src2',
    title: 'Khan Academy',
    type: SourceType.video,
    subjectId: 'sub1',
    studentId: 'stu1',
    createdAt: DateTime(2024, 1, 1),
  ),
  Source(
    id: 'src3',
    title: 'Practice Worksheets',
    type: SourceType.pdf,
    subjectId: 'sub1',
    studentId: 'stu1',
    createdAt: DateTime(2024, 1, 1),
  ),
];

void _expectSelectedKey(WidgetTester tester, int number) {
  final label = find.bySemanticsLabel('Mark option $number as correct');
  expect(label, findsOneWidget);
  final data = tester.getSemantics(label).getSemanticsData();
  expect(data.flagsCollection.isChecked, CheckedState.isTrue);
}

void main() {
  group('QuestionBankScreen', () {
    testWidgets('renders question list with mock data', (tester) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Question Bank'), findsOneWidget);
      expect(find.text('What is Newton\'s first law?'), findsOneWidget);
      expect(
        find.text('What is the chemical formula for water?'),
        findsOneWidget,
      );
      expect(find.text('Solve for x: 2x + 3 = 7'), findsOneWidget);
    });

    testWidgets('renders empty state when no questions', (tester) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo([]),
          subjectRepo: _FakeSubjectRepo([]),
          topicRepo: _FakeTopicRepo([]),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No Questions Available'), findsOneWidget);
      expect(find.byIcon(Icons.help_outline), findsOneWidget);
    });

    testWidgets('search matches accented questions (#3374)', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo([
          mockQuestions.first.copyWith(text: 'Álgebra'),
          mockQuestions.last,
        ]),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'algebra');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.text('Álgebra'), findsOneWidget);
      expect(find.text(mockQuestions.last.text), findsNothing);
    });

    testWidgets('filters questions by search query', (tester) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'Newton');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsOneWidget);
      expect(
        find.text('What is the chemical formula for water?'),
        findsNothing,
      );
      expect(find.text('Solve for x: 2x + 3 = 7'), findsNothing);
    });

    testWidgets(
      'shows subject filter chip and can open subject filter bottom sheet',
      (tester) async {
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo(mockQuestions),
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('All subjects'), findsWidgets);

        await tester.tap(find.text('All subjects').last);
        await tester.pumpAndSettle();

        expect(find.text('Physics'), findsWidgets);
        expect(find.text('Chemistry'), findsWidgets);
      },
    );

    testWidgets('error state renders retry button', (tester) async {
      final questionRepo = _FakeQuestionRepo(mockQuestions);
      questionRepo.setShouldThrow(true);

      await tester.pumpWidget(
        _buildWidget(
          questionRepo: questionRepo,
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('create dialog shows answer options for single choice type', (
      tester,
    ) async {
      final repo = _FakeQuestionRepo(mockQuestions);
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: repo,
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();

      expect(find.text('Create Question'), findsOneWidget);
      expect(find.text('Answer Options'), findsOneWidget);
      expect(find.text('Add Option'), findsWidgets);
    });

    testWidgets('displays question count', (tester) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Questions: 3'), findsOneWidget);
    });

    testWidgets('question cards display subject and topic names', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Physics'), findsWidgets);
      expect(find.text('Chemistry'), findsWidgets);
      expect(find.text('Mechanics'), findsWidgets);
      expect(find.text('Water Chemistry'), findsWidgets);
    });

    testWidgets('question cards display source count', (tester) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo(sources),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1 source'), findsWidgets);
      expect(find.text('2 sources'), findsWidgets);
    });

    testWidgets('question cards show type chips', (tester) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Multiple Choice'), findsOneWidget);
      expect(find.text('Text Answer'), findsOneWidget);
      expect(find.text('Math'), findsOneWidget);
    });

    testWidgets('question cards show difficulty chips', (tester) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Difficulty: Easy'), findsOneWidget);
      expect(find.text('Difficulty: Medium'), findsOneWidget);
      expect(find.text('Difficulty: Hard'), findsOneWidget);
      expect(find.text('Difficulty: 1'), findsNothing);
      expect(find.text('Difficulty: 2'), findsNothing);
      expect(find.text('Difficulty: 3'), findsNothing);
    });

    testWidgets('popup menu is present on each question card', (tester) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      final popupMenus = find.byType(PopupMenuButton<String>);
      // 3 question cards + 1 AppBar export menu
      expect(popupMenus, findsNWidgets(4));
    });

    testWidgets('all three filter chips are displayed', (tester) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo(sources),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('All subjects'), findsWidgets);
      // Type and provenance chips carry distinct labels: "All types" vs "All models".
      expect(find.text('All types'), findsOneWidget);
      expect(find.text('All models'), findsOneWidget);
      expect(find.text('All sources'), findsOneWidget);
    });

    testWidgets('FloatingActionButton is present', (tester) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FloatingActionButton), findsOneWidget);
    });

    testWidgets('selection mode toggle and cancel', (tester) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Select multiple'));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Cancel selection'), findsOneWidget);
      expect(find.byTooltip('Delete selected'), findsOneWidget);

      await tester.tap(find.byTooltip('Cancel selection'));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Select multiple'), findsOneWidget);
    });

    testWidgets('selecting question in selection mode shows checkbox', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Select multiple'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('What is Newton\'s first law?'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.check_box), findsOneWidget);
    });

    testWidgets(
      'selection-mode rows expose their selected state to semantics (#3463)',
      (tester) async {
        final semantics = tester.ensureSemantics();
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo(mockQuestions),
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Select multiple'));
        await tester.pumpAndSettle();

        final row = find.text('What is Newton\'s first law?');
        expect(
          tester.getSemantics(row),
          isSemantics(
            isButton: true,
            hasSelectedState: true,
            isSelected: false,
          ),
        );

        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(
          tester.getSemantics(row),
          isSemantics(isButton: true, hasSelectedState: true, isSelected: true),
        );

        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(
          tester.getSemantics(row),
          isSemantics(
            isButton: true,
            hasSelectedState: true,
            isSelected: false,
          ),
        );

        semantics.dispose();
      },
    );

    for (final editing in [true, false]) {
      testWidgets(
        'switching subjects clears the topic when ${editing ? "editing" : "creating"}',
        (tester) async {
          await tester.pumpWidget(
            _buildWidget(
              questionRepo: _FakeQuestionRepo(List.from(mockQuestions)),
              subjectRepo: _FakeSubjectRepo(subjects),
              topicRepo: _FakeTopicRepo(topics),
              sourceRepo: _FakeSourceRepo([]),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(
            editing
                ? find.text(mockQuestions.first.text)
                : find.byType(FloatingActionButton),
          );
          await tester.pumpAndSettle();

          final fields = find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(DropdownButton<String>),
          );
          Future<void> choose(int index, String label) async {
            await tester.ensureVisible(fields.at(index));
            await tester.tap(fields.at(index));
            await tester.pumpAndSettle();
            await tester.tap(find.text(label).last);
            await tester.pumpAndSettle();
          }

          if (!editing) {
            await choose(0, 'Physics');
            await choose(1, 'Mechanics');
          }
          DropdownButton<String> topic() => tester.widget(fields.at(1));
          expect(topic().value, 't1');
          await choose(0, 'Chemistry');
          expect(tester.takeException(), isNull);
          expect(topic().value, '');
          expect(topic().items!.map((item) => item.value), ['', 't2']);
        },
      );
    }

    testWidgets('edit question dialog changes text', (tester) async {
      final repo = _FakeQuestionRepo(List.from(mockQuestions));
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: repo,
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('What is Newton\'s first law?'));
      await tester.pumpAndSettle();

      expect(find.text('Edit Question'), findsOneWidget);

      final textField = find.byType(TextField).first;
      await tester.enterText(textField, 'What is Newton\'s third law?');
      await tester.pump();

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s third law?'), findsOneWidget);
      expect(find.text('What is Newton\'s first law?'), findsNothing);
    });

    testWidgets(
      'edit question keeps original and shows error when save fails',
      (tester) async {
        final repo = _FakeQuestionRepo(List.from(mockQuestions));
        repo.saveShouldFail = true;
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: repo,
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('What is Newton\'s first law?'));
        await tester.pumpAndSettle();

        expect(find.text('Edit Question'), findsOneWidget);

        final textField = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.labelText == 'Question text',
        );
        expect(textField, findsOneWidget);
        await tester.enterText(textField, 'What is Newton\'s third law?');
        await tester.pump();

        await tester.tap(find.text('Save'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();

        // Save failed: the edited text never reaches the list.
        expect(find.text('What is Newton\'s first law?'), findsOneWidget);
        expect(find.text('What is Newton\'s third law?'), findsNothing);
        // The failure is surfaced to the user instead of being silent.
        expect(find.text('Something went wrong'), findsOneWidget);
      },
    );

    testWidgets('popup menu shows edit and delete options', (tester) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();

      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
    });

    testWidgets(
      'subject filter filters questions to show only selected subject',
      (tester) async {
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo(mockQuestions),
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('All subjects').last);
        await tester.pumpAndSettle();

        final physicsTile = find.widgetWithText(ListTile, 'Physics');
        await tester.tap(physicsTile);
        await tester.pumpAndSettle();

        expect(find.text('What is Newton\'s first law?'), findsOneWidget);
        expect(find.text('Solve for x: 2x + 3 = 7'), findsOneWidget);
        expect(
          find.text('What is the chemical formula for water?'),
          findsNothing,
        );
      },
    );

    testWidgets('type filter chip is present and tappable', (tester) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('All types'), findsWidgets);
    });

    testWidgets('source filter filters questions', (tester) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo(sources),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('All sources'));
      await tester.pumpAndSettle();

      final physicsTile = find.widgetWithText(ListTile, 'Physics Textbook');
      await tester.tap(physicsTile);
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsOneWidget);
      expect(
        find.text('What is the chemical formula for water?'),
        findsNothing,
      );
      expect(find.text('Solve for x: 2x + 3 = 7'), findsNothing);
    });

    testWidgets('RefreshIndicator is present', (tester) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(RefreshIndicator), findsOneWidget);
    });

    testWidgets('question cards show Manual chip', (tester) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Manual'), findsWidgets);
    });

    testWidgets('search text field filters and restores on clear', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      final searchField = find.byType(TextField).first;
      await tester.enterText(searchField, 'Newton');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsOneWidget);
      expect(
        find.text('What is the chemical formula for water?'),
        findsNothing,
      );
      expect(find.text('Solve for x: 2x + 3 = 7'), findsNothing);

      await tester.enterText(searchField, '');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsOneWidget);
      expect(
        find.text('What is the chemical formula for water?'),
        findsOneWidget,
      );
      expect(find.text('Solve for x: 2x + 3 = 7'), findsOneWidget);
    });

    testWidgets(
      'no-match empty state offers Clear filters and restores the full list',
      (tester) async {
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo(mockQuestions),
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        // Narrow to Physics (q1, q3), then search for something absent.
        await tester.tap(find.text('All subjects').last);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, 'Physics'));
        await tester.pumpAndSettle();
        expect(find.text('Questions: 2'), findsOneWidget);

        final searchField = find.byType(TextField).first;
        await tester.enterText(searchField, 'zzz');
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();

        expect(find.text('No questions match your filters'), findsOneWidget);
        expect(find.text('No Questions Available'), findsNothing);
        expect(find.text('Clear filters'), findsOneWidget);

        await tester.tap(find.text('Clear filters'));
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();

        expect(tester.widget<TextField>(searchField).controller?.text, isEmpty);
        expect(find.text('Questions: 3'), findsOneWidget);
        expect(find.text('What is Newton\'s first law?'), findsOneWidget);
        expect(
          find.text('What is the chemical formula for water?'),
          findsOneWidget,
        );
        expect(find.text('Solve for x: 2x + 3 = 7'), findsOneWidget);
      },
    );

    testWidgets('questions without a subject can be found and assigned to one '
        '(#3956)', (tester) async {
      final orphan = Question(
        id: 'orphan',
        text: 'What does a prism do?',
        type: QuestionType.typedAnswer,
        markscheme: Markscheme(
          questionId: 'orphan',
          correctAnswer: 'It splits light',
        ),
        subjectId: '',
        topicId: '',
        sourceIds: const ['src-none'],
        createdAt: DateTime(2024, 4, 1),
        updatedAt: DateTime(2024, 4, 1),
      );
      final repo = _FakeQuestionRepo([...mockQuestions, orphan]);
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: repo,
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('All subjects').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'No subject (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Questions: 1'), findsOneWidget);

      await tester.tap(find.text('What does a prism do?'));
      await tester.pumpAndSettle();
      final subjectField = find.widgetWithText(
        DropdownButtonFormField<String>,
        'Subject',
      );
      await tester.ensureVisible(subjectField);
      await tester.tap(subjectField);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Physics').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      final saved = (await repo.getAll()).data!;
      expect(saved.singleWhere((q) => q.id == 'orphan').subjectId, 'sub1');

      // Nothing is left without a subject, so the choice is gone again.
      await tester.tap(find.text('No subject (0)'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'All subjects'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'No subject (0)'), findsNothing);
    });

    testWidgets('filter by subject and search together', (tester) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'Solve');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      await tester.tap(find.text('All subjects').last);
      await tester.pumpAndSettle();

      final physicsTile = find.widgetWithText(ListTile, 'Physics');
      await tester.tap(physicsTile);
      await tester.pumpAndSettle();

      expect(find.text('Solve for x: 2x + 3 = 7'), findsOneWidget);
      expect(find.text('Questions: 1'), findsOneWidget);
    });

    testWidgets('error state retry recovers after error', (tester) async {
      final questionRepo = _FakeQuestionRepo(mockQuestions);
      questionRepo.setShouldThrow(true);

      await tester.pumpWidget(
        _buildWidget(
          questionRepo: questionRepo,
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsOneWidget);

      questionRepo.setShouldThrow(false);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsOneWidget);
      expect(
        find.text('What is the chemical formula for water?'),
        findsOneWidget,
      );
      expect(find.text('Solve for x: 2x + 3 = 7'), findsOneWidget);
    });

    testWidgets('delete question through popup menu with confirmation', (
      tester,
    ) async {
      final repo = _FakeQuestionRepo(List.from(mockQuestions));
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: repo,
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsOneWidget);

      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();

      expect(find.text('Delete Question'), findsOneWidget);
      expect(
        find.text('Are you sure you want to delete this question?'),
        findsOneWidget,
      );

      await tester.tap(find.text('Delete').first);
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsNothing);
      expect(find.text('Questions: 2'), findsOneWidget);
    });

    testWidgets('single delete failure is logged and surfaced, question kept', (
      tester,
    ) async {
      final logs = <String>[];
      final previousDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      try {
        final repo = _FakeQuestionRepo(List.from(mockQuestions));
        repo.deleteFailIds = {'q1'};
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: repo,
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byType(PopupMenuButton<String>).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();

        // A failed write must keep the row, explain the failure, and be
        // logged - previously the dialog closed and nothing happened (#1363).
        expect(find.text('What is Newton\'s first law?'), findsOneWidget);
        expect(find.text('Questions: 3'), findsOneWidget);
        expect(find.text('Something went wrong'), findsOneWidget);
        expect(find.text('Question deleted'), findsNothing);
        expect(
          logs.where((line) => line.contains('Failed to delete question q1')),
          isNotEmpty,
        );
      } finally {
        debugPrint = previousDebugPrint;
      }
    });

    testWidgets('variant generation is not re-entrant for one question', (
      tester,
    ) async {
      final completer = Completer<Result<List<Question>>>();
      final service = _FakeVariantService((_) => completer.future);
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(List.from(mockQuestions)),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
          variantService: service,
        ),
      );
      await tester.pumpAndSettle();

      Finder variantEntry() => find.descendant(
        of: find.byType(PopupMenuItem<String>),
        matching: find.text('Generate variants'),
      );

      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(variantEntry());
      await tester.pump();

      // Double tap while the first LLM call is still in flight: the second
      // run must be dropped instead of splitting the variant family (#1359).
      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      final inFlightItem = tester.widget<PopupMenuItem<String>>(
        find.ancestor(
          of: variantEntry(),
          matching: find.byType(PopupMenuItem<String>),
        ),
      );
      expect(
        inFlightItem.enabled,
        isFalse,
        reason: 'the guard must also disable the menu entry while held',
      );
      await tester.tap(variantEntry());
      await tester.pump();

      expect(service.generateCalls, hasLength(1));

      completer.complete(Result.success(<Question>[]));
      await tester.pumpAndSettle();
    });

    testWidgets('variant generation failure surfaces the error', (
      tester,
    ) async {
      final service = _FakeVariantService(
        (_) async => Result.failure('variant generation failed'),
      );
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(List.from(mockQuestions)),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
          variantService: service,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(PopupMenuItem<String>),
          matching: find.text('Generate variants'),
        ),
      );
      await tester.pumpAndSettle();

      expect(service.generateCalls, hasLength(1));
      // The "generating" snackbar is shown first; let it expire so the
      // queued error snackbar becomes visible.
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      expect(find.text('variant generation failed'), findsOneWidget);
    });

    testWidgets('multi-select delete removes selected questions', (
      tester,
    ) async {
      final repo = _FakeQuestionRepo(List.from(mockQuestions));
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: repo,
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Select multiple'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('What is Newton\'s first law?'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Solve for x: 2x + 3 = 7'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Delete selected'));
      await tester.pumpAndSettle();

      expect(find.text('Delete Questions'), findsOneWidget);

      await tester.tap(find.text('Delete').first);
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsNothing);
      expect(find.text('Solve for x: 2x + 3 = 7'), findsNothing);
      expect(
        find.text('What is the chemical formula for water?'),
        findsOneWidget,
      );
      expect(find.text('Questions: 1'), findsOneWidget);
    });

    testWidgets(
      'multi-select delete keeps questions and shows error when all deletes fail',
      (tester) async {
        final repo = _FakeQuestionRepo(List.from(mockQuestions));
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: repo,
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Select multiple'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('What is Newton\'s first law?'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Solve for x: 2x + 3 = 7'));
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Delete selected'));
        await tester.pumpAndSettle();

        expect(find.text('Delete Questions'), findsOneWidget);

        // Simulate failed Hive writes: Repository.delete returns
        // Result.failure (it never throws).
        repo.deleteFailIds = {'q1', 'q3'};
        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();

        // Failed deletes must not remove the questions from the list,
        // must not report success, and must surface the failure.
        expect(find.text('What is Newton\'s first law?'), findsOneWidget);
        expect(find.text('Solve for x: 2x + 3 = 7'), findsOneWidget);
        expect(find.text('Questions: 3'), findsOneWidget);
        expect(find.text('2 questions deleted'), findsNothing);
        expect(find.text('Something went wrong'), findsOneWidget);
      },
    );

    testWidgets(
      'multi-select delete removes only successfully deleted questions on partial failure',
      (tester) async {
        final repo = _FakeQuestionRepo(List.from(mockQuestions));
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: repo,
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Select multiple'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('What is Newton\'s first law?'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Solve for x: 2x + 3 = 7'));
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Delete selected'));
        await tester.pumpAndSettle();

        // Only the q1 write fails; q3 must still be deleted.
        repo.deleteFailIds = {'q1'};
        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();

        expect(find.text('What is Newton\'s first law?'), findsOneWidget);
        expect(find.text('Solve for x: 2x + 3 = 7'), findsNothing);
        expect(find.text('Questions: 2'), findsOneWidget);
        // A partial failure is surfaced instead of a pure success message.
        expect(find.text('2 questions deleted'), findsNothing);
        expect(find.text('Something went wrong'), findsOneWidget);
      },
    );

    group('source question index (#3754)', () {
      Source sourceWithQuestions(String id, List<String> questionIds) => Source(
        id: id,
        title: 'Source $id',
        type: SourceType.pdf,
        generatedQuestionIds: questionIds,
      );

      Future<void> deleteFirstQuestion(WidgetTester tester) async {
        await tester.tap(find.byType(PopupMenuButton<String>).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();
      }

      testWidgets('deleting a question prunes it from its source index', (
        tester,
      ) async {
        final sourceRepo = _FakeSourceRepo([
          sourceWithQuestions('src1', ['q1', 'q2']),
        ]);
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo(List.from(mockQuestions)),
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: sourceRepo,
          ),
        );
        await tester.pumpAndSettle();

        await deleteFirstQuestion(tester);

        // The source index is the live backlink consumers count and gate on:
        // a deleted question must not linger there (#3754).
        expect(sourceRepo.saved, hasLength(1));
        expect(sourceRepo.saved.single.id, 'src1');
        expect(sourceRepo.saved.single.generatedQuestionIds, ['q2']);
      });

      testWidgets('multi-source question is pruned from every owning source', (
        tester,
      ) async {
        final multi = mockQuestions.first.copyWith(sourceIds: ['src1', 'src2']);
        final sourceRepo = _FakeSourceRepo([
          sourceWithQuestions('src1', ['q1', 'q2']),
          sourceWithQuestions('src2', ['q1']),
        ]);
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo([multi, ...mockQuestions.skip(1)]),
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: sourceRepo,
          ),
        );
        await tester.pumpAndSettle();

        await deleteFirstQuestion(tester);

        expect(
          sourceRepo.saved.map((s) => s.id),
          unorderedEquals(['src1', 'src2']),
        );
        expect(
          sourceRepo.saved
              .firstWhere((s) => s.id == 'src1')
              .generatedQuestionIds,
          ['q2'],
        );
        expect(
          sourceRepo.saved
              .firstWhere((s) => s.id == 'src2')
              .generatedQuestionIds,
          isEmpty,
        );
      });

      testWidgets('undo re-links the pruned question id', (tester) async {
        final sourceRepo = _FakeSourceRepo([
          sourceWithQuestions('src1', ['q1', 'q2']),
        ]);
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo(List.from(mockQuestions)),
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: sourceRepo,
          ),
        );
        await tester.pumpAndSettle();

        await deleteFirstQuestion(tester);
        expect(sourceRepo.saved, hasLength(1));

        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();

        // Prune-on-delete must not turn undo into an under-reported index.
        expect(sourceRepo.saved, hasLength(2));
        expect(sourceRepo.saved.last.id, 'src1');
        expect(sourceRepo.saved.last.generatedQuestionIds, hasLength(2));
        expect(
          sourceRepo.saved.last.generatedQuestionIds,
          containsAll(['q1', 'q2']),
        );
      });

      testWidgets(
        'source save failure is logged but the question stays deleted',
        (tester) async {
          final logs = <String>[];
          final previousDebugPrint = debugPrint;
          debugPrint = (String? message, {int? wrapWidth}) {
            if (message != null) logs.add(message);
          };
          try {
            final sourceRepo = _FakeSourceRepo([
              sourceWithQuestions('src1', ['q1']),
            ])..saveShouldFail = true;
            await tester.pumpWidget(
              _buildWidget(
                questionRepo: _FakeQuestionRepo(List.from(mockQuestions)),
                subjectRepo: _FakeSubjectRepo(subjects),
                topicRepo: _FakeTopicRepo(topics),
                sourceRepo: sourceRepo,
              ),
            );
            await tester.pumpAndSettle();

            await deleteFirstQuestion(tester);

            // The question delete already succeeded: a backlink write failure
            // is reported, never rolled back.
            expect(find.text('What is Newton\'s first law?'), findsNothing);
            expect(find.text('Question deleted'), findsOneWidget);
            expect(sourceRepo.saved, isEmpty);
            expect(
              logs.where(
                (line) =>
                    line.contains('Failed to prune question q1 in source src1'),
              ),
              isNotEmpty,
            );
          } finally {
            debugPrint = previousDebugPrint;
          }
        },
      );

      testWidgets('bulk delete prunes every source of the deleted questions', (
        tester,
      ) async {
        final sourceRepo = _FakeSourceRepo([
          sourceWithQuestions('src1', ['q1', 'q2']),
        ]);
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo(List.from(mockQuestions)),
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: sourceRepo,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Select multiple'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('What is Newton\'s first law?'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Solve for x: 2x + 3 = 7'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Delete selected'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete').first);
        await tester.pumpAndSettle();

        // Bulk delete has no undo, so the index must be pruned here.
        expect(sourceRepo.saved, hasLength(1));
        expect(sourceRepo.saved.single.generatedQuestionIds, ['q2']);
      });
    });

    testWidgets('create question dialog cancel returns to screen', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();

      expect(find.text('Create Question'), findsOneWidget);

      await tester.tap(find.text('Cancel').first);
      await tester.pumpAndSettle();

      expect(find.text('Create Question'), findsNothing);
      expect(find.text('Question Bank'), findsOneWidget);
    });

    testWidgets('edit question dialog cancel returns to screen', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('What is Newton\'s first law?'));
      await tester.pumpAndSettle();

      expect(find.text('Edit Question'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Edit Question'), findsNothing);
    });

    testWidgets('multi-delete cancel closes confirmation dialog', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Select multiple'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('What is Newton\'s first law?'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Delete selected'));
      await tester.pumpAndSettle();

      expect(find.text('Delete Questions'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Delete Questions'), findsNothing);
      expect(find.text('Question Bank'), findsOneWidget);
    });

    testWidgets('source filter chip clears when tapped on clear', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo(sources),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('All sources'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ListTile, 'Physics Textbook'));
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsOneWidget);
      expect(
        find.text('What is the chemical formula for water?'),
        findsNothing,
      );
      expect(find.text('Questions: 1'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close).first);
      await tester.pumpAndSettle();

      expect(
        find.text('What is the chemical formula for water?'),
        findsOneWidget,
      );
      expect(find.text('Questions: 3'), findsOneWidget);
    });

    testWidgets('shows AI-generated chip for questions with model', (
      tester,
    ) async {
      final aiQuestions = [
        Question(
          id: 'q-ai',
          text: 'AI generated question',
          type: QuestionType.typedAnswer,
          difficulty: 1,
          subjectId: 'sub1',
          topicId: 't1',
          model: 'gpt-4',
          createdAt: DateTime(2024, 4, 1),
          updatedAt: DateTime(2024, 4, 1),
        ),
      ];
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(aiQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('AI-generated'), findsOneWidget);
      expect(find.text('Manual'), findsNothing);
    });

    testWidgets('initialQuestionId scrolls to question', (tester) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
          initialQuestionId: 'q2',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Question Bank'), findsOneWidget);
      expect(
        find.text('What is the chemical formula for water?'),
        findsOneWidget,
      );
    });

    testWidgets('delete question confirms and shows undo action', (
      tester,
    ) async {
      final repo = _FakeQuestionRepo(List.from(mockQuestions));
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: repo,
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Delete').first);
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsNothing);
      expect(find.text('Question deleted'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsOneWidget);
      expect(find.text('Questions: 3'), findsOneWidget);
    });

    testWidgets('create question dialog cancel closes dialog', (tester) async {
      final repo = _FakeQuestionRepo([]);
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: repo,
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo(sources),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();

      expect(find.text('Create Question'), findsOneWidget);

      await tester.tap(find.text('Cancel').first);
      await tester.pumpAndSettle();

      expect(find.text('Create Question'), findsNothing);
    });

    testWidgets('create question and save adds new question', (tester) async {
      final repo = _FakeQuestionRepo([]);
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: repo,
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo(sources),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();

      final questionField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Question text',
      );
      expect(questionField, findsOneWidget);
      await tester.enterText(questionField, 'New test question');
      await tester.pump();

      final option1Field = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Add Option 1',
      );
      if (option1Field.evaluate().isNotEmpty) {
        await tester.enterText(option1Field, 'Option 1 text');
        await tester.pump();
      }

      final option2Field = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Add Option 2',
      );
      if (option2Field.evaluate().isNotEmpty) {
        await tester.enterText(option2Field, 'Option 2 text');
        await tester.pump();
      }

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('New test question'), findsOneWidget);
    });

    testWidgets('delete question confirmation cancel does not delete', (
      tester,
    ) async {
      final repo = _FakeQuestionRepo(List.from(mockQuestions));
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: repo,
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cancel').first);
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsOneWidget);
      expect(find.text('Questions: 3'), findsOneWidget);
    });

    testWidgets('empty state shows no questions message', (tester) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo([]),
          subjectRepo: _FakeSubjectRepo([]),
          topicRepo: _FakeTopicRepo([]),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No Questions Available'), findsOneWidget);
      expect(find.byIcon(Icons.help_outline), findsOneWidget);
      // An empty bank has nothing to clear: no reset action is offered (#4038).
      expect(find.text('Clear filters'), findsNothing);
    });

    testWidgets(
      'subject filter bottom sheet selects all subjects to clear filter',
      (tester) async {
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo(mockQuestions),
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('All subjects').last);
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(ListTile, 'Physics'));
        await tester.pumpAndSettle();

        expect(find.text('Questions: 2'), findsOneWidget);

        await tester.tap(find.byIcon(Icons.close).first);
        await tester.pumpAndSettle();

        expect(find.text('Questions: 3'), findsOneWidget);
      },
    );

    testWidgets(
      'subject filter rows expose their selected state to semantics (#3949)',
      (tester) async {
        final semantics = tester.ensureSemantics();
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo(mockQuestions),
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('All subjects').last);
        await tester.pumpAndSettle();

        expect(
          tester.getSemantics(find.widgetWithText(ListTile, 'All subjects')),
          isSemantics(hasSelectedState: true, isSelected: true),
        );
        expect(
          tester.getSemantics(find.widgetWithText(ListTile, 'Physics')),
          isSemantics(hasSelectedState: true, isSelected: false),
        );
        semantics.dispose();
      },
    );

    testWidgets('source filter bottom sheet selects all sources to clear', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo(sources),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('All sources'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ListTile, 'Khan Academy'));
      await tester.pumpAndSettle();

      expect(find.text('Solve for x: 2x + 3 = 7'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close).first);
      await tester.pumpAndSettle();

      expect(find.text('Questions: 3'), findsOneWidget);
    });

    testWidgets('shows a variant count chip for questions with variants', (
      tester,
    ) async {
      final questionWithVariants = Question(
        id: 'qv1',
        text: 'What is 2 + 3?',
        type: QuestionType.singleChoice,
        difficulty: 1,
        subjectId: 'sub1',
        topicId: 't1',
        variantIds: ['qv2', 'qv3'],
        createdAt: DateTime(2024, 1, 15),
        updatedAt: DateTime(2024, 1, 15),
      );

      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo([questionWithVariants]),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('What is 2 + 3?'), findsOneWidget);
      // 2 variants -> "2 variants" chip is rendered.
      expect(find.text('2 variants'), findsOneWidget);
    });

    testWidgets('CSV import feedback is localized with plural skipped rows', (
      tester,
    ) async {
      // The import flow performs real file IO (temp CSV + file picker),
      // so it must run in the real async zone via runAsync.
      await tester.runAsync(() async {
        final tempDir = Directory.systemTemp.createTempSync('csv_import_test');
        addTearDown(() => tempDir.deleteSync(recursive: true));
        final csvFile = File('${tempDir.path}/questions.csv');
        await csvFile.writeAsString(
          'id,text,type,difficulty,subjectId,topicId,sourceIds,options,'
          'correctAnswer,explanation,model,createdAt,updatedAt\n'
          'q9,What is 2+2?,0,1,sub1,t1,,,4,,,2024-01-01T00:00:00,'
          '2024-01-01T00:00:00\n'
          'badrow\n',
        );

        const pickerChannel = MethodChannel(
          'miguelruivo.flutter.plugins.filepicker',
        );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              pickerChannel,
              (call) async => [
                {
                  'path': csvFile.path,
                  'name': 'questions.csv',
                  'size': csvFile.lengthSync(),
                },
              ],
            );
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(pickerChannel, null),
        );

        final l10n = AppLocalizationsEn();
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo(mockQuestions),
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.byType(PopupMenuButton<String>),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('${l10n.importBackup} (CSV)'));
        await tester.pumpAndSettle();

        // Wait for the real-async CSV import to finish and the SnackBar to show.
        final feedbackText =
            '${l10n.questionsCount(1)} — ${l10n.malformedRowsSkipped(1)}';
        for (
          var i = 0;
          i < 100 && find.text(feedbackText).evaluate().isEmpty;
          i++
        ) {
          await tester.pump();
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        // "Questions: 1 — 1 malformed row skipped" (plural-aware, localized).
        expect(find.text(feedbackText), findsOneWidget);

        // Details action opens the dialog with the localized title.
        await tester.pumpAndSettle();
        await tester.tap(find.text(l10n.detailsLabel));
        await tester.pumpAndSettle();
        expect(find.text(l10n.detailsLabel), findsWidgets);
        expect(find.text('badrow'), findsOneWidget);
      });
    });

    testWidgets('JSON file import restores a backup (#2396)', (tester) async {
      await tester.runAsync(() async {
        final tempDir = Directory.systemTemp.createTempSync('json_import_test');
        addTearDown(() => tempDir.deleteSync(recursive: true));
        final jsonFile = File('${tempDir.path}/questions_export.json');
        await jsonFile.writeAsString(jsonEncode([
          Question(
            id: 'json-file-q',
            text: 'From JSON file',
            type: QuestionType.typedAnswer,
            subjectId: 'sub1',
            topicId: 't1',
            markscheme: Markscheme(correctAnswer: 'restored answer'),
            createdAt: DateTime(2026, 1, 1),
            updatedAt: DateTime(2026, 1, 2),
          ).toJson(),
        ]));

        const pickerChannel =
            MethodChannel('miguelruivo.flutter.plugins.filepicker');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pickerChannel, (call) async => [
                  {
                    'path': jsonFile.path,
                    'name': 'questions_export.json',
                    'size': jsonFile.lengthSync(),
                  },
                ]);
        addTearDown(() => TestDefaultBinaryMessengerBinding.instance
            .defaultBinaryMessenger
            .setMockMethodCallHandler(pickerChannel, null));

        final stored = <Question>[];
        await tester.pumpWidget(_buildWidget(
          questionRepo: _FakeQuestionRepo(stored),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ));
        await tester.pumpAndSettle();

        await tester.tap(find.descendant(
          of: find.byType(AppBar),
          matching: find.byType(PopupMenuButton<String>),
        ));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Import Backup (JSON)'));
        await tester.pumpAndSettle();

        final feedbackText = AppLocalizationsEn().questionsCount(1);
        final snackBarFeedback = find.descendant(
          of: find.byType(SnackBar),
          matching: find.text(feedbackText),
        );
        for (var i = 0;
            i < 100 && snackBarFeedback.evaluate().isEmpty;
            i++) {
          await tester.pump();
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(snackBarFeedback, findsOneWidget);
        expect(stored.single.id, 'json-file-q');
        expect(stored.single.markscheme?.correctAnswer, 'restored answer');
      });
    });

    testWidgets('pasting a JSON backup imports it instead of junk questions (#2396)',
        (tester) async {
      final stored = <Question>[];
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(stored),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      final backup = jsonEncode([
        Question(
          id: 'json-q1',
          text: 'Restored from JSON',
          type: QuestionType.typedAnswer,
          subjectId: 'sub1',
          topicId: 't1',
          markscheme: Markscheme(correctAnswer: '42'),
          validationStatus: ValidationStatus.approved,
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 2),
        ).toJson(),
      ]);

      await tester.tap(find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(PopupMenuButton<String>),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Import Backup'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        backup,
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      // One restored question, not one junk question per JSON line.
      expect(stored, hasLength(1));
      expect(stored.single.id, 'json-q1');
      expect(stored.single.markscheme?.correctAnswer, '42');
      expect(stored.single.validationStatus, ValidationStatus.approved);
    });

    testWidgets('delete question then undo restores it to the list', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(List.of(mockQuestions)),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );      await tester.pumpAndSettle();

      // Open the popup menu on the first question's card.
      final card = find
          .ancestor(
            of: find.text('What is Newton\'s first law?'),
            matching: find.byType(Card),
          )
          .first;
      await tester.tap(
        find.descendant(
          of: card,
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(PopupMenuItem<String>, 'Delete'));
      await tester.pumpAndSettle();

      // Confirm the delete dialog.
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsNothing);
      expect(find.text('Question deleted'), findsOneWidget);

      // Undo recreates the question and adds it back to the list.
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsOneWidget);
    });

    testWidgets('undo does not restore question when recreate write fails', (
      tester,
    ) async {
      final repo = _FakeQuestionRepo(List.of(mockQuestions));
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: repo,
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      final card = find
          .ancestor(
            of: find.text('What is Newton\'s first law?'),
            matching: find.byType(Card),
          )
          .first;
      await tester.tap(
        find.descendant(
          of: card,
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PopupMenuItem<String>, 'Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsNothing);

      // Simulate a failed Hive write for the recreate.
      repo.createShouldFail = true;
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      // Failed recreate: the question stays deleted and an error is shown.
      expect(find.text('What is Newton\'s first law?'), findsNothing);
      expect(find.text('Something went wrong'), findsOneWidget);
    });

    testWidgets(
      'question read failure (Result.failure) shows error state, not empty bank',
      (tester) async {
        final questionRepo = _FakeQuestionRepo([]);
        questionRepo.getAllShouldFail = true;
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: questionRepo,
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Retry'), findsOneWidget);
        expect(find.text('No Questions Available'), findsNothing);
      },
    );

    testWidgets(
      'subject read failure (Result.failure) shows error state, not empty bank',
      (tester) async {
        final subjectRepo = _FakeSubjectRepo(subjects)..getAllShouldFail = true;
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo([]),
            subjectRepo: subjectRepo,
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Retry'), findsOneWidget);
        expect(find.text('No Questions Available'), findsNothing);
      },
    );

    testWidgets(
      'create non-choice question without correct answer is blocked',
      (tester) async {
        final stored = <Question>[];
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo(stored),
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        await tester.enterText(
          _dialogField('Question text'),
          'Formula for water?',
        );
        await tester.pump();
        await _chooseDialogDropdown(tester, 2, 'Text Answer');

        expect(_dialogField('Correct Answer'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        // Dialog stays open with a validation message; nothing persisted.
        expect(find.text('Create Question'), findsOneWidget);
        final errorText = find.text('Enter the correct answer');
        expect(errorText, findsOneWidget);
        await tester.ensureVisible(errorText.first);
        await tester.pumpAndSettle();
        expect(stored, isEmpty);
      },
    );

    testWidgets(
      'create non-choice question with correct answer builds markscheme',
      (tester) async {
        final stored = <Question>[];
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo(stored),
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        await tester.enterText(
          _dialogField('Question text'),
          'Formula for water?',
        );
        await tester.pump();
        await _chooseDialogDropdown(tester, 2, 'Text Answer');

        final correctField = _dialogField('Correct Answer');
        await tester.ensureVisible(correctField);
        await tester.pumpAndSettle();
        await tester.enterText(correctField, 'H2O');
        await tester.pump();
        final acceptableField = _dialogField(
          'Acceptable answers (comma-separated, optional)',
        );
        await tester.ensureVisible(acceptableField);
        await tester.pumpAndSettle();
        await tester.enterText(acceptableField, 'water, H2O molecule');
        await tester.pump();

        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();

        expect(find.text('Formula for water?'), findsOneWidget);
        expect(stored, hasLength(1));
        expect(stored.single.type, QuestionType.typedAnswer);
        expect(stored.single.markscheme?.correctAnswer, 'H2O');
        expect(stored.single.markscheme?.acceptableAnswers, [
          'water',
          'H2O molecule',
        ]);
      },
    );

    testWidgets('edit non-choice question can set correct answer key', (
      tester,
    ) async {
      final stored = List<Question>.from(mockQuestions);
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(stored),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('What is the chemical formula for water?'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Question'), findsOneWidget);

      final correctField = _dialogField('Correct Answer');
      expect(correctField, findsOneWidget);
      await tester.ensureVisible(correctField);
      await tester.pumpAndSettle();
      await tester.enterText(correctField, 'H2O');
      await tester.pump();

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      final edited = stored.firstWhere((q) => q.id == 'q2');
      expect(edited.type, QuestionType.typedAnswer);
      expect(edited.markscheme?.correctAnswer, 'H2O');
    });

    testWidgets('edit non-choice question without correct answer is blocked', (
      tester,
    ) async {
      final stored = List<Question>.from(mockQuestions);
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(stored),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('What is the chemical formula for water?'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      // q2 has no markscheme; saving without an answer key is refused.
      expect(find.text('Edit Question'), findsOneWidget);
      expect(stored.firstWhere((q) => q.id == 'q2').markscheme, isNull);
    });

    testWidgets(
      'batch text import reports failed saves instead of pure success',
      (tester) async {
        final stored = <Question>[];
        final repo = _FakeQuestionRepo(stored)..createShouldFail = true;
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: repo,
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.byType(PopupMenuButton<String>),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Import Backup'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          ),
          'Brand new imported question?',
        );
        await tester.pump();
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();

        expect(find.text('Brand new imported question?'), findsNothing);
        expect(stored, isEmpty);
        expect(
          find.text(AppLocalizationsEn().questionsSavedFailedCount(0, 1)),
          findsOneWidget,
        );
      },
    );

    testWidgets('CSV import reports failed saves instead of pure success', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final tempDir = Directory.systemTemp.createTempSync(
          'csv_import_fail_save',
        );
        addTearDown(() => tempDir.deleteSync(recursive: true));
        final csvFile = File('${tempDir.path}/questions.csv');
        await csvFile.writeAsString(
          'id,text,type,difficulty,subjectId,topicId,sourceIds,options,'
          'correctAnswer,explanation,model,createdAt,updatedAt\n'
          'q9,What is 2+2?,0,1,sub1,t1,,,4,,,2024-01-01T00:00:00,'
          '2024-01-01T00:00:00\n',
        );

        const pickerChannel = MethodChannel(
          'miguelruivo.flutter.plugins.filepicker',
        );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              pickerChannel,
              (call) async => [
                {
                  'path': csvFile.path,
                  'name': 'questions.csv',
                  'size': csvFile.lengthSync(),
                },
              ],
            );
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(pickerChannel, null),
        );

        final stored = <Question>[];
        final repo = _FakeQuestionRepo(stored)..createShouldFail = true;
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: repo,
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.byType(PopupMenuButton<String>),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Import Backup (CSV)'));
        await tester.pumpAndSettle();

        final feedbackText = AppLocalizationsEn().questionsSavedFailedCount(
          0,
          1,
        );
        for (
          var i = 0;
          i < 100 && find.text(feedbackText).evaluate().isEmpty;
          i++
        ) {
          await tester.pump();
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(find.text(feedbackText), findsOneWidget);
        expect(find.text('What is 2+2?'), findsNothing);
        expect(stored, isEmpty);
      });
    });

    testWidgets('CSV import failure is reported to the user', (tester) async {
      await tester.runAsync(() async {
        const pickerChannel = MethodChannel(
          'miguelruivo.flutter.plugins.filepicker',
        );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              pickerChannel,
              (call) async => [
                {
                  'path': '/tmp/opencode/no-such-questions.csv',
                  'name': 'questions.csv',
                  'size': 0,
                },
              ],
            );
        addTearDown(
          () => TestDefaultBinaryMessengerBinding
              .instance
              .defaultBinaryMessenger
              .setMockMethodCallHandler(pickerChannel, null),
        );

        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo(<Question>[]),
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.byType(PopupMenuButton<String>),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Import Backup (CSV)'));
        await tester.pumpAndSettle();

        for (
          var i = 0;
          i < 100 && find.textContaining('File_not_found').evaluate().isEmpty;
          i++
        ) {
          await tester.pump();
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(find.textContaining('File_not_found'), findsOneWidget);
      });
    });
  });

  group('QuestionBankScreen - AI validation', () {
    Question pendingAiQuestion({String id = 'ai-q'}) => Question(
      id: id,
      text: 'AI generated question',
      type: QuestionType.typedAnswer,
      difficulty: 1,
      subjectId: 'sub1',
      topicId: 't1',
      createdAt: DateTime(2024, 4, 1),
      updatedAt: DateTime(2024, 4, 1),
    );

    testWidgets('legacy AI question (no model) is AI-generated, not Manual', (
      tester,
    ) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo([pendingAiQuestion()]),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('AI-generated'), findsOneWidget);
      expect(find.text('Manual'), findsNothing);
      expect(find.text('Needs review'), findsOneWidget);
    });

    testWidgets('approved manual question is trusted and not flagged', (
      tester,
    ) async {
      final manual = Question(
        id: 'manual-q',
        text: 'Student wrote this',
        type: QuestionType.typedAnswer,
        subjectId: 'sub1',
        topicId: 't1',
        validationStatus: ValidationStatus.approved,
        createdAt: DateTime(2024, 4, 1),
        updatedAt: DateTime(2024, 4, 1),
      );
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo([manual]),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Manual'), findsOneWidget);
      expect(find.text('Needs review'), findsNothing);
    });

    testWidgets(
      'approving a pending AI question persists and clears the flag',
      (tester) async {
        final repo = _FakeQuestionRepo([pendingAiQuestion()]);
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: repo,
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Needs review'), findsOneWidget);

        await tester.tap(find.byIcon(Icons.more_vert).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Approve'));
        await tester.pumpAndSettle();

        expect(find.text('Question approved'), findsOneWidget);
        expect(find.text('Needs review'), findsNothing);
        final stored = await repo.get('ai-q');
        expect(stored.data!.validationStatus, ValidationStatus.approved);
        // #3309: human approval is what verifies the key.
        expect(stored.data!.answerVerification, AnswerVerification.verified);
        expect(stored.data!.verificationSource, VerificationSource.humanReview);
      },
    );

    testWidgets('AI-generated filter includes legacy pending questions', (
      tester,
    ) async {
      final manual = Question(
        id: 'manual-q',
        text: 'Student wrote this',
        type: QuestionType.typedAnswer,
        subjectId: 'sub1',
        topicId: 't1',
        validationStatus: ValidationStatus.approved,
        createdAt: DateTime(2024, 4, 1),
        updatedAt: DateTime(2024, 4, 1),
      );
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo([pendingAiQuestion(), manual]),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      // The "All models" chip is the AI/Manual provenance filter.
      await tester.tap(find.text('All models').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('AI-generated').last);
      await tester.pumpAndSettle();

      expect(find.text('AI generated question'), findsOneWidget);
      expect(find.text('Student wrote this'), findsNothing);
    });
  });

  group(
    'QuestionBankScreen - edit/create dialog regressions (#872,#1003,#1004,#1005)',
    () {
      Question multiChoiceQuestion() => Question(
        id: 'multi-q',
        text: 'Pick the primes',
        type: QuestionType.multiChoice,
        difficulty: 2,
        subjectId: 'sub1',
        topicId: 't1',
        options: const ['Alpha', 'Beta', 'Gamma', 'Delta'],
        // Acceptable answer stored with different case: preload must match
        // options via normalized comparison.
        markscheme: Markscheme(
          correctAnswer: 'Beta',
          acceptableAnswers: ['delta'],
        ),
        validationStatus: ValidationStatus.approved,
        createdAt: DateTime(2024, 1, 15),
        updatedAt: DateTime(2024, 1, 15),
      );

      Future<void> pumpBank(WidgetTester tester, List<Question> stored) async {
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo(stored),
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> tapSave(WidgetTester tester) async {
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
      }

      testWidgets('clearing explanation persists as cleared (#872)', (
        tester,
      ) async {
        final stored = [
          Question(
            id: 'exp-q',
            text: 'Formula for water?',
            type: QuestionType.typedAnswer,
            difficulty: 1,
            subjectId: 'sub1',
            topicId: 't1',
            explanation: 'Old explanation',
            markscheme: Markscheme(correctAnswer: 'H2O'),
            validationStatus: ValidationStatus.approved,
            createdAt: DateTime(2024, 1, 15),
            updatedAt: DateTime(2024, 1, 15),
          ),
        ];
        await pumpBank(tester, stored);

        await tester.tap(find.text('Formula for water?'));
        await tester.pumpAndSettle();
        expect(find.text('Edit Question'), findsOneWidget);

        final explanationField = _dialogField('Explanation');
        expect(explanationField, findsOneWidget);
        await tester.ensureVisible(explanationField);
        await tester.pumpAndSettle();
        await tester.enterText(explanationField, '');
        await tester.pump();

        await tapSave(tester);

        expect(stored.single.explanation, isNull);
        // Untouched markscheme is preserved.
        expect(stored.single.markscheme?.correctAnswer, 'H2O');
      });

      testWidgets(
        'editing other fields preserves an untouched explanation (#872)',
        (tester) async {
          final stored = [
            Question(
              id: 'exp-q2',
              text: 'Formula for water?',
              type: QuestionType.typedAnswer,
              difficulty: 1,
              subjectId: 'sub1',
              topicId: 't1',
              explanation: 'Keep me',
              markscheme: Markscheme(correctAnswer: 'H2O'),
              validationStatus: ValidationStatus.approved,
              createdAt: DateTime(2024, 1, 15),
              updatedAt: DateTime(2024, 1, 15),
            ),
          ];
          await pumpBank(tester, stored);

          await tester.tap(find.text('Formula for water?'));
          await tester.pumpAndSettle();
          await tester.enterText(
            _dialogField('Question text'),
            'Formula for water (edited)?',
          );
          await tester.pump();

          await tapSave(tester);

          expect(stored.single.text, 'Formula for water (edited)?');
          expect(stored.single.explanation, 'Keep me');
        },
      );

      testWidgets(
        'changing difficulty clears the stale difficultyText (#2571)',
        (tester) async {
          final stored = [
            Question(
              id: 'diff-q',
              text: 'What is 2+2?',
              type: QuestionType.singleChoice,
              difficulty: 1,
              difficultyText: 'Easy (from ingestion)',
              subjectId: 'sub1',
              topicId: 't1',
              options: const ['3', '4'],
              markscheme: Markscheme(correctAnswer: '4'),
              validationStatus: ValidationStatus.approved,
              createdAt: DateTime(2024, 1, 15),
              updatedAt: DateTime(2024, 1, 15),
            ),
          ];
          await pumpBank(tester, stored);

          await tester.tap(find.text('What is 2+2?'));
          await tester.pumpAndSettle();

          final dropdowns = find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(DropdownButton<String>),
          );
          // subject(0), topic(1), type(2), difficulty(3)
          await tester.ensureVisible(dropdowns.at(3));
          await tester.tap(dropdowns.at(3));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Hard').last);
          await tester.pumpAndSettle();

          await tapSave(tester);

          expect(stored.single.difficulty, 3);
          expect(stored.single.difficultyText, isNull);
        },
      );

      testWidgets(
        'unchanged difficulty keeps the ingested difficultyText (#2571)',
        (tester) async {
          final stored = [
            Question(
              id: 'diff-q2',
              text: 'What is 3+3?',
              type: QuestionType.singleChoice,
              difficulty: 1,
              difficultyText: 'Easy (from ingestion)',
              subjectId: 'sub1',
              topicId: 't1',
              options: const ['5', '6'],
              markscheme: Markscheme(correctAnswer: '6'),
              validationStatus: ValidationStatus.approved,
              createdAt: DateTime(2024, 1, 15),
              updatedAt: DateTime(2024, 1, 15),
            ),
          ];
          await pumpBank(tester, stored);

          await tester.tap(find.text('What is 3+3?'));
          await tester.pumpAndSettle();
          await tester.enterText(
            _dialogField('Question text'),
            'What is 3+3 (edited)?',
          );
          await tester.pump();

          await tapSave(tester);

          expect(stored.single.difficulty, 1);
          expect(stored.single.difficultyText, 'Easy (from ingestion)');
        },
      );

      testWidgets(
        'multi-choice correct options are preloaded and survive save (#1003)',
        (tester) async {
          final stored = [multiChoiceQuestion()];
          await pumpBank(tester, stored);

          await tester.tap(find.text('Pick the primes'));
          await tester.pumpAndSettle();
          expect(find.text('Edit Question'), findsOneWidget);

          final checkboxes = tester
              .widgetList<Checkbox>(find.byType(Checkbox))
              .map((c) => c.value)
              .toList();
          _expectSelectedKey(tester, 2);
          expect(checkboxes, [false, true, false, true]);

          await tapSave(tester);

          expect(stored.single.options, ['Alpha', 'Beta', 'Gamma', 'Delta']);
          // Every correct option is encoded into correctAnswer (#2765).
          expect(stored.single.markscheme?.correctAnswer, 'Beta,Delta');
          expect(stored.single.markscheme?.acceptableAnswers, isEmpty);
        },
      );

      testWidgets(
        'comma-joined multi-choice key preloads and survives save (#2442)',
        (tester) async {
          final stored = [
            Question(
              id: 'comma-q',
              text: 'Pick Beta and Delta',
              type: QuestionType.multiChoice,
              difficulty: 2,
              subjectId: 'sub1',
              topicId: 't1',
              options: const ['Alpha', 'Beta', 'Gamma', 'Delta'],
              // Variant generation / CSV import persist the key comma-joined.
              markscheme: Markscheme(correctAnswer: 'Beta,Delta'),
              validationStatus: ValidationStatus.approved,
              createdAt: DateTime(2024, 1, 15),
              updatedAt: DateTime(2024, 1, 15),
            ),
          ];
          await pumpBank(tester, stored);

          await tester.tap(find.text('Pick Beta and Delta'));
          await tester.pumpAndSettle();
          expect(find.text('Edit Question'), findsOneWidget);

          List<bool?> checkboxValues() => tester
              .widgetList<Checkbox>(find.byType(Checkbox))
              .map((c) => c.value)
              .toList();
          expect(checkboxValues(), [false, true, false, true]);

          await tapSave(tester);

          // Unchanged save must not wipe the key (clearMarkscheme regression).
          expect(stored.single.markscheme, isNotNull);
          expect(stored.single.markscheme?.correctAnswer, 'Beta,Delta');
          expect(stored.single.markscheme?.acceptableAnswers, isEmpty);

          // Reopening the saved question still checks both options.
          await tester.tap(find.text('Pick Beta and Delta'));
          await tester.pumpAndSettle();
          expect(checkboxValues(), [false, true, false, true]);
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
        },
      );

      testWidgets('pipe-joined key unions with acceptable answers (#2442)', (
        tester,
      ) async {
        final stored = [
          Question(
            id: 'pipe-q',
            text: 'Pick four',
            type: QuestionType.multiChoice,
            difficulty: 2,
            subjectId: 'sub1',
            topicId: 't1',
            options: const ['Alpha', 'Beta', 'Gamma', 'Delta', 'Echo'],
            markscheme: Markscheme(
              correctAnswer: 'Beta||Gamma',
              acceptableAnswers: const ['Delta,Echo'],
            ),
            validationStatus: ValidationStatus.approved,
            createdAt: DateTime(2024, 1, 15),
            updatedAt: DateTime(2024, 1, 15),
          ),
        ];
        await pumpBank(tester, stored);

        await tester.tap(find.text('Pick four'));
        await tester.pumpAndSettle();

        final checkboxes = tester
            .widgetList<Checkbox>(find.byType(Checkbox))
            .map((c) => c.value)
            .toList();
        expect(checkboxes, [false, true, true, true, true]);

        await tapSave(tester);

        expect(stored.single.markscheme?.correctAnswer, 'Beta,Gamma,Delta,Echo');
        expect(stored.single.markscheme?.acceptableAnswers, isEmpty);
      });

      testWidgets('comma-containing options survive edit round-trip (#2442)', (
        tester,
      ) async {
        final stored = [
          Question(
            id: 'comma-opt-q',
            text: 'Pick the comma options',
            type: QuestionType.multiChoice,
            difficulty: 2,
            subjectId: 'sub1',
            topicId: 't1',
            options: const ['Alpha, beta', 'Gamma, delta', 'Plain'],
            markscheme: Markscheme(
              correctAnswer: 'Alpha, beta',
              acceptableAnswers: const ['Gamma, delta'],
            ),
            validationStatus: ValidationStatus.approved,
            createdAt: DateTime(2024, 1, 15),
            updatedAt: DateTime(2024, 1, 15),
          ),
        ];
        await pumpBank(tester, stored);

        await tester.tap(find.text('Pick the comma options'));
        await tester.pumpAndSettle();

        final checkboxes = tester
            .widgetList<Checkbox>(find.byType(Checkbox))
            .map((c) => c.value)
            .toList();
        expect(checkboxes, [true, true, false]);

        await tapSave(tester);

        expect(stored.single.options, ['Alpha, beta', 'Gamma, delta', 'Plain']);
        expect(stored.single.markscheme?.correctAnswer, '["Alpha, beta","Gamma, delta"]');
        expect(stored.single.markscheme?.acceptableAnswers, isEmpty);
      });

      testWidgets(
        'created multi-choice key with comma options reloads intact (#2442)',
        (tester) async {
          final stored = <Question>[];
          await pumpBank(tester, stored);

          await tester.tap(find.byType(FloatingActionButton));
          await tester.pumpAndSettle();
          await tester.enterText(
            _dialogField('Question text'),
            'Pick comma options',
          );
          await tester.pump();
          await _chooseDialogDropdown(tester, 2, 'Multiple Select');

          await tester.enterText(
            find.byWidgetPredicate(
              (w) => w is TextField && w.decoration?.hintText == 'Add Option 1',
            ),
            'Alpha, beta',
          );
          await tester.pump();
          await tester.enterText(
            find.byWidgetPredicate(
              (w) => w is TextField && w.decoration?.hintText == 'Add Option 2',
            ),
            'Gamma, delta',
          );
          await tester.pump();

          final dialogCheckboxes = find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(Checkbox),
          );
          await tester.ensureVisible(dialogCheckboxes.first);
          await tester.pumpAndSettle();
          await tester.tap(dialogCheckboxes.at(0));
          await tester.pumpAndSettle();
          await tester.ensureVisible(dialogCheckboxes.at(1));
          await tester.pumpAndSettle();
          await tester.tap(dialogCheckboxes.at(1));
          await tester.pumpAndSettle();

          await tapSave(tester);

          expect(stored, hasLength(1));
          expect(stored.single.type, QuestionType.multiChoice);
          expect(stored.single.markscheme?.correctAnswer, '["Alpha, beta","Gamma, delta"]');
          expect(stored.single.markscheme?.acceptableAnswers, isEmpty);

          // Reload via the edit dialog: both comma-containing options checked.
          await tester.tap(find.text('Pick comma options'));
          await tester.pumpAndSettle();
          expect(find.text('Edit Question'), findsOneWidget);
          final reloaded = tester
              .widgetList<Checkbox>(find.byType(Checkbox))
              .map((c) => c.value)
              .toList();
          expect(reloaded, [true, true]);

          await tapSave(tester);
          expect(stored.single.markscheme?.correctAnswer, '["Alpha, beta","Gamma, delta"]');
          expect(stored.single.markscheme?.acceptableAnswers, isEmpty);
        },
      );

      testWidgets(
        'removing an option shifts multi-choice correct set (#1003)',
        (tester) async {
          final stored = [multiChoiceQuestion()];
          await pumpBank(tester, stored);

          await tester.tap(find.text('Pick the primes'));
          await tester.pumpAndSettle();

          final removeFirst = find.byIcon(Icons.remove_circle_outline).first;
          await tester.ensureVisible(removeFirst);
          await tester.pumpAndSettle();
          await tester.tap(removeFirst);
          await tester.pumpAndSettle();

          final checkboxes = tester
              .widgetList<Checkbox>(find.byType(Checkbox))
              .map((c) => c.value)
              .toList();
          expect(checkboxes, [true, false, true]);

          await tapSave(tester);

          expect(stored.single.options, ['Beta', 'Gamma', 'Delta']);
          expect(stored.single.markscheme?.correctAnswer, 'Beta,Delta');
          expect(stored.single.markscheme?.acceptableAnswers, isEmpty);
        },
      );

      testWidgets(
        'clearing an option before the correct one keeps the correct answer (#1004)',
        (tester) async {
          final stored = [
            Question(
              id: 'single-q',
              text: 'Pick B',
              type: QuestionType.singleChoice,
              difficulty: 1,
              subjectId: 'sub1',
              topicId: 't1',
              options: const ['A', 'B', 'C'],
              markscheme: Markscheme(correctAnswer: 'B'),
              validationStatus: ValidationStatus.approved,
              createdAt: DateTime(2024, 1, 15),
              updatedAt: DateTime(2024, 1, 15),
            ),
          ];
          await pumpBank(tester, stored);

          await tester.tap(find.text('Pick B'));
          await tester.pumpAndSettle();

          final firstOption = find.byWidgetPredicate(
            (w) => w is TextField && w.decoration?.hintText == 'Add Option 1',
          );
          expect(firstOption, findsOneWidget);
          await tester.ensureVisible(firstOption);
          await tester.pumpAndSettle();
          await tester.enterText(firstOption, '');
          await tester.pump();

          await tapSave(tester);

          expect(stored.single.options, ['B', 'C']);
          expect(stored.single.markscheme?.correctAnswer, 'B');
        },
      );

      Future<void> fillCreateDialog(WidgetTester tester, String text) async {
        // A choice question needs a correct option before it can be saved
        // (#1464); these tests exercise the save-and-add-another mechanics.
        // Select it first, while the dialog content is still short enough for
        // the radio to be hit-testable.
        final radio = find.byType(Radio<int?>).first;
        await tester.ensureVisible(radio);
        await tester.pumpAndSettle();
        await tester.tap(radio);
        await tester.pump();

        await tester.enterText(_dialogField('Question text'), text);
        await tester.pump();
        await tester.enterText(
          find.byWidgetPredicate(
            (w) => w is TextField && w.decoration?.hintText == 'Add Option 1',
          ),
          'Option 1 text',
        );
        await tester.pump();
        await tester.enterText(
          find.byWidgetPredicate(
            (w) => w is TextField && w.decoration?.hintText == 'Add Option 2',
          ),
          'Option 2 text',
        );
        await tester.pump();
      }

      testWidgets(
        'save-and-add-another unchecked closes the create dialog (#1005)',
        (tester) async {
          final stored = <Question>[];
          await pumpBank(tester, stored);

          await tester.tap(find.byType(FloatingActionButton));
          await tester.pumpAndSettle();
          expect(find.text('Create Question'), findsOneWidget);
          // The checkbox label must match its effect: checked reopens, so the
          // old misleading "Save Only" label is gone.
          expect(find.text('Save Only'), findsNothing);
          final checkboxLabel = find.text('Save and add another');
          expect(checkboxLabel, findsOneWidget);
          await tester.ensureVisible(checkboxLabel);
          await tester.pumpAndSettle();

          await fillCreateDialog(tester, 'First created question');
          await tapSave(tester);

          expect(find.text('Create Question'), findsNothing);
          expect(stored, hasLength(1));
          expect(stored.single.text, 'First created question');
        },
      );

      testWidgets(
        'save-and-add-another checked reopens a cleared create dialog (#1005)',
        (tester) async {
          final stored = <Question>[];
          await pumpBank(tester, stored);

          await tester.tap(find.byType(FloatingActionButton));
          await tester.pumpAndSettle();

          final checkboxLabel = find.text('Save and add another');
          await tester.ensureVisible(checkboxLabel);
          await tester.pumpAndSettle();
          await tester.tap(checkboxLabel);
          await tester.pumpAndSettle();

          await fillCreateDialog(tester, 'First created question');
          await tapSave(tester);

          // Dialog reopened for another entry, with the form cleared.
          expect(find.text('Create Question'), findsOneWidget);
          expect(stored, hasLength(1));
          final questionField = tester.widget<TextField>(
            _dialogField('Question text'),
          );
          expect(questionField.controller!.text, isEmpty);

          await tester.tap(find.text('Cancel').first);
          await tester.pumpAndSettle();
          expect(find.text('Create Question'), findsNothing);
          expect(stored, hasLength(1));
        },
      );

      testWidgets(
        'save-and-add-another checked keeps the draft when the save fails (#1960)',
        (tester) async {
          final stored = <Question>[];
          final repo = _FakeQuestionRepo(stored)..createShouldFail = true;
          await tester.pumpWidget(
            _buildWidget(
              questionRepo: repo,
              subjectRepo: _FakeSubjectRepo(subjects),
              topicRepo: _FakeTopicRepo(topics),
              sourceRepo: _FakeSourceRepo([]),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.byType(FloatingActionButton));
          await tester.pumpAndSettle();

          final checkboxLabel = find.text('Save and add another');
          await tester.ensureVisible(checkboxLabel);
          await tester.pumpAndSettle();
          await tester.tap(checkboxLabel);
          await tester.pumpAndSettle();

          await fillCreateDialog(tester, 'Draft question that must survive');
          await tapSave(tester);

          // The failed save must not wipe the draft: the dialog reopens with
          // the typed text and options still in place so the student can retry.
          expect(find.text('Create Question'), findsOneWidget);
          expect(stored, isEmpty);
          final questionField = tester.widget<TextField>(
            _dialogField('Question text'),
          );
          expect(
            questionField.controller!.text,
            'Draft question that must survive',
          );
          final option1Field = tester.widget<TextField>(
            find.byWidgetPredicate(
              (w) => w is TextField && w.decoration?.hintText == 'Add Option 1',
            ),
          );
          expect(option1Field.controller!.text, 'Option 1 text');
          final option2Field = tester.widget<TextField>(
            find.byWidgetPredicate(
              (w) => w is TextField && w.decoration?.hintText == 'Add Option 2',
            ),
          );
          expect(option2Field.controller!.text, 'Option 2 text');

          await tester.tap(find.text('Cancel').first);
          await tester.pumpAndSettle();
          expect(find.text('Create Question'), findsNothing);
        },
      );

      testWidgets(
        'save failure without save-and-add-another keeps the draft dialog open (#645)',
        (tester) async {
          final stored = <Question>[];
          final repo = _FakeQuestionRepo(stored)..createShouldFail = true;
          await tester.pumpWidget(
            _buildWidget(
              questionRepo: repo,
              subjectRepo: _FakeSubjectRepo(subjects),
              topicRepo: _FakeTopicRepo(topics),
              sourceRepo: _FakeSourceRepo([]),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.byType(FloatingActionButton));
          await tester.pumpAndSettle();

          await fillCreateDialog(
            tester,
            'Draft question that must survive a failed save',
          );
          await tapSave(tester);

          // The failed save must not close the dialog or wipe the draft.
          expect(find.text('Create Question'), findsOneWidget);
          expect(stored, isEmpty);
          expect(find.text('Something went wrong'), findsOneWidget);
          final questionField = tester.widget<TextField>(
            _dialogField('Question text'),
          );
          expect(
            questionField.controller!.text,
            'Draft question that must survive a failed save',
          );
          final option1Field = tester.widget<TextField>(
            find.byWidgetPredicate(
              (w) => w is TextField && w.decoration?.hintText == 'Add Option 1',
            ),
          );
          expect(option1Field.controller!.text, 'Option 1 text');

          // Once the write recovers, the same draft is persisted and the dialog
          // closes.
          repo.createShouldFail = false;
          await tapSave(tester);
          expect(find.text('Create Question'), findsNothing);
          expect(stored, hasLength(1));
          expect(
            stored.single.text,
            'Draft question that must survive a failed save',
          );
        },
      );
    testWidgets(
        'create: switching single→multi saves checked boxes, not the stale radio (#2449)',
        (tester) async {
      final stored = <Question>[];
      await pumpBank(tester, stored);

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();

      await fillCreateDialog(tester, 'Type switch question');

      // Pick a radio while the type is single choice.
      final radios = find.byType(Radio<int?>);
      expect(radios, findsNWidgets(2));
      await tester.tap(radios.first);
      await tester.pumpAndSettle();

      // Switch to multiple select: the stale radio must not win over the boxes.
      await _chooseDialogDropdown(tester, 2, 'Multiple Select');

      // Two option checkboxes plus the "save and add another" tile checkbox.
      final checkboxes = find.byType(Checkbox);
      expect(checkboxes, findsNWidgets(3));
      await tester.tap(checkboxes.at(1));
      await tester.pumpAndSettle();

      await tapSave(tester);

      expect(stored, hasLength(1));
      expect(stored.single.type, QuestionType.multiChoice);
      expect(stored.single.markscheme?.correctAnswer, 'Option 2 text');
    });

    testWidgets(
        'edit: switching single→typed saves the typed answer, not the stale radio (#2449)',
        (tester) async {
      final stored = [
        Question(
          id: 'single-stale-q',
          text: 'Pick A',
          type: QuestionType.singleChoice,
          difficulty: 1,
          subjectId: 'sub1',
          topicId: 't1',
          options: const ['A', 'B'],
          markscheme: Markscheme(correctAnswer: 'A'),
          validationStatus: ValidationStatus.approved,
          createdAt: DateTime(2024, 1, 15),
          updatedAt: DateTime(2024, 1, 15),
        ),
      ];
      await pumpBank(tester, stored);

      await tester.tap(find.text('Pick A'));
      await tester.pumpAndSettle();

      await _chooseDialogDropdown(tester, 2, 'Text Answer');
      await tester.enterText(_dialogField('Correct Answer'), 'typed answer wins');
      await tester.pump();

      await tapSave(tester);

      expect(stored.single.type, QuestionType.typedAnswer);
      expect(stored.single.markscheme?.correctAnswer, 'typed answer wins');
    });

    testWidgets(
        'edit: switching multi→typed saves the typed answer, not stale checkboxes (#2449)',
        (tester) async {
      final stored = [multiChoiceQuestion()];
      await pumpBank(tester, stored);

      await tester.tap(find.text('Pick the primes'));
      await tester.pumpAndSettle();

      await _chooseDialogDropdown(tester, 2, 'Text Answer');
      await tester.enterText(_dialogField('Correct Answer'), 'typed wins');
      await tester.pump();

      await tapSave(tester);

      expect(stored.single.type, QuestionType.typedAnswer);
      expect(stored.single.markscheme?.correctAnswer, 'typed wins');
    });


    },
  );


  group('QuestionBankScreen - edit preserves markscheme alternatives (#640)', () {
    Question richSingleQuestion() => Question(
      id: 'rich-single-q',
      text: 'Capital of France?',
      type: QuestionType.singleChoice,
      difficulty: 1,
      subjectId: 'sub1',
      topicId: 't1',
      options: const ['Paris', 'Lyon', 'Marseille'],
      markscheme: Markscheme(
        questionId: 'rich-single-q',
        correctAnswer: 'Paris',
        acceptableAnswers: const ['Paris, France'],
        explanation: 'Paris is the capital',
        markschemePoints: 2,
        steps: [
          MarkSchemeStep(
            stepNumber: '1',
            requiredAnswer: 'Paris',
            points: 2,
            description: 'Name the capital',
          ),
        ],
      ),
      validationStatus: ValidationStatus.approved,
      createdAt: DateTime(2024, 1, 15),
      updatedAt: DateTime(2024, 1, 15),
    );

    Future<void> openEdit(WidgetTester tester, List<Question> stored) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(stored),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(stored.single.text));
      await tester.pumpAndSettle();
      expect(find.text('Edit Question'), findsOneWidget);
    }

    Future<void> tapSave(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
    }

    testWidgets(
      'editing only the text keeps acceptable answers, steps, explanation and points',
      (tester) async {
        final stored = [richSingleQuestion()];
        await openEdit(tester, stored);

        await tester.enterText(
          _dialogField('Question text'),
          'Capital city of France?',
        );
        await tester.pump();

        await tapSave(tester);

        final markscheme = stored.single.markscheme!;
        expect(stored.single.text, 'Capital city of France?');
        expect(markscheme.questionId, 'rich-single-q');
        expect(markscheme.correctAnswer, 'Paris');
        expect(markscheme.acceptableAnswers, ['Paris, France']);
        expect(markscheme.explanation, 'Paris is the capital');
        expect(markscheme.markschemePoints, 2);
        expect(markscheme.steps.map((s) => s.requiredAnswer).toList(), [
          'Paris',
        ]);
      },
    );

    testWidgets(
      'retargeting the correct option drops stale acceptable answers',
      (tester) async {
        final stored = [richSingleQuestion()];
        await openEdit(tester, stored);

        final radios = find.byType(Radio<int?>);
        expect(radios, findsNWidgets(3));
        await tester.ensureVisible(radios.at(1));
        await tester.pumpAndSettle();
        await tester.tap(radios.at(1));
        await tester.pump();

        _expectSelectedKey(tester, 2);
        await tapSave(tester);

        final markscheme = stored.single.markscheme!;
        expect(markscheme.correctAnswer, 'Lyon');
        // The old alternative belonged to the old key and must not grade it.
        expect(markscheme.acceptableAnswers, isEmpty);
        expect(markscheme.steps, hasLength(1));
      },
    );

    testWidgets('emptying every option clears the markscheme', (tester) async {
      final stored = [richSingleQuestion()];
      await openEdit(tester, stored);

      for (var i = 1; i <= 3; i++) {
        final field = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == 'Add Option $i',
        );
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        await tester.enterText(field, '');
        await tester.pump();
      }

      await tapSave(tester);

      expect(stored.single.options, isEmpty);
      expect(stored.single.markscheme, isNull);
    });
  });

  testWidgets('delete purges derived rows and Undo restores them (#4239)', (
    tester,
  ) async {
    final target = mockQuestions.first;
    final mastery = _FakeMasteryStateRepo([
      for (final id in [target.id, 'other'])
        QuestionMasteryState.initial(
          studentId: 'student',
          questionId: id,
          now: DateTime(2024),
        ),
    ]);
    final evaluations = _FakeEvaluationRepo();
    await tester.pumpWidget(
      _buildWidget(
        questionRepo: _FakeQuestionRepo(List.from(mockQuestions)),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
        masteryRepo: mastery,
        evaluationRepo: evaluations,
      ),
    );
    await tester.pumpAndSettle();

    final card = find
        .ancestor(of: find.text(target.text), matching: find.byType(Card))
        .first;
    await tester.tap(
      find.descendant(
        of: card,
        matching: find.byType(PopupMenuButton<String>),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<String>, 'Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(mastery.rows.map((r) => r.questionId), ['other']);
    expect(evaluations.deleted, [target.id]);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(mastery.rows.map((r) => r.questionId), ['other', target.id]);
  });

  group('QuestionBankScreen - edit preserves markscheme detail (#2178)', () {
    Question stepQuestion() => Question(
      id: 'step-q',
      text: 'Solve x + 2 = 5 showing your steps',
      type: QuestionType.stepByStep,
      difficulty: 1,
      subjectId: 'sub1',
      topicId: 't1',
      markscheme: Markscheme(
        questionId: 'step-q',
        correctAnswer: 'x = 3',
        acceptableAnswers: const ['3'],
        explanation: 'Subtract 2 from both sides',
        markschemePoints: 3,
        steps: [
          MarkSchemeStep(
            stepNumber: '1',
            requiredAnswer: 'x + 2 = 5',
            points: 1,
            description: 'Write the equation',
          ),
          MarkSchemeStep(
            stepNumber: '2',
            requiredAnswer: 'x = 3',
            points: 2,
            description: 'Subtract 2 from both sides',
          ),
        ],
      ),
      validationStatus: ValidationStatus.approved,
      createdAt: DateTime(2024, 1, 15),
      updatedAt: DateTime(2024, 1, 15),
    );

    testWidgets(
      'editing only the difficulty keeps steps, points, explanation and questionId',
      (tester) async {
        final stored = [stepQuestion()];
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo(stored),
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Solve x + 2 = 5 showing your steps'));
        await tester.pumpAndSettle();
        expect(find.text('Edit Question'), findsOneWidget);

        // Subject, topic, type, difficulty (sources dropdown absent: none set).
        await _chooseDialogDropdown(tester, 3, 'Hard');

        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();

        final saved = stored.single;
        expect(saved.difficulty, 3);
        final markscheme = saved.markscheme!;
        expect(markscheme.questionId, 'step-q');
        expect(markscheme.correctAnswer, 'x = 3');
        expect(markscheme.acceptableAnswers, ['3']);
        expect(markscheme.explanation, 'Subtract 2 from both sides');
        expect(markscheme.markschemePoints, 3);
        expect(markscheme.steps.map((s) => s.requiredAnswer).toList(), [
          'x + 2 = 5',
          'x = 3',
        ]);
      },
    );

    testWidgets('editing the answer key keeps the stored steps', (
      tester,
    ) async {
      final stored = [stepQuestion()];
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(stored),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Solve x + 2 = 5 showing your steps'));
      await tester.pumpAndSettle();

      final answerField = _dialogField('Correct Answer');
      expect(answerField, findsOneWidget);
      await tester.enterText(answerField, 'x = 3 (final)');
      await tester.pump();

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      final markscheme = stored.single.markscheme!;
      expect(markscheme.correctAnswer, 'x = 3 (final)');
      expect(markscheme.steps, hasLength(2));
      expect(markscheme.markschemePoints, 3);
      expect(markscheme.questionId, 'step-q');
    });
  });

  group(
    'QuestionBankScreen - dangling subject and draft validation (#2889, #2890)',
    () {
      Question storedQuestion({
        required String id,
        required String text,
        required QuestionType type,
        String subjectId = 'sub1',
        List<String> options = const [],
        Markscheme? markscheme,
      }) {
        return Question(
          id: id,
          text: text,
          type: type,
          difficulty: 1,
          subjectId: subjectId,
          topicId: 't1',
          options: options,
          markscheme: markscheme,
          validationStatus: ValidationStatus.approved,
          createdAt: DateTime(2024, 1, 1),
          updatedAt: DateTime(2024, 1, 1),
        );
      }

      Finder optionField(int index) => find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Add Option $index',
      );

      testWidgets('editing a question with a deleted subject opens and saves', (
        tester,
      ) async {
        final stored = [
          storedQuestion(
            id: 'orphan-q',
            text: 'Orphan subject question',
            type: QuestionType.typedAnswer,
            subjectId: 'deleted-sub',
            markscheme: Markscheme(correctAnswer: 'A'),
          ),
        ];
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo(stored),
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Orphan subject question'));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Edit Question'), findsOneWidget);

        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();

        expect(find.text('Edit Question'), findsNothing);
        // The dangling id is sanitised to "none" instead of crashing.
        expect(stored.single.subjectId, '');
      });

      testWidgets('create with an empty stem shows an inline error', (
        tester,
      ) async {
        final stored = <Question>[];
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo(stored),
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();

        await tester.enterText(optionField(1), 'Option 1 text');
        await tester.enterText(optionField(2), 'Option 2 text');
        await tester.pump();

        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pump();

        expect(find.text('Question text is required'), findsOneWidget);
        expect(find.text('Create Question'), findsOneWidget);
        expect(stored, isEmpty);
      });

      testWidgets('create with a blank option shows an inline error', (
        tester,
      ) async {
        final stored = <Question>[];
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo(stored),
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();

        await tester.enterText(_dialogField('Question text'), 'New question');
        await tester.enterText(optionField(1), 'Option 1 text');
        await tester.pump();

        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pump();

        expect(find.text('Option cannot be empty'), findsOneWidget);
        expect(find.text('Create Question'), findsOneWidget);
        expect(stored, isEmpty);
      });

      testWidgets('edit with an empty stem shows an inline error', (
        tester,
      ) async {
        final stored = [
          storedQuestion(
            id: 'typed-q',
            text: 'Typed question',
            type: QuestionType.typedAnswer,
            markscheme: Markscheme(correctAnswer: 'A'),
          ),
        ];
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo(stored),
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Typed question'));
        await tester.pumpAndSettle();
        await tester.enterText(_dialogField('Question text'), '');
        await tester.pump();

        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pump();

        expect(find.text('Question text is required'), findsOneWidget);
        expect(find.text('Edit Question'), findsOneWidget);
        expect(stored.single.text, 'Typed question');
      });

      testWidgets('edit with a blank option shows an inline error', (
        tester,
      ) async {
        final stored = [
          storedQuestion(
            id: 'choice-q',
            text: 'Choice question',
            type: QuestionType.singleChoice,
            options: const ['A', 'B'],
            markscheme: Markscheme(correctAnswer: 'A'),
          ),
        ];
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo(stored),
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Choice question'));
        await tester.pumpAndSettle();
        await tester.enterText(optionField(1), '');
        await tester.pump();

        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pump();

        expect(find.text('Option cannot be empty'), findsOneWidget);
        expect(find.text('Edit Question'), findsOneWidget);
        expect(stored.single.options, ['A', 'B']);
      });
    },
  );

  group('QuestionBankScreen - locale switch', () {
    testWidgets('error message follows locale switch', (tester) async {
      final questionRepo = _FakeQuestionRepo([]);
      questionRepo.setShouldThrow(true);
      final harnessKey = GlobalKey<LocaleSwitchHarnessState>();
      await tester.pumpWidget(
        LocaleSwitchHarness(
          key: harnessKey,
          child: ProviderScope(
            overrides: [
              questionRepositoryProvider.overrideWithValue(questionRepo),
              subjectRepositoryProvider.overrideWithValue(_FakeSubjectRepo([])),
              topicRepositoryProvider.overrideWithValue(_FakeTopicRepo([])),
              sourceRepositoryProvider.overrideWithValue(_FakeSourceRepo([])),
            ],
            child: const QuestionBankScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      harnessKey.currentState!.switchLocale(const Locale('es'));
      await tester.pumpAndSettle();

      expect(find.text('Algo salió mal'), findsOneWidget);
      expect(find.text('Something went wrong'), findsNothing);
    });
  });

  group('QuestionBankScreen - export and edit guards (#2458, #2456)', () {
    // Local fixtures: the shared mockQuestions list is mutated by other tests.
    final exportQuestions = [
      Question(
        id: 'eq1',
        text: 'Export physics one',
        type: QuestionType.singleChoice,
        difficulty: 1,
        subjectId: 'sub1',
        topicId: 't1',
        createdAt: DateTime(2024, 1, 1),
        updatedAt: DateTime(2024, 1, 1),
      ),
      Question(
        id: 'eq2',
        text: 'Export chemistry',
        type: QuestionType.typedAnswer,
        difficulty: 2,
        subjectId: 'sub2',
        topicId: 't2',
        createdAt: DateTime(2024, 1, 1),
        updatedAt: DateTime(2024, 1, 1),
      ),
      Question(
        id: 'eq3',
        text: 'Export physics two',
        type: QuestionType.mathExpression,
        difficulty: 3,
        subjectId: 'sub1',
        topicId: 't1',
        createdAt: DateTime(2024, 1, 1),
        updatedAt: DateTime(2024, 1, 1),
      ),
    ];

    testWidgets(
      'export backup contains every question while a subject filter is active (#2458)',
      (tester) async {
        final tmpDir = Directory.systemTemp.createTempSync(
          'qbank_export_test_',
        );
        addTearDown(() => tmpDir.deleteSync(recursive: true));
        PathProviderPlatform.instance = _FakePathProvider(tmpDir.path);
        final sharePlatform = _CapturingSharePlatform();
        SharePlatform.instance = sharePlatform;

        await tester.pumpWidget(
          _buildWidget(
            questionRepo: _FakeQuestionRepo(List.from(exportQuestions)),
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        // Restrict the visible list to Physics: only eq1 and eq3 remain on screen.
        await tester.tap(find.text('All subjects').last);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, 'Physics'));
        await tester.pumpAndSettle();
        expect(find.text('Export chemistry'), findsNothing);

        await tester.tap(find.byTooltip('Export Backup'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Export CSV').last);
        await tester.pumpAndSettle();

        // The dialog announces the whole bank, not the filtered subset.
        expect(find.text('Questions: 3'), findsOneWidget);

        await tester.tap(find.text('Export CSV'));
        await tester.pumpAndSettle();

        // File IO is real: give it time, draining the app's continuation
        // between pumps, until the export reaches share_plus.
        for (var i = 0; i < 50 && sharePlatform.calls.isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
        expect(sharePlatform.calls, hasLength(1));

        // #2206: every export gets its own file, and the temp file is
        // removed once the share sheet is done with it. Contents are
        // captured while the share sheet still has the file.
        final sharedPath = sharePlatform.calls.single.files!.single.path;
        // #4115: inside a private per-export directory, not the temp root.
        expect(sharedPath, startsWith(tmpDir.path));
        expect(sharedPath, contains('studyking-export-'));
        expect(sharedPath, contains('questions_export_'));
        expect(sharedPath, endsWith('.csv'));
        final content = sharePlatform.sharedContents.single;
        expect(content, contains('eq1'));
        expect(content, contains('eq2'));
        expect(content, contains('eq3'));
        // Header plus one row per question.
        expect(content.trim().split('\n'), hasLength(4));

        for (var i = 0; i < 50 && tmpDir.listSync().isNotEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
        expect(tmpDir.listSync(), isEmpty);
      },
    );

    testWidgets(
      'clearing the text and saving keeps the edit dialog open and persists nothing (#2456)',
      (tester) async {
        final repo = _FakeQuestionRepo(List.from(mockQuestions));
        await tester.pumpWidget(
          _buildWidget(
            questionRepo: repo,
            subjectRepo: _FakeSubjectRepo(subjects),
            topicRepo: _FakeTopicRepo(topics),
            sourceRepo: _FakeSourceRepo([]),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('What is Newton\'s first law?'));
        await tester.pumpAndSettle();
        expect(find.text('Edit Question'), findsOneWidget);

        final textField = _dialogField('Question text');
        await tester.enterText(textField, '   ');
        await tester.pump();

        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        // Dialog stays open with an inline error instead of saving.
        expect(find.text('Edit Question'), findsOneWidget);
        expect(find.text('Question text is required'), findsOneWidget);

        final stored = await repo.getAll();
        expect(
          stored.data!.firstWhere((q) => q.id == 'q1').text,
          'What is Newton\'s first law?',
        );

        // Typing a real text clears the error and lets the edit through.
        await tester.enterText(textField, 'What is Newton\'s third law?');
        await tester.pump();
        expect(find.text('Question text is required'), findsNothing);

        await tester.tap(find.text('Save'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(find.text('Edit Question'), findsNothing);
        final saved = await repo.getAll();
        expect(
          saved.data!.firstWhere((q) => q.id == 'q1').text,
          'What is Newton\'s third law?',
        );
      },
    );
  });

  group('QuestionBankScreen - answer key correctness (#1464, #1465)', () {
    Future<void> pumpBank(WidgetTester tester, List<Question> stored) async {
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: _FakeQuestionRepo(stored),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tapSave(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
    }

    Future<void> fillCreateTextAndOptions(
      WidgetTester tester,
      String text,
    ) async {
      await tester.enterText(_dialogField('Question text'), text);
      await tester.pump();
      await tester.enterText(
        find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == 'Add Option 1',
        ),
        'Option 1 text',
      );
      await tester.pump();
      await tester.enterText(
        find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == 'Add Option 2',
        ),
        'Option 2 text',
      );
      await tester.pump();
    }

    testWidgets(
      'create single-choice question without a correct option is blocked (#1464)',
      (tester) async {
        final stored = <Question>[];
        await pumpBank(tester, stored);

        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        await fillCreateTextAndOptions(tester, 'Pick one');

        await tapSave(tester);

        // Dialog stays open with an inline error; nothing persisted.
        expect(find.text('Create Question'), findsOneWidget);
        final errorText = find.text('Enter the correct answer');
        expect(errorText, findsOneWidget);
        await tester.ensureVisible(errorText);
        await tester.pumpAndSettle();
        expect(stored, isEmpty);

        // Selecting an option clears the error and lets the save through.
        final radio = find.byType(Radio<int?>).first;
        await tester.ensureVisible(radio);
        await tester.pumpAndSettle();
        await tester.tap(radio);
        await tester.pump();
        _expectSelectedKey(tester, 1);
        expect(errorText, findsNothing);

        await tapSave(tester);

        expect(find.text('Create Question'), findsNothing);
        expect(stored, hasLength(1));
        expect(stored.single.markscheme?.correctAnswer, 'Option 1 text');
      },
    );

    testWidgets(
      'create multi-choice question without a correct option is blocked (#1464)',
      (tester) async {
        final stored = <Question>[];
        await pumpBank(tester, stored);

        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        await _chooseDialogDropdown(tester, 2, 'Multiple Select');
        await fillCreateTextAndOptions(tester, 'Pick all that apply');

        await tapSave(tester);

        expect(find.text('Create Question'), findsOneWidget);
        final errorText = find.text('Enter the correct answer');
        expect(errorText, findsOneWidget);
        await tester.ensureVisible(errorText);
        await tester.pumpAndSettle();
        expect(stored, isEmpty);

        // Checking a box clears the error and lets the save through.
        final checkbox = find.byType(Checkbox).first;
        await tester.ensureVisible(checkbox);
        await tester.pumpAndSettle();
        await tester.tap(checkbox);
        await tester.pump();
        _expectSelectedKey(tester, 1);
        expect(errorText, findsNothing);

        await tapSave(tester);

        expect(find.text('Create Question'), findsNothing);
        expect(stored, hasLength(1));
        expect(stored.single.markscheme?.correctAnswer, 'Option 1 text');
      },
    );

    testWidgets(
      'deleting the correct option and saving clears the markscheme (#1465)',
      (tester) async {
        final stored = [
          Question(
            id: 'stale-q',
            text: 'Pick B',
            type: QuestionType.singleChoice,
            difficulty: 1,
            subjectId: 'sub1',
            topicId: 't1',
            options: const ['A', 'B', 'C'],
            markscheme: Markscheme(correctAnswer: 'B'),
            validationStatus: ValidationStatus.approved,
            createdAt: DateTime(2024, 1, 15),
            updatedAt: DateTime(2024, 1, 15),
          ),
        ];
        await pumpBank(tester, stored);

        await tester.tap(find.text('Pick B'));
        await tester.pumpAndSettle();
        expect(find.text('Edit Question'), findsOneWidget);

        // Remove the option that is the current answer key (B, second field).
        final removeButtons = find.byIcon(Icons.remove_circle_outline);
        expect(removeButtons, findsNWidgets(3));
        await tester.ensureVisible(removeButtons.at(1));
        await tester.pumpAndSettle();
        await tester.tap(removeButtons.at(1));
        await tester.pumpAndSettle();

        await tapSave(tester);

        // Nothing is saved without a key (#2766).
        expect(find.text('Edit Question'), findsOneWidget);
        expect(stored.single.options, ['A', 'B', 'C']);

        final radio = find.byType(Radio<int?>).first;
        await tester.ensureVisible(radio);
        await tester.pumpAndSettle();
        await tester.tap(radio);
        await tester.pump();
        await tapSave(tester);

        // The stale key is gone instead of surviving copyWith.
        expect(stored.single.options, ['A', 'C']);
        expect(stored.single.markscheme?.correctAnswer, 'A');
      },
    );

    testWidgets(
      'saved choice question never keeps a key whose option was removed (#1465)',
      (tester) async {
        final stored = [
          Question(
            id: 'stale-multi-q',
            text: 'Pick the primes',
            type: QuestionType.multiChoice,
            difficulty: 1,
            subjectId: 'sub1',
            topicId: 't1',
            options: const ['2', '3', '4'],
            markscheme: Markscheme(
              correctAnswer: '3',
              acceptableAnswers: const ['4'],
            ),
            validationStatus: ValidationStatus.approved,
            createdAt: DateTime(2024, 1, 15),
            updatedAt: DateTime(2024, 1, 15),
          ),
        ];
        await pumpBank(tester, stored);

        await tester.tap(find.text('Pick the primes'));
        await tester.pumpAndSettle();

        // Remove the option backing the secondary acceptable answer (4).
        final removeButtons = find.byIcon(Icons.remove_circle_outline);
        expect(removeButtons, findsNWidgets(3));
        await tester.ensureVisible(removeButtons.at(2));
        await tester.pumpAndSettle();
        await tester.tap(removeButtons.at(2));
        await tester.pumpAndSettle();

        await tapSave(tester);

        expect(stored.single.options, ['2', '3']);
        // Only the surviving correct option remains: the acceptable answer
        // backed by the removed option (4) is gone, never stored stale.
        final markscheme = stored.single.markscheme;
        expect(markscheme, isNotNull);
        expect(markscheme!.correctAnswer, '3');
        expect(markscheme.acceptableAnswers, isEmpty);
      },
    );
  });

  group('in-flight import guard', () {
    testWidgets('a second text import cannot start while the first saves',
        (tester) async {
      final stored = <Question>[];
      final repo = _FakeQuestionRepo(stored);
      final gate = Completer<bool>();
      repo.createGate = gate;
      await tester.pumpWidget(
        _buildWidget(
          questionRepo: repo,
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> startImport(String text) async {
        await tester.tap(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.byType(PopupMenuButton<String>),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Import Backup'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          ),
          text,
        );
        await tester.pump();
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
      }

      await startImport('First import?');
      // The first save loop is now awaiting the repository gate.
      expect(stored, isEmpty);

      await tester.tap(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      await tester.pumpAndSettle();
      final importItem = tester.widget<PopupMenuItem<String>>(
        find.widgetWithText(PopupMenuItem<String>, 'Import Backup'),
      );
      expect(importItem.enabled, isFalse);
      await tester.tap(find.text('Import Backup'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);

      gate.complete(true);
      await tester.pumpAndSettle();
      expect(stored.length, 1);
    });

  });

  group('QuestionBankScreen - practice UI correctness', () {
    // #2517: the type sheet was a non-scrollable Column in a capped sheet.
    testWidgets('type filter sheet scrolls and its last option is tappable on a 640 dp screen',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 640);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo(sources),
      ));
      await tester.pumpAndSettle();

      // The type chip is the first "All types" chip (model chip is second).
      await tester.tap(find.text('All types').first);
      await tester.pumpAndSettle();

      // No RenderFlex overflow while laying the 12-option sheet out.
      expect(tester.takeException(), isNull);

      final l10n = AppLocalizationsEn();
      final lastType = QuestionType.values.last;
      final lastLabel = questionTypeLabel(lastType, l10n);

      final sheetScrollable = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text(lastLabel),
        60,
        scrollable: sheetScrollable,
      );
      expect(tester.takeException(), isNull);

      await tester.tap(find.text(lastLabel));
      await tester.pumpAndSettle();

      // Sheet closed and the selected type is now the chip label.
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text(lastLabel), findsOneWidget);
    });

    // #2520: the edit dialog kept source ids from the previous subject.
    testWidgets('switching subject in the edit dialog saves no source ids from the old subject',
        (tester) async {
      final repo = _FakeQuestionRepo(List.from(mockQuestions));
      await tester.pumpWidget(_buildWidget(
        questionRepo: repo,
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo(sources),
      ));
      await tester.pumpAndSettle();

      // q1 belongs to Physics and has source src1 ("Physics Textbook").
      await tester.tap(find.text('What is Newton\'s first law?'));
      await tester.pumpAndSettle();
      expect(find.text('Physics Textbook'), findsOneWidget);

      // Subject dropdown is the first dropdown of the edit dialog.
      await _chooseDialogDropdown(tester, 0, 'Chemistry');
      await tester.pumpAndSettle();

      // Chemistry has no sources: the stale chip is gone from the form.
      expect(find.text('Physics Textbook'), findsNothing);

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      final saved = repo._questions.firstWhere((q) => q.id == 'q1');
      expect(saved.subjectId, 'sub2');
      expect(saved.sourceIds, isEmpty);
    });
  });
}
