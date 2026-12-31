import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/repositories/question_lookup.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/serialized_write_queue.dart';
import 'package:studyking/core/utils/string_extensions.dart';

class QuestionRepository extends Repository<Question>
    implements QuestionLookup {
  QuestionRepository() : super(boxName: HiveBoxNames.questions);
  static final Logger _logger = const Logger('QuestionRepository');

  /// One queue shared by every repository instance: the Hive box is global,
  /// so per-instance queues would still race across app entry points
  /// (screen, mentor tools, planner services) (#2892).
  static final SerializedWriteQueue _variantWrites = SerializedWriteQueue();

  Future<Result<void>> init() async {
    return openBox(HiveBoxNames.questions);
  }

  /// Every write goes through here, so a verification can never outlive the
  /// content it attested to: when a write changes the question or its answer
  /// key without also updating [Question.answerVerification]/
  /// [Question.verificationSource], the stale verification is reset (#3309).
  /// An explicit verification update in the same write (e.g. a human
  /// approving the key) is kept as given.
  @override
  Future<Result<void>> put(String key, Question item) async {
    var toStore = item;
    try {
      if (isOpen) {
        final stored = box.get(key);
        if (stored != null &&
            !_verificationChanged(stored, item) &&
            _gradingContentChanged(stored, item)) {
          _logger.i(
            'Invalidating answer verification for $key: question content changed',
          );
          toStore = item.copyWith(
            answerVerification: AnswerVerification.unverified,
            verificationSource: VerificationSource.none,
          );
        }
      }
    } catch (e) {
      _logger.w('Failed to compare stored question $key before write', e);
    }
    return super.put(key, toStore);
  }

  static bool _verificationChanged(Question stored, Question incoming) =>
      stored.answerVerification != incoming.answerVerification ||
      stored.verificationSource != incoming.verificationSource;

  /// Whether [incoming] grades answers differently from [stored]: the text
  /// the student answers, the question type, the options, the accepted answer
  /// types or the answer key itself.
  static bool _gradingContentChanged(Question stored, Question incoming) {
    if (stored.text != incoming.text) return true;
    if (stored.type != incoming.type) return true;
    if (stored.allowedAnswerTypes != incoming.allowedAnswerTypes) return true;
    if (!_sameIds(stored.options, incoming.options)) return true;
    final a = stored.markscheme;
    final b = incoming.markscheme;
    if (a == null || b == null) return a != b;
    if (a.correctAnswer != b.correctAnswer) return true;
    if (!_sameIds(a.acceptableAnswers, b.acceptableAnswers)) return true;
    if (a.markschemePoints != b.markschemePoints) return true;
    if (a.steps.length != b.steps.length) return true;
    for (var i = 0; i < a.steps.length; i++) {
      final sa = a.steps[i];
      final sb = b.steps[i];
      if (sa.stepNumber != sb.stepNumber ||
          sa.requiredAnswer != sb.requiredAnswer ||
          sa.points != sb.points ||
          sa.description != sb.description) {
        return true;
      }
    }
    return false;
  }

  Future<Result<void>> create(Question question) async {
    try {
      final result = await save(question.id, question);
      if (result.isFailure) return Result.propagate(result);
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
  ///
  /// [answerVerification]/[verificationSource] update the answer-key
  /// verification state in the same write (#3309), so a status and its
  /// verification can never disagree. Omitted values keep the stored ones.
  Future<Result<void>> setValidationStatus(
    String questionId,
    ValidationStatus status, {
    AnswerVerification? answerVerification,
    VerificationSource? verificationSource,
  }) async {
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
        answerVerification: answerVerification,
        verificationSource: verificationSource,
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
      return Result.failure(e.toString());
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
        bySubject.where((q) => q.topicId == topicId).toList(),
      );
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
    String subjectId,
  ) async {
    try {
      if (!isOpen) {
        return Result.failure('Question_bank_not_open');
      }
      final questions = box.values.toList();
      final pairs = <QuestionWithMarkscheme>[];
      for (final q in questions) {
        if (q.subjectId != subjectId) {
          continue;
        }
        final markscheme = q.markscheme;
        if (markscheme == null) {
          continue;
        }
        pairs.add(
          QuestionWithMarkscheme(question: q, markscheme: markscheme),
        );
      }

      if (pairs.isEmpty) {
        return Result.failure('No_markscheme_for_subject: $subjectId');
      }

      return Result.success(pairs);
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
  ///
  /// A failed read propagates its original error; `Question_not_found` is only
  /// reported when the read succeeded and the question genuinely does not
  /// exist.
  Future<Result<List<Question>>> getVariantFamily(String questionId) async {
    try {
      if (!isOpen) {
        return Result.failure('Question_bank_not_open');
      }
      final baseResult = await get(questionId);
      if (baseResult.isFailure) {
        _logger.w(
          'getVariantFamily failed to read question $questionId',
          baseResult.error,
        );
        return Result.propagate(baseResult);
      }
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
        final linkedByIds = q.variantIds.contains(questionId) ||
            base.variantIds.contains(q.id);
        if (!linkedByIds) return false;
        // A stale id link must not pull a question from another group into
        // this family (#1230): once both sides declare a group, they must
        // agree. Questions without a group keep working via the id links.
        return base.variantGroupId.isEmpty ||
            q.variantGroupId.isEmpty ||
            q.variantGroupId == base.variantGroupId;
      }).toList();

      return Result.success(family);
    } catch (e) {
      _logger.w('Error getting variant family', e);
      return Result.failure(e.toString());
    }
  }

  /// Atomically unions [variantIds] into [sourceId]'s
  /// [Question.variantIds] and assigns [groupId] when the source has none yet.
  ///
  /// This is the single owner of variant links: the read, the union and the
  /// write happen inside one serialized critical section, so two concurrent
  /// generations can never overwrite each other from a stale snapshot. Returns
  /// the updated source question (unchanged when there was nothing to add).
  /// Writes the spaced-repetition schedule onto the stored row, in the same
  /// queue as variant linking so neither write drops the other's (#4186).
  Future<Result<void>> updateSchedule(
    String questionId, {
    required DateTime nextReview,
    required String srDataJson,
  }) {
    return _variantWrites.run(questionId, () async {
      final current = await get(questionId);
      if (current.isFailure) return Result.failure(current.error);
      final question = current.data;
      if (question == null) {
        return Result.failure('Question_not_found: $questionId');
      }
      return save(
        questionId,
        question.copyWith(nextReview: nextReview, srDataJson: srDataJson),
      );
    });
  }

  Future<Result<Question>> addVariantLinks(
    String sourceId, {
    required List<String> variantIds,
    String? groupId,
  }) {
    return _variantWrites.run(sourceId, () async {
      try {
        if (!isOpen) {
          return Result<Question>.failure('Question_bank_not_open');
        }
        final source = box.get(sourceId);
        if (source == null) {
          return Result<Question>.failure('Question_not_found: $sourceId');
        }

        final merged = <String>[...source.variantIds];
        for (final id in variantIds) {
          if (id != sourceId && !merged.contains(id)) merged.add(id);
        }
        final effectiveGroup = source.variantGroupId.isNotEmpty
            ? source.variantGroupId
            : (groupId ?? '');

        if (_sameIds(merged, source.variantIds) &&
            effectiveGroup == source.variantGroupId) {
          return Result<Question>.success(source);
        }

        final updated = source.copyWith(
          variantIds: merged,
          variantGroupId: effectiveGroup,
        );
        final saveResult = await save(sourceId, updated);
        if (saveResult.isFailure) {
          return Result<Question>.failure(saveResult.error);
        }
        return Result<Question>.success(updated);
      } catch (e) {
        _logger.w('Error adding variant links to $sourceId', e);
        return Result<Question>.failure(e.toString());
      }
    });
  }

  /// Cross-links a generated [variantId] to its [baseId] so they form a variant
  /// family. Updates the base question's [Question.variantIds], sets the
  /// variant's [Question.variantGroupId] to [groupId], and adds the base id to
  /// the variant's [Question.variantIds]. Both records are persisted inside
  /// one serialized critical section and their id lists are unioned, never
  /// duplicated.
  ///
  /// Idempotent and self-healing (#1230): linking the same pair twice keeps
  /// exactly one id on each side, and re-linking a variant that already
  /// belongs to another family first detaches it from the previous base(s).
  /// Fails when the base already heads a different group.
  Future<Result<void>> linkVariant({
    required String baseId,
    required String variantId,
    required String groupId,
  }) {
    return _variantWrites.run(baseId, () async {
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
        if (base.variantGroupId.isNotEmpty &&
            base.variantGroupId != groupId) {
          return Result.failure(
            'Question_already_in_group: $baseId belongs to '
            '${base.variantGroupId}',
          );
        }

        // Detach the variant from its previous family before re-linking: the
        // old base(s) must not keep a stale id in variantIds, and the variant
        // must not keep pointing at members of the old group (#1230).
        final previousGroupId = variant.variantGroupId;
        final previousMemberIds = <String>{};
        for (final other in box.values.toList()) {
          if (other.id == baseId || other.id == variantId) continue;
          final wasLinked = other.variantIds.contains(variantId) ||
              (previousGroupId.isNotEmpty &&
                  other.variantGroupId == previousGroupId);
          if (!wasLinked) continue;
          previousMemberIds.add(other.id);
          if (!other.variantIds.contains(variantId)) continue;
          final detached = other.copyWith(
            variantIds:
                other.variantIds.where((id) => id != variantId).toList(),
            updatedAt: DateTime.now(),
          );
          final detachedSave = await save(other.id, detached);
          if (detachedSave.isFailure) {
            return Result.failure(detachedSave.error);
          }
        }

        final updatedBase = base.copyWith(
          variantIds: _unionIds(base.variantIds, [variantId], exclude: baseId),
          variantGroupId: groupId,
          updatedAt: DateTime.now(),
        );
        final updatedVariant = variant.copyWith(
          variantGroupId: groupId,
          variantIds: (_unionIds(variant.variantIds, [baseId],
                  exclude: variantId)
                ..removeWhere((id) => previousMemberIds.contains(id)))
              .toList(),
          updatedAt: DateTime.now(),
        );

        // Persist the variant first so a variant write failure leaves the base
        // record untouched. If the base write then fails, roll the variant back
        // to its previous snapshot so neither half of the link survives alone.
        final variantSave = await save(updatedVariant.id, updatedVariant);
        if (variantSave.isFailure) return Result.failure(variantSave.error);
        final baseSave = await save(updatedBase.id, updatedBase);
        if (baseSave.isFailure) {
          final rollback = await save(variant.id, variant);
          if (rollback.isFailure) {
            _logger.w(
              'Failed to roll back variant ${variant.id} after base link failure',
              rollback.error,
            );
          }
          return Result.failure(baseSave.error);
        }

        return Result.success(null);
      } catch (e) {
        _logger.w('Error linking variant', e);
        return Result.failure(e.toString());
      }
    });
  }

  /// Appends [ids] to [existing], skipping duplicates and [exclude].
  static List<String> _unionIds(
    List<String> existing,
    List<String> ids, {
    String? exclude,
  }) {
    final merged = <String>[...existing];
    for (final id in ids) {
      if (id != exclude && !merged.contains(id)) merged.add(id);
    }
    return merged;
  }

  /// Content comparison for variant id lists. `List ==` checks identity, so
  /// it would always report a change and force a redundant write.
  static bool _sameIds(List<String> a, List<String> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<Result<void>> updateMarkscheme(
    String questionId,
    Markscheme markscheme,
  ) async {
    try {
      final question = box.get(questionId);
      if (question == null) {
        return Result.failure('Question_not_found: $questionId');
      }
      final updated = question.copyWith(
        markscheme: markscheme,
        updatedAt: DateTime.now(),
      );
      // put() invalidates the old verification: it attested to the replaced
      // key, not this one (#3309).
      return await put(questionId, updated);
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
