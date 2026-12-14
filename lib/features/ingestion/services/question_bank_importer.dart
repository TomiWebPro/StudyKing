import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/id_generator.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/features/ingestion/services/question_bank_csv_parser.dart';
import 'package:studyking/features/ingestion/services/question_bank_gift_parser.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';

/// Persists a single validated [Question].
///
/// Dependency inversion (same pattern as core `QuestionLookup`): the importer
/// depends on this callback instead of importing the questions feature's
/// concrete repository; the allowlisted `ContentPipeline` wiring passes
/// `QuestionRepository.create` when it constructs the importer.
typedef QuestionCreator = Future<Result<void>> Function(Question question);

/// Imports structured question banks (CSV / GIFT) into validated [Question]
/// models linked to their [sourceId] and topic.
///
/// Bank files used to fall through to `file_read` / `externalResource`
/// handling; this importer is the structured path wired into
/// [DocumentExtractor] (bank `extractionMethod`s) and [ContentPipeline]
/// (bank routing). Imported questions are human-authored, not LLM output, so
/// `model` stays `null` and provenance is recorded in `tags`. They still enter
/// the bank as [ValidationStatus.pending] until a human/validator approves
/// them (Vision Next-Term §4.3).
class QuestionBankImporter {
  static final Logger _logger = const Logger('QuestionBankImporter');

  final QuestionCreator _createQuestion;
  final TopicRepository _topicRepository;

  QuestionBankImporter({
    required QuestionCreator createQuestion,
    required TopicRepository topicRepository,
  })  : _createQuestion = createQuestion,
        _topicRepository = topicRepository;

  /// File extensions treated as question banks.
  static bool isBankFileName(String fileName) {
    final ext = fileName.split('.').last.normalized;
    return ext == 'csv' || ext == 'gift';
  }

  /// `'csv'` / `'gift'` for bank file names, else `null`.
  static String? formatForFileName(String fileName) {
    final ext = fileName.split('.').last.normalized;
    if (ext == 'csv') return 'csv';
    if (ext == 'gift') return 'gift';
    return null;
  }

  /// Sniffs inline content: `'csv'` / `'gift'` / `null`.
  static String? formatForContent(String content) {
    try {
      if (QuestionBankCsvParser.looksLikeCsvBank(content)) return 'csv';
      if (QuestionBankGiftParser.looksLikeGiftBank(content)) return 'gift';
    } catch (e) {
      _logger.w('Bank format sniff failed', e);
    }
    return null;
  }

  /// Parses [rawContent] as [format] (`csv` or `gift`), resolves each item's
  /// topic, and persists validated [Question]s linked to [sourceId].
  Future<Result<List<Question>>> importFromContent({
    required String rawContent,
    required String format,
    required String subjectId,
    required String topicId,
    required String sourceId,
  }) async {
    try {
      if (rawContent.trim().isEmpty) {
        return Result.failure('Question bank is empty');
      }
      if (sourceId.isEmpty) {
        return Result.failure('Question bank missing sourceId');
      }
      final normalizedFormat = format.normalized;
      if (normalizedFormat != 'csv' && normalizedFormat != 'gift') {
        _logger.w('Unsupported bank format: $format');
        return Result.failure('Unsupported bank format: $format');
      }

      final draftsResult = normalizedFormat == 'csv'
          ? QuestionBankCsvParser.parse(rawContent).map(
              (list) => list
                  .map((c) => _BankDraft(
                        text: c.text,
                        type: c.type,
                        options: c.options,
                        correctAnswer: c.correctAnswer,
                        acceptableAnswers: c.acceptableAnswers,
                        explanation: c.explanation,
                        topic: c.topic,
                        difficulty: c.difficulty,
                        title: '',
                      ))
                  .toList())
          : QuestionBankGiftParser.parse(rawContent).map(
              (list) => list
                  .map((g) => _BankDraft(
                        text: g.text,
                        type: g.type,
                        options: g.options,
                        correctAnswer: g.correctAnswer,
                        acceptableAnswers: g.acceptableAnswers,
                        explanation: g.explanation,
                        topic: '',
                        difficulty: 1,
                        title: g.title,
                      ))
                  .toList());
      if (draftsResult.isFailure) return Result.failure(draftsResult.error);
      final drafts = draftsResult.data as List<_BankDraft>;
      if (drafts.isEmpty) {
        return Result.failure('Question bank has no questions');
      }

      final questions = <Question>[];
      final resolvedTopicCache = <String, String>{};
      for (final draft in drafts) {
        final cacheKey = draft.topic.normalized;
        String resolvedTopic;
        if (resolvedTopicCache.containsKey(cacheKey) && draft.topic.isNotEmpty) {
          resolvedTopic = resolvedTopicCache[cacheKey]!;
        } else {
          resolvedTopic = await _resolveTopic(
            requestedTopicId: topicId,
            draftTopic: draft.topic,
            subjectId: subjectId,
          );
          if (draft.topic.isNotEmpty) resolvedTopicCache[cacheKey] = resolvedTopic;
        }
        final now = DateTime.now();
        final qId = IdGenerator.generate('q');
        final tags = <String>['bank_import', 'format:$normalizedFormat'];
        if (draft.title.isNotEmpty) tags.add('bank_title:${draft.title}');
        if (draft.topic.isNotEmpty) tags.add('bank_topic:${draft.topic}');
        questions.add(Question(
          id: qId,
          text: draft.text,
          type: draft.type,
          difficulty: draft.difficulty,
          subjectId: subjectId,
          topicId: resolvedTopic,
          sourceIds: [sourceId],
          options: draft.options,
          model: null,
          tags: tags,
          explanation: draft.explanation.isEmpty ? null : draft.explanation,
          markscheme: Markscheme(
            questionId: qId,
            correctAnswer: draft.correctAnswer,
            acceptableAnswers: draft.acceptableAnswers,
            explanation: draft.explanation.isEmpty ? null : draft.explanation,
          ),
          createdAt: now,
          updatedAt: now,
          validationStatus: ValidationStatus.pending,
        ));
      }

      for (final q in questions) {
        final created = await _createQuestion(q);
        if (created.isFailure) {
          _logger.w('Failed to persist bank question ${q.id}', created.error);
          return Result.failure(created.error);
        }
      }
      return Result.success(questions);
    } catch (e) {
      _logger.w('Bank import failed', e);
      return Result.failure('Bank import failed: $e');
    }
  }

  Future<String> _resolveTopic({
    required String requestedTopicId,
    required String draftTopic,
    required String subjectId,
  }) async {
    if (requestedTopicId.isNotEmpty) return requestedTopicId;
    if (draftTopic.isEmpty) return '';
    try {
      final allResult = await _topicRepository.getAll();
      final topics = allResult.data ?? [];
      final match = topics
          .where((t) => t.title.normalized == draftTopic.normalized)
          .firstOrNull;
      if (match != null) return match.id;
      if (subjectId.isNotEmpty) {
        final created = Topic(
          id: IdGenerator.generate('topic'),
          subjectId: subjectId,
          title: draftTopic,
          description: 'Auto-created from question-bank import',
          syllabusText: '',
        );
        final createResult = await _topicRepository.create(created);
        if (createResult.isFailure) {
          _logger.w('Failed to auto-create bank topic "$draftTopic"', createResult.error);
          return '';
        }
        return created.id;
      }
    } catch (e) {
      _logger.w('Failed to resolve bank topic "$draftTopic"', e);
    }
    return '';
  }
}

class _BankDraft {
  final String text;
  final QuestionType type;
  final List<String> options;
  final String correctAnswer;
  final List<String> acceptableAnswers;
  final String explanation;
  final String topic;
  final int difficulty;
  final String title;

  const _BankDraft({
    required this.text,
    required this.type,
    this.options = const [],
    this.correctAnswer = '',
    this.acceptableAnswers = const [],
    this.explanation = '',
    this.topic = '',
    this.difficulty = 1,
    this.title = '',
  });
}
