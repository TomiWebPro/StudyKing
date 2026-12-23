import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/data_failure.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';

/// Box that throws on every operation, like a corrupted Hive box.
class _CorruptQuestionBox implements Box<Question> {
  @override
  bool get isOpen => true;

  @override
  String get name => 'questions';

  @override
  int get length => 0;

  @override
  bool get isNotEmpty => false;

  @override
  bool get isEmpty => true;

  @override
  Iterable<Question> get values => throw Exception('Box values error');

  @override
  Question? get(dynamic key, {Question? defaultValue}) =>
      throw Exception('Box get error');

  @override
  Future<void> put(dynamic key, Question value) async =>
      throw Exception('Box put error');

  @override
  Future<void> delete(dynamic key) async => throw Exception('Box delete error');

  @override
  Future<int> clear() async => throw Exception('Box clear error');

  @override
  bool containsKey(dynamic key) => throw Exception('Box containsKey error');

  @override
  Stream<BoxEvent> watch({dynamic key}) => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Question _question() => Question(
  id: 'q1',
  text: 'Q?',
  type: QuestionType.singleChoice,
  subjectId: 's',
  topicId: 't',
  createdAt: DateTime(2026, 1, 1),
  updatedAt: DateTime(2026, 1, 1),
);

void main() {
  group('QuestionRepository: a failed read is never an empty success', () {
    late QuestionRepository repository;

    setUp(() {
      repository = QuestionRepository()..attachBox(_CorruptQuestionBox());
    });

    Future<void> expectFailure(
      String label,
      Future<Result<dynamic>> Function() operation,
    ) async {
      final result = await operation();
      expect(
        result.isFailure,
        isTrue,
        reason: '$label must fail when the underlying box throws',
      );
      expect(
        result.data,
        isNull,
        reason: '$label must not carry data on failure',
      );
    }

    test('get', () => expectFailure('get', () => repository.get('q1')));

    test('getAll', () => expectFailure('getAll', () => repository.getAll()));

    test(
      'getByTopic',
      () => expectFailure('getByTopic', () => repository.getByTopic('t')),
    );

    test(
      'getBySubject',
      () => expectFailure('getBySubject', () => repository.getBySubject('s')),
    );

    test(
      'getBySubjectAndTopic',
      () => expectFailure(
        'getBySubjectAndTopic',
        () => repository.getBySubjectAndTopic('s', 't'),
      ),
    );

    test(
      'getByType',
      () => expectFailure(
        'getByType',
        () => repository.getByType(QuestionType.singleChoice),
      ),
    );

    test(
      'getBySubjectAndType',
      () => expectFailure(
        'getBySubjectAndType',
        () => repository.getBySubjectAndType('s', QuestionType.singleChoice),
      ),
    );

    test(
      'getQuestionsWithMarkschemes',
      () => expectFailure(
        'getQuestionsWithMarkschemes',
        () => repository.getQuestionsWithMarkschemes('s'),
      ),
    );

    test(
      'getByVariantGroupId',
      () => expectFailure(
        'getByVariantGroupId',
        () => repository.getByVariantGroupId('g'),
      ),
    );

    test('getVariantFamily', () async {
      final result = await repository.getVariantFamily('q1');

      expect(result.isFailure, isTrue);
      expect(result.data, isNull);
      expect(
        result.failure?.code,
        DataFailureCode.storageGet,
        reason: 'the failed read must stay a storage failure',
      );
      expect(
        result.failure?.technicalDetail,
        contains('Box get error'),
        reason: 'the original read error must be propagated',
      );
      expect(
        result.failure?.technicalDetail,
        isNot(contains('Question_not_found')),
      );
    });

    test(
      'create',
      () => expectFailure('create', () => repository.create(_question())),
    );

    test(
      'setValidationStatus',
      () => expectFailure(
        'setValidationStatus',
        () => repository.setValidationStatus('q1', ValidationStatus.approved),
      ),
    );

    test(
      'linkVariant',
      () => expectFailure(
        'linkVariant',
        () => repository.linkVariant(baseId: 'a', variantId: 'b', groupId: 'g'),
      ),
    );

    test(
      'updateMarkscheme',
      () => expectFailure(
        'updateMarkscheme',
        () => repository.updateMarkscheme('q1', Markscheme(correctAnswer: 'A')),
      ),
    );

    test(
      'delete',
      () => expectFailure('delete', () => repository.delete('q1')),
    );
  });
}
