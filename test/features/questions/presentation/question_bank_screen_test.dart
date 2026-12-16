import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/models/source_model.dart';
import 'package:studyking/features/ingestion/data/repositories/source_repository.dart';
import 'package:studyking/features/questions/providers/question_providers.dart' show questionRepositoryProvider, sourceRepositoryProvider;
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/services/answer_validation_service.dart';
import 'package:studyking/features/questions/presentation/question_bank_screen.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/providers/subject_repository_provider.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/subjects/providers/topic_repository_provider.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';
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
  Future<void> init() async {}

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

  @override
  Future<Result<void>> setValidationStatus(
    String questionId,
    ValidationStatus status,
  ) async {
    final index = _questions.indexWhere((q) => q.id == questionId);
    if (index == -1) return Result.failure('Question_not_found');
    _questions[index] = _questions[index].copyWith(validationStatus: status);
    return Result.success(null);
  }
}

class _FakeSubjectRepo extends SubjectRepository {
  final List<Subject> _subjects;
  bool getAllShouldFail = false;

  _FakeSubjectRepo(this._subjects);

  @override
  Future<void> init() async {}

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
  Future<Result<List<Topic>>> getAll() async => Result.success(List.from(_topics));

  @override
  Future<Result<List<Topic>>> getBySubject(String subjectId) async =>
      Result.success(_topics.where((t) => t.subjectId == subjectId).toList());
}

class _FakeSourceRepo extends SourceRepository {
  final List<Source> _sources;

  _FakeSourceRepo(this._sources);

  @override
  Future<void> init() async {}

  @override
  Future<Result<List<Source>>> getAll() async => Result.success(List.from(_sources));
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

Widget _buildWidget({
  QuestionRepository? questionRepo,
  SubjectRepository? subjectRepo,
  TopicRepository? topicRepo,
  SourceRepository? sourceRepo,
  TestNavigatorObserver? navigatorObserver,
  String? initialQuestionId,
}) {
  return ProviderScope(
    overrides: [
      if (questionRepo != null)
        questionRepositoryProvider.overrideWithValue(questionRepo),
      if (subjectRepo != null)
        subjectRepositoryProvider.overrideWithValue(subjectRepo),
      if (topicRepo != null)
        topicRepositoryProvider.overrideWithValue(topicRepo),
      if (sourceRepo != null)
        sourceRepositoryProvider.overrideWithValue(sourceRepo),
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
  Topic(id: 't1', subjectId: 'sub1', title: 'Mechanics', description: '', sortOrder: 1, syllabusText: ''),
  Topic(id: 't2', subjectId: 'sub2', title: 'Water Chemistry', description: '', sortOrder: 1, syllabusText: ''),
];

final sources = [
  Source(id: 'src1', title: 'Physics Textbook', type: SourceType.textbook, subjectId: 'sub1', studentId: 'stu1', createdAt: DateTime(2024, 1, 1)),
  Source(id: 'src2', title: 'Khan Academy', type: SourceType.video, subjectId: 'sub1', studentId: 'stu1', createdAt: DateTime(2024, 1, 1)),
  Source(id: 'src3', title: 'Practice Worksheets', type: SourceType.pdf, subjectId: 'sub1', studentId: 'stu1', createdAt: DateTime(2024, 1, 1)),
];

void main() {
  group('QuestionBankScreen', () {
    testWidgets('renders question list with mock data', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Question Bank'), findsOneWidget);
      expect(find.text('What is Newton\'s first law?'), findsOneWidget);
      expect(find.text('What is the chemical formula for water?'), findsOneWidget);
      expect(find.text('Solve for x: 2x + 3 = 7'), findsOneWidget);
    });

    testWidgets('renders empty state when no questions', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo([]),
        subjectRepo: _FakeSubjectRepo([]),
        topicRepo: _FakeTopicRepo([]),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('No Questions Available'), findsOneWidget);
      expect(find.byIcon(Icons.help_outline), findsOneWidget);
    });

    testWidgets('filters questions by search query', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'Newton');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsOneWidget);
      expect(find.text('What is the chemical formula for water?'), findsNothing);
      expect(find.text('Solve for x: 2x + 3 = 7'), findsNothing);
    });

    testWidgets('shows subject filter chip and can open subject filter bottom sheet', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('All subjects'), findsWidgets);

      await tester.tap(find.text('All subjects').last);
      await tester.pumpAndSettle();

      expect(find.text('Physics'), findsWidgets);
      expect(find.text('Chemistry'), findsWidgets);
    });

    testWidgets('error state renders retry button', (tester) async {
      final questionRepo = _FakeQuestionRepo(mockQuestions);
      questionRepo.setShouldThrow(true);

      await tester.pumpWidget(_buildWidget(
        questionRepo: questionRepo,
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('create dialog shows answer options for single choice type', (tester) async {
      final repo = _FakeQuestionRepo(mockQuestions);
      await tester.pumpWidget(_buildWidget(
        questionRepo: repo,
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();

      expect(find.text('Create Question'), findsOneWidget);
      expect(find.text('Answer Options'), findsOneWidget);
      expect(find.text('Add Option'), findsWidgets);
    });

    testWidgets('displays question count', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Questions: 3'), findsOneWidget);
    });

    testWidgets('question cards display subject and topic names', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Physics'), findsWidgets);
      expect(find.text('Chemistry'), findsWidgets);
      expect(find.text('Mechanics'), findsWidgets);
      expect(find.text('Water Chemistry'), findsWidgets);
    });

    testWidgets('question cards display source count', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo(sources),
      ));
      await tester.pumpAndSettle();

      expect(find.text('1 source'), findsWidgets);
      expect(find.text('2 sources'), findsWidgets);
    });

    testWidgets('question cards show type chips', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Multiple Choice'), findsOneWidget);
      expect(find.text('Text Answer'), findsOneWidget);
      expect(find.text('Math'), findsOneWidget);
    });

    testWidgets('question cards show difficulty chips', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Difficulty: Easy'), findsOneWidget);
      expect(find.text('Difficulty: Medium'), findsOneWidget);
      expect(find.text('Difficulty: Hard'), findsOneWidget);
      expect(find.text('Difficulty: 1'), findsNothing);
      expect(find.text('Difficulty: 2'), findsNothing);
      expect(find.text('Difficulty: 3'), findsNothing);
    });

    testWidgets('popup menu is present on each question card', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      final popupMenus = find.byType(PopupMenuButton<String>);
      // 3 question cards + 1 AppBar export menu
      expect(popupMenus, findsNWidgets(4));
    });

    testWidgets('all three filter chips are displayed', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo(sources),
      ));
      await tester.pumpAndSettle();

      expect(find.text('All subjects'), findsWidgets);
      // Two chips show "All types": type filter and model filter (both default to All types)
      expect(find.text('All types'), findsNWidgets(2));
      expect(find.text('All sources'), findsOneWidget);
    });

    testWidgets('FloatingActionButton is present', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(FloatingActionButton), findsOneWidget);
    });

    testWidgets('selection mode toggle and cancel', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Select multiple'));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Cancel selection'), findsOneWidget);
      expect(find.byTooltip('Delete selected'), findsOneWidget);

      await tester.tap(find.byTooltip('Cancel selection'));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Select multiple'), findsOneWidget);
    });

    testWidgets('selecting question in selection mode shows checkbox', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Select multiple'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('What is Newton\'s first law?'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.check_box), findsOneWidget);
    });

    for (final editing in [true, false]) {
      testWidgets('switching subjects clears the topic when ${editing ? "editing" : "creating"}',
          (tester) async {
        await tester.pumpWidget(_buildWidget(
          questionRepo: _FakeQuestionRepo(List.from(mockQuestions)),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ));
        await tester.pumpAndSettle();
        await tester.tap(editing
            ? find.text(mockQuestions.first.text)
            : find.byType(FloatingActionButton));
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
      });
    }

    testWidgets('edit question dialog changes text', (tester) async {
      final repo = _FakeQuestionRepo(List.from(mockQuestions));
      await tester.pumpWidget(_buildWidget(
        questionRepo: repo,
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('What is Newton\'s first law?'));
      await tester.pumpAndSettle();

      expect(find.text('Edit Question'), findsOneWidget);

      final textField = find.byType(TextField).first;
      await tester.enterText(textField, 'What is Newton\'s third law?');
      await tester.pump();

      // #2766: a single-choice question cannot be saved without a
      // selected correct option, so fill the (empty) options and
      // select the first one before saving.
      for (final hint in ['Add Option 1', 'Add Option 2']) {
        final optionField = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == hint,
        );
        await tester.ensureVisible(optionField);
        await tester.pumpAndSettle();
        await tester.enterText(optionField, hint == 'Add Option 1' ? 'A' : 'B');
        await tester.pump();
      }
      await tester.tap(find.byType(Radio<int?>).first);
      await tester.pump();

      await tester.tap(find.text('Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s third law?'), findsOneWidget);
      expect(find.text('What is Newton\'s first law?'), findsNothing);
    });

    testWidgets('edit question keeps original and shows error when save fails', (tester) async {
      final repo = _FakeQuestionRepo(List.from(mockQuestions));
      repo.saveShouldFail = true;
      await tester.pumpWidget(_buildWidget(
        questionRepo: repo,
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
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

      // #2766: select a correct option so Save reaches the repository
      // (whose failure this test exercises).
      for (final hint in ['Add Option 1', 'Add Option 2']) {
        final optionField = find.byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == hint,
        );
        await tester.ensureVisible(optionField);
        await tester.pumpAndSettle();
        await tester.enterText(optionField, hint == 'Add Option 1' ? 'A' : 'B');
        await tester.pump();
      }
      final radio = find.byType(Radio<int?>).first;
      await tester.ensureVisible(radio);
      await tester.pumpAndSettle();
      await tester.tap(radio);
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
    });

    testWidgets('popup menu shows edit and delete options', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();

      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
    });

    testWidgets('subject filter filters questions to show only selected subject', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('All subjects').last);
      await tester.pumpAndSettle();

      final physicsTile = find.widgetWithText(ListTile, 'Physics');
      await tester.tap(physicsTile);
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsOneWidget);
      expect(find.text('Solve for x: 2x + 3 = 7'), findsOneWidget);
      expect(find.text('What is the chemical formula for water?'), findsNothing);
    });

    testWidgets('type filter chip is present and tappable', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('All types'), findsWidgets);
    });

    testWidgets('source filter filters questions', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo(sources),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('All sources'));
      await tester.pumpAndSettle();

      final physicsTile = find.widgetWithText(ListTile, 'Physics Textbook');
      await tester.tap(physicsTile);
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsOneWidget);
      expect(find.text('What is the chemical formula for water?'), findsNothing);
      expect(find.text('Solve for x: 2x + 3 = 7'), findsNothing);
    });

    testWidgets('RefreshIndicator is present', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(RefreshIndicator), findsOneWidget);
    });

    testWidgets('question cards show Manual chip', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Manual'), findsWidgets);
    });

    testWidgets('search text field filters and restores on clear', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      final searchField = find.byType(TextField).first;
      await tester.enterText(searchField, 'Newton');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsOneWidget);
      expect(find.text('What is the chemical formula for water?'), findsNothing);
      expect(find.text('Solve for x: 2x + 3 = 7'), findsNothing);

      await tester.enterText(searchField, '');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsOneWidget);
      expect(find.text('What is the chemical formula for water?'), findsOneWidget);
      expect(find.text('Solve for x: 2x + 3 = 7'), findsOneWidget);
    });

    testWidgets('filter by subject and search together', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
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

      await tester.pumpWidget(_buildWidget(
        questionRepo: questionRepo,
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsOneWidget);

      questionRepo.setShouldThrow(false);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsOneWidget);
      expect(find.text('What is the chemical formula for water?'), findsOneWidget);
      expect(find.text('Solve for x: 2x + 3 = 7'), findsOneWidget);
    });

    testWidgets('delete question through popup menu with confirmation', (tester) async {
      final repo = _FakeQuestionRepo(List.from(mockQuestions));
      await tester.pumpWidget(_buildWidget(
        questionRepo: repo,
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsOneWidget);

      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();

      expect(find.text('Delete Question'), findsOneWidget);
      expect(find.text('Are you sure you want to delete this question?'), findsOneWidget);

      await tester.tap(find.text('Delete').first);
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsNothing);
      expect(find.text('Questions: 2'), findsOneWidget);
    });

    testWidgets('multi-select delete removes selected questions', (tester) async {
      final repo = _FakeQuestionRepo(List.from(mockQuestions));
      await tester.pumpWidget(_buildWidget(
        questionRepo: repo,
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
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
      expect(find.text('What is the chemical formula for water?'), findsOneWidget);
      expect(find.text('Questions: 1'), findsOneWidget);
    });

    testWidgets('multi-select delete keeps questions and shows error when all deletes fail',
        (tester) async {
      final repo = _FakeQuestionRepo(List.from(mockQuestions));
      await tester.pumpWidget(_buildWidget(
        questionRepo: repo,
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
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
    });

    testWidgets('multi-select delete removes only successfully deleted questions on partial failure',
        (tester) async {
      final repo = _FakeQuestionRepo(List.from(mockQuestions));
      await tester.pumpWidget(_buildWidget(
        questionRepo: repo,
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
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
    });

    testWidgets('create question dialog cancel returns to screen', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();

      expect(find.text('Create Question'), findsOneWidget);

      await tester.tap(find.text('Cancel').first);
      await tester.pumpAndSettle();

      expect(find.text('Create Question'), findsNothing);
      expect(find.text('Question Bank'), findsOneWidget);
    });

    testWidgets('edit question dialog cancel returns to screen', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('What is Newton\'s first law?'));
      await tester.pumpAndSettle();

      expect(find.text('Edit Question'), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(find.text('Edit Question'), findsNothing);
    });

    testWidgets('multi-delete cancel closes confirmation dialog', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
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

    testWidgets('source filter chip clears when tapped on clear', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo(sources),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('All sources'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ListTile, 'Physics Textbook'));
      await tester.pumpAndSettle();

      expect(find.text('What is Newton\'s first law?'), findsOneWidget);
      expect(find.text('What is the chemical formula for water?'), findsNothing);
      expect(find.text('Questions: 1'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close).first);
      await tester.pumpAndSettle();

      expect(find.text('What is the chemical formula for water?'), findsOneWidget);
      expect(find.text('Questions: 3'), findsOneWidget);
    });

    testWidgets('shows AI-generated chip for questions with model', (tester) async {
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
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(aiQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('AI-generated'), findsOneWidget);
      expect(find.text('Manual'), findsNothing);
    });

    testWidgets('initialQuestionId scrolls to question', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
        initialQuestionId: 'q2',
      ));
      await tester.pumpAndSettle();

      expect(find.text('Question Bank'), findsOneWidget);
      expect(find.text('What is the chemical formula for water?'), findsOneWidget);
    });

    testWidgets('delete question confirms and shows undo action', (tester) async {
      final repo = _FakeQuestionRepo(List.from(mockQuestions));
      await tester.pumpWidget(_buildWidget(
        questionRepo: repo,
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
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
      await tester.pumpWidget(_buildWidget(
        questionRepo: repo,
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo(sources),
      ));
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
      await tester.pumpWidget(_buildWidget(
        questionRepo: repo,
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo(sources),
      ));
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

      // #2766: select a correct option before saving.
      tester.view.physicalSize = const Size(1200, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpAndSettle();
      final radio = find.byType(Radio<int?>).first;
      await tester.ensureVisible(radio);
      await tester.pumpAndSettle();
      await tester.tap(radio);
      await tester.pump();

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.text('New test question'), findsOneWidget);
    });

    testWidgets('delete question confirmation cancel does not delete', (tester) async {
      final repo = _FakeQuestionRepo(List.from(mockQuestions));
      await tester.pumpWidget(_buildWidget(
        questionRepo: repo,
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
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
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo([]),
        subjectRepo: _FakeSubjectRepo([]),
        topicRepo: _FakeTopicRepo([]),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('No Questions Available'), findsOneWidget);
      expect(find.byIcon(Icons.help_outline), findsOneWidget);
    });

    testWidgets('subject filter bottom sheet selects all subjects to clear filter', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('All subjects').last);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ListTile, 'Physics'));
      await tester.pumpAndSettle();

      expect(find.text('Questions: 2'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close).first);
      await tester.pumpAndSettle();

      expect(find.text('Questions: 3'), findsOneWidget);
    });

    testWidgets('source filter bottom sheet selects all sources to clear', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(mockQuestions),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo(sources),
      ));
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

    testWidgets('shows a variant count chip for questions with variants',
        (tester) async {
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

      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo([questionWithVariants]),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('What is 2 + 3?'), findsOneWidget);
      // 2 variants -> "2 variants" chip is rendered.
      expect(find.text('2 variants'), findsOneWidget);
    });

    testWidgets('CSV import feedback is localized with plural skipped rows',
        (tester) async {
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

        const pickerChannel = MethodChannel('miguelruivo.flutter.plugins.filepicker');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pickerChannel, (call) async => [
                  {
                    'path': csvFile.path,
                    'name': 'questions.csv',
                    'size': csvFile.lengthSync(),
                  },
                ]);
        addTearDown(() => TestDefaultBinaryMessengerBinding.instance
            .defaultBinaryMessenger.setMockMethodCallHandler(pickerChannel, null));

        final l10n = AppLocalizationsEn();
        await tester.pumpWidget(_buildWidget(
          questionRepo: _FakeQuestionRepo(mockQuestions),
          subjectRepo: _FakeSubjectRepo(subjects),
          topicRepo: _FakeTopicRepo(topics),
          sourceRepo: _FakeSourceRepo([]),
        ));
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
        for (var i = 0;
            i < 100 && find.text(feedbackText).evaluate().isEmpty;
            i++) {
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

    testWidgets('delete question then undo restores it to the list', (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(List.of(mockQuestions)),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      // Open the popup menu on the first question's card.
      final card = find.ancestor(
        of: find.text('What is Newton\'s first law?'),
        matching: find.byType(Card),
      ).first;
      await tester.tap(find.descendant(
        of: card,
        matching: find.byType(PopupMenuButton<String>),
      ));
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

    testWidgets('undo does not restore question when recreate write fails', (tester) async {
      final repo = _FakeQuestionRepo(List.of(mockQuestions));
      await tester.pumpWidget(_buildWidget(
        questionRepo: repo,
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      final card = find.ancestor(
        of: find.text('What is Newton\'s first law?'),
        matching: find.byType(Card),
      ).first;
      await tester.tap(find.descendant(
        of: card,
        matching: find.byType(PopupMenuButton<String>),
      ));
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

    testWidgets('question read failure (Result.failure) shows error state, not empty bank',
        (tester) async {
      final questionRepo = _FakeQuestionRepo([]);
      questionRepo.getAllShouldFail = true;
      await tester.pumpWidget(_buildWidget(
        questionRepo: questionRepo,
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('No Questions Available'), findsNothing);
    });

    testWidgets('subject read failure (Result.failure) shows error state, not empty bank',
        (tester) async {
      final subjectRepo = _FakeSubjectRepo(subjects)..getAllShouldFail = true;
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo([]),
        subjectRepo: subjectRepo,
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('No Questions Available'), findsNothing);
    });

    testWidgets('create non-choice question without correct answer is blocked',
        (tester) async {
      final stored = <Question>[];
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(stored),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.enterText(_dialogField('Question text'), 'Formula for water?');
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
    });

    testWidgets('create non-choice question with correct answer builds markscheme',
        (tester) async {
      final stored = <Question>[];
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(stored),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.enterText(_dialogField('Question text'), 'Formula for water?');
      await tester.pump();
      await _chooseDialogDropdown(tester, 2, 'Text Answer');

      final correctField = _dialogField('Correct Answer');
      await tester.ensureVisible(correctField);
      await tester.pumpAndSettle();
      await tester.enterText(correctField, 'H2O');
      await tester.pump();
      final acceptableField =
          _dialogField('Acceptable answers (comma-separated, optional)');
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
      expect(stored.single.markscheme?.acceptableAnswers,
          ['water', 'H2O molecule']);
    });

    testWidgets('edit non-choice question can set correct answer key',
        (tester) async {
      final stored = List<Question>.from(mockQuestions);
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(stored),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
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

    testWidgets('edit non-choice question without correct answer is blocked',
        (tester) async {
      final stored = List<Question>.from(mockQuestions);
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(stored),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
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

    testWidgets('batch text import reports failed saves instead of pure success',
        (tester) async {
      final stored = <Question>[];
      final repo = _FakeQuestionRepo(stored)..createShouldFail = true;
      await tester.pumpWidget(_buildWidget(
        questionRepo: repo,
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
    });

    testWidgets('CSV import reports failed saves instead of pure success',
        (tester) async {
      await tester.runAsync(() async {
        final tempDir = Directory.systemTemp.createTempSync('csv_import_fail_save');
        addTearDown(() => tempDir.deleteSync(recursive: true));
        final csvFile = File('${tempDir.path}/questions.csv');
        await csvFile.writeAsString(
          'id,text,type,difficulty,subjectId,topicId,sourceIds,options,'
          'correctAnswer,explanation,model,createdAt,updatedAt\n'
          'q9,What is 2+2?,0,1,sub1,t1,,,4,,,2024-01-01T00:00:00,'
          '2024-01-01T00:00:00\n',
        );

        const pickerChannel =
            MethodChannel('miguelruivo.flutter.plugins.filepicker');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pickerChannel, (call) async => [
                  {
                    'path': csvFile.path,
                    'name': 'questions.csv',
                    'size': csvFile.lengthSync(),
                  },
                ]);
        addTearDown(() => TestDefaultBinaryMessengerBinding.instance
            .defaultBinaryMessenger
            .setMockMethodCallHandler(pickerChannel, null));

        final stored = <Question>[];
        final repo = _FakeQuestionRepo(stored)..createShouldFail = true;
        await tester.pumpWidget(_buildWidget(
          questionRepo: repo,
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
        await tester.tap(find.text('Import Backup (CSV)'));
        await tester.pumpAndSettle();

        final feedbackText =
            AppLocalizationsEn().questionsSavedFailedCount(0, 1);
        for (var i = 0;
            i < 100 && find.text(feedbackText).evaluate().isEmpty;
            i++) {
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
        const pickerChannel =
            MethodChannel('miguelruivo.flutter.plugins.filepicker');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(pickerChannel, (call) async => [
                  {
                    'path': '/tmp/opencode/no-such-questions.csv',
                    'name': 'questions.csv',
                    'size': 0,
                  },
                ]);
        addTearDown(() => TestDefaultBinaryMessengerBinding.instance
            .defaultBinaryMessenger
            .setMockMethodCallHandler(pickerChannel, null));

        await tester.pumpWidget(_buildWidget(
          questionRepo: _FakeQuestionRepo(<Question>[]),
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
        await tester.tap(find.text('Import Backup (CSV)'));
        await tester.pumpAndSettle();

        for (var i = 0;
            i < 100 &&
                find.textContaining('File_not_found').evaluate().isEmpty;
            i++) {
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

    testWidgets('legacy AI question (no model) is AI-generated, not Manual',
        (tester) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo([pendingAiQuestion()]),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('AI-generated'), findsOneWidget);
      expect(find.text('Manual'), findsNothing);
      expect(find.text('Needs review'), findsOneWidget);
    });

    testWidgets('approved manual question is trusted and not flagged',
        (tester) async {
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
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo([manual]),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Manual'), findsOneWidget);
      expect(find.text('Needs review'), findsNothing);
    });

    testWidgets('approving a pending AI question persists and clears the flag',
        (tester) async {
      final repo = _FakeQuestionRepo([pendingAiQuestion()]);
      await tester.pumpWidget(_buildWidget(
        questionRepo: repo,
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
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
    });

    testWidgets('AI-generated filter includes legacy pending questions',
        (tester) async {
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
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo([pendingAiQuestion(), manual]),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();

      // The last "All types" chip is the AI/Manual provenance filter.
      await tester.tap(find.text('All types').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('AI-generated').last);
      await tester.pumpAndSettle();

      expect(find.text('AI generated question'), findsOneWidget);
      expect(find.text('Student wrote this'), findsNothing);
    });
  });

  group('QuestionBankScreen - edit/create dialog regressions (#872,#1003,#1004,#1005)', () {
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
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(stored),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> tapSave(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
    }

    testWidgets('clearing explanation persists as cleared (#872)', (tester) async {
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

    testWidgets('editing other fields preserves an untouched explanation (#872)',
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
      await tester.enterText(_dialogField('Question text'), 'Formula for water (edited)?');
      await tester.pump();

      await tapSave(tester);

      expect(stored.single.text, 'Formula for water (edited)?');
      expect(stored.single.explanation, 'Keep me');
    });

    testWidgets('multi-choice correct options are preloaded and survive save (#1003)',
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
      expect(checkboxes, [false, true, false, true]);

      await tapSave(tester);

      expect(stored.single.options, ['Alpha', 'Beta', 'Gamma', 'Delta']);
      // #2765: canonical comma-joined key, nothing in acceptableAnswers.
      expect(stored.single.markscheme?.correctAnswer, 'Beta,Delta');
      expect(stored.single.markscheme?.acceptableAnswers, isEmpty);
    });

    testWidgets('removing an option shifts multi-choice correct set (#1003)',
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
      // #2765: canonical comma-joined key, nothing in acceptableAnswers.
      expect(stored.single.markscheme?.correctAnswer, 'Beta,Delta');
      expect(stored.single.markscheme?.acceptableAnswers, isEmpty);
    });

    testWidgets('clearing an option before the correct one keeps the correct answer (#1004)',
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
    });

    Future<void> fillCreateDialog(WidgetTester tester, String text) async {
      // Tall viewport so the radio row is hittable in the scrollable
      // dialog at the default 800x600 test surface.
      tester.view.physicalSize = const Size(1200, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpAndSettle();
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
      // #2766: single-choice needs a selected correct option to save.
      final radio = find.byType(Radio<int?>).first;
      await tester.ensureVisible(radio);
      await tester.pumpAndSettle();
      await tester.tap(radio);
      await tester.pump();
    }

    testWidgets('save-and-add-another unchecked closes the create dialog (#1005)',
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
    });

    testWidgets('save-and-add-another checked reopens a cleared create dialog (#1005)',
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
      final questionField = tester.widget<TextField>(_dialogField('Question text'));
      expect(questionField.controller!.text, isEmpty);

      await tester.tap(find.text('Cancel').first);
      await tester.pumpAndSettle();
      expect(find.text('Create Question'), findsNothing);
      expect(stored, hasLength(1));
    });
  });

  group('QuestionBankScreen - markscheme preservation & choice key (#2764,#2765,#2766)', () {
    Future<void> pumpBank(WidgetTester tester, List<Question> stored) async {
      await tester.pumpWidget(_buildWidget(
        questionRepo: _FakeQuestionRepo(stored),
        subjectRepo: _FakeSubjectRepo(subjects),
        topicRepo: _FakeTopicRepo(topics),
        sourceRepo: _FakeSourceRepo([]),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> tapSave(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
    }

    Future<void> enterOption(WidgetTester tester, int n, String text) async {
      final field = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Add Option $n',
      );
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      await tester.enterText(field, text);
      await tester.pump();
    }

    testWidgets('editing only text of stepByStep keeps steps, points, explanation, questionId (#2764)',
        (tester) async {
      final stored = [
        Question(
          id: 'steps-q',
          text: 'Solve step by step',
          type: QuestionType.stepByStep,
          difficulty: 2,
          subjectId: 'sub1',
          topicId: 't1',
          explanation: 'Because each step matters',
          markscheme: Markscheme(
            questionId: 'steps-q',
            correctAnswer: 'x=2',
            explanation: 'Because each step matters',
            markschemePoints: 5,
            steps: [
              MarkSchemeStep(stepNumber: '1', requiredAnswer: '2x=4', points: 2),
              MarkSchemeStep(stepNumber: '2', requiredAnswer: 'x=2', points: 3),
            ],
          ),
          validationStatus: ValidationStatus.approved,
          createdAt: DateTime(2024, 1, 15),
          updatedAt: DateTime(2024, 1, 15),
        ),
      ];
      await pumpBank(tester, stored);

      await tester.tap(find.text('Solve step by step'));
      await tester.pumpAndSettle();
      await tester.enterText(
        _dialogField('Question text'),
        'Solve step by step (edited)',
      );
      await tester.pump();

      await tapSave(tester);

      expect(stored.single.text, 'Solve step by step (edited)');
      expect(stored.single.markscheme?.questionId, 'steps-q');
      expect(stored.single.markscheme?.correctAnswer, 'x=2');
      expect(stored.single.markscheme?.explanation, 'Because each step matters');
      expect(stored.single.markscheme?.markschemePoints, 5);
      expect(
        stored.single.markscheme?.steps.map((s) => s.requiredAnswer),
        ['2x=4', 'x=2'],
      );
      expect(
        stored.single.markscheme?.steps.map((s) => s.points),
        [2, 3],
      );
    });

    testWidgets('editing typed question keeps markscheme explanation when untouched (#2764)',
        (tester) async {
      final stored = [
        Question(
          id: 'typed-q',
          text: 'Formula for water?',
          type: QuestionType.typedAnswer,
          difficulty: 1,
          subjectId: 'sub1',
          topicId: 't1',
          // No question-level explanation: only the markscheme has one.
          markscheme: Markscheme(
            questionId: 'typed-q',
            correctAnswer: 'H2O',
            explanation: 'Keep this explanation',
            markschemePoints: 2,
          ),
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

      expect(stored.single.markscheme?.explanation, 'Keep this explanation');
      expect(stored.single.markscheme?.markschemePoints, 2);
      expect(stored.single.markscheme?.questionId, 'typed-q');
    });

    testWidgets('emptying explanation field clears markscheme explanation (#2764)',
        (tester) async {
      final stored = [
        Question(
          id: 'typed-q2',
          text: 'Formula for water?',
          type: QuestionType.typedAnswer,
          difficulty: 1,
          subjectId: 'sub1',
          topicId: 't1',
          explanation: 'Old explanation',
          markscheme: Markscheme(
            questionId: 'typed-q2',
            correctAnswer: 'H2O',
            explanation: 'Old explanation',
          ),
          validationStatus: ValidationStatus.approved,
          createdAt: DateTime(2024, 1, 15),
          updatedAt: DateTime(2024, 1, 15),
        ),
      ];
      await pumpBank(tester, stored);

      await tester.tap(find.text('Formula for water?'));
      await tester.pumpAndSettle();
      final explanationField = _dialogField('Explanation');
      await tester.ensureVisible(explanationField);
      await tester.pumpAndSettle();
      await tester.enterText(explanationField, '');
      await tester.pump();

      await tapSave(tester);

      expect(stored.single.markscheme?.correctAnswer, 'H2O');
      expect(stored.single.markscheme?.explanation, isNull);
      expect(stored.single.explanation, isNull);
    });

    testWidgets('created multi-choice A+C validates A+C and rejects A alone (#2765)',
        (tester) async {
      final stored = <Question>[];
      await pumpBank(tester, stored);

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.enterText(_dialogField('Question text'), 'Pick A and C');
      await tester.pump();
      await _chooseDialogDropdown(tester, 2, 'Multiple Select');

      await enterOption(tester, 1, 'A');
      await enterOption(tester, 2, 'C');
      // Select both options as correct.
      for (final checkbox in find.byType(Checkbox).evaluate()) {
        await tester.tap(find.byWidget(checkbox.widget));
        await tester.pump();
      }

      await tapSave(tester);

      expect(stored, hasLength(1));
      final markscheme = stored.single.markscheme;
      expect(markscheme?.correctAnswer, 'A,C');
      expect(markscheme?.acceptableAnswers, isEmpty);
      expect(markscheme?.questionId, stored.single.id);

      final service =
          AnswerValidationService(messages: ValidationMessages.english);
      expect(
        service
            .validateWithMarkscheme('A,C', QuestionType.multiChoice, markscheme)
            .isCorrect,
        isTrue,
      );
      // Practice cards join submitted answers with '||'.
      expect(
        service
            .validateWithMarkscheme('A||C', QuestionType.multiChoice, markscheme)
            .isCorrect,
        isTrue,
      );
      expect(
        service
            .validateWithMarkscheme('A', QuestionType.multiChoice, markscheme)
            .isCorrect,
        isFalse,
      );
    });

    testWidgets('create single-choice without selected option is blocked (#2766)',
        (tester) async {
      final stored = <Question>[];
      await pumpBank(tester, stored);

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      await tester.enterText(_dialogField('Question text'), 'No key picked');
      await tester.pump();
      await enterOption(tester, 1, 'Option 1 text');
      await enterOption(tester, 2, 'Option 2 text');

      await tapSave(tester);

      expect(find.text('Create Question'), findsOneWidget);
      final errorText = find.text('Enter the correct answer');
      expect(errorText, findsOneWidget);
      await tester.ensureVisible(errorText.first);
      await tester.pumpAndSettle();
      expect(stored, isEmpty);
    });

    testWidgets('editing multi-choice and unchecking every option blocks save and keeps key (#2766)',
        (tester) async {
      final stored = [
        Question(
          id: 'multi-q',
          text: 'Pick the primes',
          type: QuestionType.multiChoice,
          difficulty: 2,
          subjectId: 'sub1',
          topicId: 't1',
          options: const ['Alpha', 'Beta', 'Gamma', 'Delta'],
          // Canonical comma-joined key (#2765) must preload both options.
          markscheme: Markscheme(
            questionId: 'multi-q',
            correctAnswer: 'Beta,Delta',
          ),
          validationStatus: ValidationStatus.approved,
          createdAt: DateTime(2024, 1, 15),
          updatedAt: DateTime(2024, 1, 15),
        ),
      ];
      await pumpBank(tester, stored);

      await tester.tap(find.text('Pick the primes'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<Checkbox>(find.byType(Checkbox))
            .map((c) => c.value)
            .toList(),
        [false, true, false, true],
      );

      for (final index in [1, 3]) {
        final checkbox = find.byType(Checkbox).at(index);
        await tester.ensureVisible(checkbox);
        await tester.pumpAndSettle();
        await tester.tap(checkbox);
        await tester.pump();
      }

      await tapSave(tester);

      // Save blocked: dialog stays open and the stored key is untouched.
      expect(find.text('Edit Question'), findsOneWidget);
      expect(stored.single.markscheme?.correctAnswer, 'Beta,Delta');
    });
  });

  group('QuestionBankScreen - locale switch', () {
    testWidgets('error message follows locale switch', (tester) async {
      final questionRepo = _FakeQuestionRepo([]);
      questionRepo.setShouldThrow(true);
      final harnessKey = GlobalKey<LocaleSwitchHarnessState>();
      await tester.pumpWidget(LocaleSwitchHarness(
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
      ));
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
}
