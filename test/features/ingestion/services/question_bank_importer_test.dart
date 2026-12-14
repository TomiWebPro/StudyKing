import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/ingestion/services/content_pipeline.dart';
import 'package:studyking/features/ingestion/services/question_bank_importer.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';

class FakeQuestionRepository extends QuestionRepository {
  final List<Question> created = [];
  bool failCreate = false;

  FakeQuestionRepository() : super();

  @override
  Future<Result<void>> create(Question question) async {
    if (failCreate) return Result.failure('simulated question create failure');
    created.add(question);
    return Result.success(null);
  }

  @override
  Future<Result<void>> delete(String key) async => Result.success(null);
}

class FakeTopicRepository extends TopicRepository {
  final List<Topic> topics;
  final List<Topic> createdTopics = [];
  bool failCreate = false;

  FakeTopicRepository([this.topics = const []]) : super();

  @override
  Future<Result<List<Topic>>> getAll() async => Result.success(topics);

  @override
  Future<Result<void>> create(Topic topic) async {
    if (failCreate) return Result.failure('simulated topic create failure');
    createdTopics.add(topic);
    return Result.success(null);
  }
}

/// TopicRepository whose lookups throw, to exercise the importer's
/// resolve-topic failure guard.
class ThrowingGetAllTopicRepository extends FakeTopicRepository {
  @override
  Future<Result<List<Topic>>> getAll() async =>
      throw StateError('simulated topic lookup failure');
}

QuestionBankImporter buildImporter({
  FakeQuestionRepository? questionRepo,
  FakeTopicRepository? topicRepo,
}) {
  final repo = questionRepo ?? FakeQuestionRepository();
  return QuestionBankImporter(
    createQuestion: repo.create,
    topicRepository: topicRepo ?? FakeTopicRepository(),
  );
}

const _csvBank = 'text,type,options,correctAnswer,explanation,topic,difficulty\n'
    '"What is 2+2?",singleChoice,"3|4|5",4,"2+2 equals 4.",Algebra,1\n'
    '"Select primes",multiChoice,"2|3|4|5","2|3|5","Primes explained.",Algebra,2';

const _giftBank = '::Capitals:: The capital of France is { ~London =Paris ~Berlin # Paris is correct. }\n'
    '\n'
    '::Sky:: The sky is blue. {T # True, by daylight.}';

void main() {
  group('QuestionBankImporter.importFromContent CSV', () {
    test('persists validated Questions linked to source and topic', () async {
      final questionRepo = FakeQuestionRepository();
      final topicRepo = FakeTopicRepository([
        Topic(id: 'topic-algebra', subjectId: 'subj-1', title: 'Algebra', description: '', syllabusText: ''),
      ]);
      final importer = buildImporter(questionRepo: questionRepo, topicRepo: topicRepo);

      final result = await importer.importFromContent(
        rawContent: _csvBank,
        format: 'csv',
        subjectId: 'subj-1',
        topicId: '',
        sourceId: 'src-1',
      );

      expect(result.isSuccess, isTrue);
      final questions = result.data!;
      expect(questions, hasLength(2));
      expect(questionRepo.created, hasLength(2));
      // Behavioral: every persisted question is linked to the source and subject.
      for (final q in questionRepo.created) {
        expect(q.sourceIds, ['src-1']);
        expect(q.subjectId, 'subj-1');
        expect(q.tags, contains('bank_import'));
        expect(q.tags, contains('format:csv'));
        expect(q.validationStatus, ValidationStatus.pending);
        expect(q.model, isNull);
        expect(q.markscheme, isNotNull);
        expect(q.markscheme!.correctAnswer, isNotEmpty);
      }
      // Draft topics resolve against the repository instead of leaking ''.
      expect(questionRepo.created.every((q) => q.topicId == 'topic-algebra'), isTrue);
    });

    test('auto-creates a missing draft topic under the subject', () async {
      final questionRepo = FakeQuestionRepository();
      final topicRepo = FakeTopicRepository([]);
      final importer = buildImporter(questionRepo: questionRepo, topicRepo: topicRepo);

      final result = await importer.importFromContent(
        rawContent: _csvBank,
        format: 'csv',
        subjectId: 'subj-1',
        topicId: '',
        sourceId: 'src-1',
      );

      expect(result.isSuccess, isTrue);
      // Behavioral: the importer falls back to creating the topic so the
      // questions stay linked instead of carrying an empty topicId.
      expect(topicRepo.createdTopics, hasLength(1));
      expect(topicRepo.createdTopics.single.title, 'Algebra');
      expect(questionRepo.created.first.topicId, topicRepo.createdTopics.single.id);
    });
  });

  group('QuestionBankImporter.importFromContent GIFT', () {
    test('persists GIFT questions with the requested topic and title tags', () async {
      final questionRepo = FakeQuestionRepository();
      final importer = buildImporter(questionRepo: questionRepo);

      final result = await importer.importFromContent(
        rawContent: _giftBank,
        format: 'gift',
        subjectId: 'subj-1',
        topicId: 'topic-1',
        sourceId: 'src-9',
      );

      expect(result.isSuccess, isTrue);
      expect(questionRepo.created, hasLength(2));
      for (final q in questionRepo.created) {
        expect(q.topicId, 'topic-1');
        expect(q.sourceIds, ['src-9']);
        expect(q.tags, contains('format:gift'));
      }
      // Behavioral: GIFT titles survive as provenance tags.
      expect(
        questionRepo.created.any((q) => q.tags.any((t) => t.startsWith('bank_title:'))),
        isTrue,
      );
    });
  });

  group('QuestionBankImporter.importFromContent failure paths', () {
    test('fails on empty content without persisting', () async {
      final questionRepo = FakeQuestionRepository();
      final importer = buildImporter(questionRepo: questionRepo);

      final result = await importer.importFromContent(
        rawContent: '  ',
        format: 'csv',
        subjectId: 's',
        topicId: 't',
        sourceId: 'src-1',
      );

      expect(result.isFailure, isTrue);
      expect(questionRepo.created, isEmpty);
    });

    test('fails on unsupported format', () async {
      final importer = buildImporter();
      final result = await importer.importFromContent(
        rawContent: 'data',
        format: 'qti',
        subjectId: 's',
        topicId: 't',
        sourceId: 'src-1',
      );
      expect(result.isFailure, isTrue);
      expect(result.error, contains('Unsupported bank format'));
    });

    test('propagates parser failures without persisting', () async {
      final questionRepo = FakeQuestionRepository();
      final importer = buildImporter(questionRepo: questionRepo);
      const badCsv = 'text,type,options,correctAnswer,explanation\n"Q?",singleChoice,"a|b",c,"Because."';

      final result = await importer.importFromContent(
        rawContent: badCsv,
        format: 'csv',
        subjectId: 's',
        topicId: 't',
        sourceId: 'src-1',
      );

      expect(result.isFailure, isTrue);
      expect(questionRepo.created, isEmpty);
    });

    test('fails when question persistence fails', () async {
      final questionRepo = FakeQuestionRepository()..failCreate = true;
      final importer = buildImporter(questionRepo: questionRepo);

      final result = await importer.importFromContent(
        rawContent: _csvBank,
        format: 'csv',
        subjectId: 's',
        topicId: 't',
        sourceId: 'src-1',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, 'simulated question create failure');
    });

    test('fails when sourceId is missing', () async {
      final importer = buildImporter();
      final result = await importer.importFromContent(
        rawContent: _csvBank,
        format: 'csv',
        subjectId: 's',
        topicId: 't',
        sourceId: '',
      );
      expect(result.isFailure, isTrue);
      expect(result.error, contains('sourceId'));
    });
  });

  group('QuestionBankImporter bank routing helpers', () {
    test('detects bank file names and inline content', () {
      expect(QuestionBankImporter.isBankFileName('bank.csv'), isTrue);
      expect(QuestionBankImporter.isBankFileName('bank.gift'), isTrue);
      expect(QuestionBankImporter.isBankFileName('notes.pdf'), isFalse);
      expect(QuestionBankImporter.formatForFileName('a.CSV'), 'csv');
      expect(QuestionBankImporter.formatForFileName('a.GIFT'), 'gift');
      expect(QuestionBankImporter.formatForFileName('a.pdf'), isNull);
      expect(QuestionBankImporter.formatForContent(_csvBank), 'csv');
      expect(QuestionBankImporter.formatForContent(_giftBank), 'gift');
      expect(QuestionBankImporter.formatForContent('plain prose'), isNull);
    });

    test('ContentPipeline.bankFormatForRun prefers method, then name, then sniffing', () {
      // Behavioral: bank extraction methods route to the importer instead of
      // falling through to file_read / externalResource handling.
      expect(
        ContentPipeline.bankFormatForRun(
          extractionMethod: 'csv_bank',
          content: 'file:///tmp/a.csv',
          extractedText: 'text',
        ),
        'csv',
      );
      expect(
        ContentPipeline.bankFormatForRun(
          extractionMethod: 'gift_bank',
          content: 'inline',
          extractedText: 'text',
        ),
        'gift',
      );
      expect(
        ContentPipeline.bankFormatForRun(
          extractionMethod: 'file_read',
          content: 'file:///tmp/bank.csv',
          extractedText: 'text',
        ),
        'csv',
      );
      expect(
        ContentPipeline.bankFormatForRun(
          extractionMethod: 'pdf_text_direct',
          content: _giftBank,
          extractedText: _giftBank,
        ),
        'gift',
      );
      expect(
        ContentPipeline.bankFormatForRun(
          extractionMethod: 'pdf_text_direct',
          content: 'plain prose notes',
          extractedText: 'plain prose notes',
        ),
        isNull,
      );
    });
  });

  group('QuestionBankImporter coverage branches', () {
    test('fails with Bank import failed when persisting throws', () async {
      final importer = QuestionBankImporter(
        createQuestion: (_) async => throw StateError('boom'),
        topicRepository: FakeTopicRepository(),
      );

      final result = await importer.importFromContent(
        rawContent: _csvBank,
        format: 'csv',
        subjectId: 'subj-1',
        topicId: 'topic-1',
        sourceId: 'src-1',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Bank import failed'));
    });

    test('keeps questions unlinked when auto-creating the draft topic fails', () async {
      final questionRepo = FakeQuestionRepository();
      final topicRepo = FakeTopicRepository()..failCreate = true;
      final importer =
          buildImporter(questionRepo: questionRepo, topicRepo: topicRepo);

      final result = await importer.importFromContent(
        rawContent: _csvBank,
        format: 'csv',
        subjectId: 'subj-1',
        topicId: '',
        sourceId: 'src-1',
      );

      // Behavioral: the topic-create failure must not lose the questions;
      // they persist with an empty topicId instead of a fabricated link.
      expect(result.isSuccess, isTrue);
      expect(topicRepo.createdTopics, isEmpty);
      expect(
        questionRepo.created.every((q) => q.topicId.isEmpty),
        isTrue,
      );
    });

    test('keeps questions unlinked when topic lookup throws', () async {
      final questionRepo = FakeQuestionRepository();
      final importer = buildImporter(
        questionRepo: questionRepo,
        topicRepo: ThrowingGetAllTopicRepository(),
      );

      final result = await importer.importFromContent(
        rawContent: _csvBank,
        format: 'csv',
        subjectId: 'subj-1',
        topicId: '',
        sourceId: 'src-1',
      );

      expect(result.isSuccess, isTrue);
      expect(
        questionRepo.created.every((q) => q.topicId.isEmpty),
        isTrue,
      );
    });
  });
}
