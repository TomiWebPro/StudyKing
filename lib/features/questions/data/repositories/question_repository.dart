import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/repositories/question_lookup.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

class QuestionRepository extends Repository<Question> implements QuestionLookup {
  QuestionRepository() : super(boxName: HiveBoxNames.questions);
  static final Logger _logger = const Logger('QuestionRepository');

  Future<void> init() async {
    await openBox(HiveBoxNames.questions);
  }

  Future<Result<void>> create(Question question) async {
    try {
      final result = await save(question.id, question);
      if (result.isFailure) return Result.failure(result.error);
      return Result.success(null);
    } catch (e) {
      _logger.w('Error creating question', e);
      return Result.failure(e.toString());
    }
  }

  /// Normalized texts with a create in progress anywhere in this isolate.
  ///
  /// Shared across instances on purpose: overlapping imports may hold
  /// different repositories, and the reservation must be visible to all of
  /// them before the first await.
  static final Set<String> _pendingTextCreates = <String>{};

  /// Creates [question] only when no stored question has the same normalized
  /// text.
  ///
  /// Returns `Result.success(true)` when the question was created and
  /// `Result.success(false)` when an equivalent question already exists or is
  /// being created concurrently. The normalized text is reserved before the
  /// first await, so two overlapping imports cannot both pass the check and
  /// persist the same pasted question twice.
  Future<Result<bool>> createIfTextUnique(Question question) async {
    final text = question.text.normalized;
    if (_pendingTextCreates.contains(text)) return Result.success(false);
    _pendingTextCreates.add(text);
    try {
      if (!isOpen) {
        return Result.failure('Question_box_not_open');
      }
      final exists = box.values.any((q) => q.text.normalized == text);
      if (exists) return Result.success(false);
      final saveResult = await save(question.id, question);
      if (saveResult.isFailure) return Result.failure(saveResult.error);
      return Result.success(true);
    } catch (e) {
      _logger.w('Error creating text-unique question', e);
      return Result.failure(e.toString());
    } finally {
      _pendingTextCreates.remove(text);
    }
  }

  /// Marks an AI-generated question as reviewed ([ValidationStatus.approved])
  /// or returns it to the review queue ([ValidationStatus.pending]).
  ///
  /// Vision Next-Term §4.3: generated artefacts stay flagged until a
  /// human/validator approves them. This is the only transition path.
  Future<Result<void>> setValidationStatus(
    String questionId,
    ValidationStatus status,
  ) async {
    try {
      if (!isOpen) {
        return Result.failure('Question_box_not_open');
      }
      final question = box.get(questionId);
      if (question == null) {
        return Result.failure('Question_not_found');
      }
      final updated = question.copyWith(
        validationStatus: status,
        updatedAt: DateTime.now(),
      );
      return await save(questionId, updated);
    } catch (e) {
      _logger.w('Error updating validation status for $questionId', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Question>>> getByTopic(String topicId) async {
    try {
      if (!isOpen) {
        return Result.failure('Question_box_not_open');
      }
      return Result.success(filterBy((q) => q.topicId, topicId));
    } catch (e) {
      _logger.w('Error getting questions by topic', e);
      return Result.failure(
            e.toString());
    }
  }

  Future<Result<List<Question>>> getBySubject(String subjectId) async {
    try {
      if (!isOpen) {
        return Result.failure('Question_bank_not_open');
      }
      return Result.success(filterBy((q) => q.subjectId, subjectId));
    } catch (e) {
      _logger.w('Error getting questions by subject', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Question>>> getBySubjectAndTopic(
    String subjectId,
    String topicId,
  ) async {
    try {
      if (!isOpen) {
        return Result.failure('Question_bank_not_open');
      }
      final bySubject = filterBy((q) => q.subjectId, subjectId);
      return Result.success(
          bySubject.where((q) => q.topicId == topicId).toList());
    } catch (e) {
      _logger.w('Error getting questions by subject and topic', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Question>>> getByType(QuestionType type) async {
    try {
      if (!isOpen) {
        return Result.failure('Question_bank_not_open');
      }
      return Result.success(filterBy((q) => q.type, type));
    } catch (e) {
      _logger.w('Error getting questions by type', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<Question>>> getBySubjectAndType(
    String subjectId,
    QuestionType type,
  ) async {
    try {
      if (!isOpen) {
        return Result.failure('Question_bank_not_open');
      }
      final bySubject = filterBy((q) => q.subjectId, subjectId);
      return Result.success(bySubject.where((q) => q.type == type).toList());
    } catch (e) {
      _logger.w('Error getting questions by subject and type', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<QuestionWithMarkscheme>>> getQuestionsWithMarkschemes(
      String subjectId) async {
    try {
      if (!isOpen) {
        return Result.failure('Question_bank_not_open');
      }
      final questions = box.values.toList();
      final filtered = questions
          .where((q) => q.subjectId == subjectId && q.markscheme != null)
          .toList();

      if (filtered.isEmpty) {
        return Result.failure(
            'No_markscheme_for_subject: $subjectId');
      }

      return Result.success(
        filtered
            .map((q) => QuestionWithMarkscheme(
                  question: q,
                  markscheme: q.markscheme!,
                ))
            .toList(),
      );
    } catch (e) {
      _logger.w('Error getting questions with markscheme', e);
      return Result.failure(e.toString());
    }
  }

  /// Returns every question that shares the given [variantGroupId], including
  /// the base question and all of its variants. Returns an empty list when the
  /// group id is empty or no questions belong to it.
  Future<Result<List<Question>>> getByVariantGroupId(String groupId) async {
    try {
      if (!isOpen) {
        return Result.failure('Question_bank_not_open');
      }
      if (groupId.isEmpty) {
        return Result.success(const []);
      }
      final all = box.values.toList();
      return Result.success(
        all.where((q) => q.variantGroupId == groupId).toList(),
      );
    } catch (e) {
      _logger.w('Error getting questions by variant group', e);
      return Result.failure(e.toString());
    }
  }

  /// Returns the variant family of [questionId]: the question itself plus every
  /// other question that links to it via [Question.variantIds] or shares its
  /// [Question.variantGroupId].
  Future<Result<List<Question>>> getVariantFamily(String questionId) async {
    try {
      if (!isOpen) {
        return Result.failure('Question_bank_not_open');
      }
      final baseResult = await get(questionId);
      final base = baseResult.data;
      if (base == null) {
        return Result.failure('Question_not_found: $questionId');
      }

      final all = box.values.toList();
      final family = all.where((q) {
        if (q.id == questionId) return true;
        if (base.variantGroupId.isNotEmpty &&
            q.variantGroupId == base.variantGroupId) {
          return true;
        }
        return q.variantIds.contains(questionId) ||
            base.variantIds.contains(q.id);
      }).toList();

      return Result.success(family);
    } catch (e) {
      _logger.w('Error getting variant family', e);
      return Result.failure(e.toString());
    }
  }

  /// Cross-links a generated [variantId] to its [baseId] so they form a variant
  /// family. Updates the base question's [Question.variantIds], sets the
  /// variant's [Question.variantGroupId] to [groupId], and adds the base id to
  /// the variant's [Question.variantIds]. Both records are persisted.
  Future<Result<void>> linkVariant({
    required String baseId,
    required String variantId,
    required String groupId,
  }) async {
    try {
      if (!isOpen) {
        return Result.failure('Question_bank_not_open');
      }
      if (baseId == variantId) {
        return Result.failure('Cannot link a question to itself');
      }
      final base = box.get(baseId);
      if (base == null) {
        return Result.failure('Question_not_found: $baseId');
      }
      final variant = box.get(variantId);
      if (variant == null) {
        return Result.failure('Question_not_found: $variantId');
      }

      final updatedBase = base.copyWith(
        variantIds: [...base.variantIds, variantId],
        variantGroupId: groupId,
      );
      final updatedVariant = variant.copyWith(
        variantGroupId: groupId,
        variantIds: [...variant.variantIds, baseId]
          ..removeWhere((id) => id == variantId),
      );

      final baseSave = await save(updatedBase.id, updatedBase);
      if (baseSave.isFailure) return Result.failure(baseSave.error);
      final variantSave = await save(updatedVariant.id, updatedVariant);
      if (variantSave.isFailure) return Result.failure(variantSave.error);

      return Result.success(null);
    } catch (e) {
      _logger.w('Error linking variant', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> updateMarkscheme(
      String questionId, Markscheme markscheme) async {
    try {
      final question = box.get(questionId);
      if (question == null) {
        return Result.failure('Question_not_found: $questionId');
      }
      final updated = question.copyWith(markscheme: markscheme);
      await box.put(questionId, updated);
      return Result.success(null);
    } catch (e) {
      _logger.w('Error updating markscheme', e);
      return Result.failure(e.toString());
    }
  }
}

class QuestionWithMarkscheme {
  final Question question;
  final Markscheme markscheme;

  QuestionWithMarkscheme({required this.question, required this.markscheme});
}
