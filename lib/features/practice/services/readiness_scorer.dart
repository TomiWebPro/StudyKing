import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/in_flight_guard.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/questions/services/variant_mastery_rules.dart';

class ScoredQuestion {
  final Question question;
  final double score;
  final MasteryState? topicMastery;
  final QuestionMasteryState? questionMastery;

  /// Concept-level verdict from [VariantMasteryRules] over the question's
  /// variant family: true once the student has demonstrated understanding
  /// across enough distinct variants of the same concept.
  final bool conceptMastered;

  /// Concept-level mastery in [0, 1] from [VariantMasteryRules] (average of
  /// attempted family members); 0 when no family member was attempted.
  final double conceptMasteryLevel;

  const ScoredQuestion({
    required this.question,
    required this.score,
    this.topicMastery,
    this.questionMastery,
    this.conceptMastered = false,
    this.conceptMasteryLevel = 0.0,
  });
}

/// Per-topic readiness snapshot surfaced to the mentor LLM
/// (Vision Next-Term §3.1 scenario audit). Mirrors the readiness signal
/// [ReadinessScorer] uses internally for difficulty selection so the mentor
/// reasons over the same data the practice-session tool ([CreatePracticeSessionTool])
/// sees when picking question difficulty.
class TopicReadiness {
  final String topicId;
  final String subjectId;
  final double readinessScore;
  final double accuracy;
  final int totalAttempts;

  /// Most-recent per-attempt accuracy (0–1), newest last, used to surface a
  /// short accuracy trend per topic to the mentor.
  final List<double> recentAccuracy;

  const TopicReadiness({
    required this.topicId,
    required this.subjectId,
    required this.readinessScore,
    required this.accuracy,
    required this.totalAttempts,
    this.recentAccuracy = const [],
  });
}

class ReadinessScorer {
  static final Logger _logger = const Logger('ReadinessScorer');
  Map<String, MasteryState> _topicMasteryMap = {};
  Map<String, QuestionMasteryState> _questionMasteryMap = {};

  /// True when mastery maps were injected through the constructor.
  /// Injected maps are authoritative — the mastery service is never
  /// consulted in that case.
  bool _mapsInjected = false;

  final MasteryGraphService? _masteryService;
  final StudentIdService? _studentIdService;
  final AttemptRepository? _attemptRepo;

  static const double urgencyWeight = 0.4;
  static const double readinessInverseWeight = 0.3;
  static const double daysSinceLastAttemptWeight = 0.2;
  static const double confidenceGapWeight = 0.1;

  /// Extra scoring weight applied to a question that belongs to the same variant
  /// family as a concept the student recently answered incorrectly. This nudges
  /// the practice session to re-test the *concept* (via a different surface
  /// form) rather than repeating the exact question the student failed.
  static const double wrongVariantBoost = 0.15;

  /// Score removed from a question whose variant family is already
  /// concept-mastered ([VariantMasteryRules.isConceptMastered]): the
  /// concept has been proven across distinct surface forms, so it needs
  /// less urgent re-testing than an unmastered one.
  static const double conceptMasteredPenalty = 0.2;

  /// Ids of questions the student recently answered incorrectly. When
  /// [AttemptRepository] is wired they are refreshed from the student's
  /// attempts on every load; they can also be supplied directly through the
  /// constructor. The scorer prefers showing a variant of any related concept
  /// so the student re-demonstrates understanding with different values.
  Set<String> _wrongQuestionIds;

  ReadinessScorer({
    Map<String, MasteryState>? topicMasteryMap,
    Map<String, QuestionMasteryState>? questionMasteryMap,
    MasteryGraphService? masteryService,
    StudentIdService? studentIdService,
    AttemptRepository? attemptRepo,
    Set<String>? wrongQuestionIds,
  })  : _masteryService = masteryService,
        _studentIdService = studentIdService,
        _attemptRepo = attemptRepo,
        _wrongQuestionIds = wrongQuestionIds ?? const {} {
    if (topicMasteryMap != null) {
      _topicMasteryMap = topicMasteryMap;
      _mapsInjected = true;
    }
    if (questionMasteryMap != null) {
      _questionMasteryMap = questionMasteryMap;
      _mapsInjected = true;
    }
  }

  /// Single-flight guard for the mastery snapshot read: concurrent callers
  /// share one in-flight load instead of each starting a duplicate read
  /// (architect CONVERGE `single-flight-serialization`).
  final InFlightGuard _loadGuard = InFlightGuard();

  /// Loads the current mastery snapshot (and, when [AttemptRepository] is
  /// wired, the student's wrong-question ids). Called on every
  /// [scoreQuestions] invocation so that mastery updates recorded during the
  /// app run (via MasteryGraphService.recordAttempt) are reflected without
  /// requiring an app restart. Constructor-injected maps skip the mastery read.
  ///
  /// Returns a failure when the snapshot could not be read (student id,
  /// mastery init or either mastery read) so callers can distinguish "no
  /// mastery data" from "could not load". The previously loaded maps are kept
  /// on failure - a later successful reload replaces them.
  Future<Result<void>> _ensureDataLoaded() {
    if (_studentIdService == null) {
      return Future.value(Result<void>.success(null));
    }
    // Injected maps are authoritative for mastery, but a wired
    // [AttemptRepository] may still refresh the wrong-question set.
    if (_mapsInjected && _attemptRepo == null) {
      return Future.value(Result<void>.success(null));
    }
    if (_masteryService == null && _attemptRepo == null) {
      return Future.value(Result<void>.success(null));
    }
    // Concurrent callers share one in-flight load instead of being told
    // "success" while the snapshot is still empty. The guard releases the
    // slot on completion or failure, so a later call retries.
    return _loadGuard.run('readiness-load', _loadMasteryData);
  }

  Future<Result<void>> _loadMasteryData() async {
    final masteryService = _masteryService;
    final studentIdService = _studentIdService!;
    try {
      final studentIdResult = studentIdService.getStudentId();
      final studentId = studentIdResult.data;
      if (studentIdResult.isFailure || studentId == null || studentId.isEmpty) {
        return Result.failure(
          studentIdResult.error ?? 'Student id unavailable',
          errorKind: studentIdResult.errorKind,
        );
      }

      if (masteryService != null) {
        final initResult = await masteryService.init();
        if (initResult.isFailure) {
          return Result.failure(
            initResult.error ?? 'Failed to initialize mastery service',
            errorKind: initResult.errorKind,
          );
        }

        final topicResult = await masteryService.getAllTopicMastery(studentId);
        if (topicResult.isFailure) {
          return Result.failure(
            topicResult.error ?? 'Failed to load topic mastery',
            errorKind: topicResult.errorKind,
          );
        }
        final questionResult =
            await masteryService.getAllQuestionMastery(studentId);
        if (questionResult.isFailure) {
          return Result.failure(
            questionResult.error ?? 'Failed to load question mastery',
            errorKind: questionResult.errorKind,
          );
        }
        // Swap both maps only once the whole snapshot loaded, so a reload
        // that fails halfway still serves one consistent snapshot (#2774).
        if (topicResult.data != null) {
          _topicMasteryMap = {
            for (final state in topicResult.data!) state.topicId: state,
          };
        }
        if (questionResult.data != null) {
          _questionMasteryMap = {
            for (final state in questionResult.data!) state.questionId: state,
          };
        }
      }

      final attemptRepo = _attemptRepo;
      if (attemptRepo != null) {
        final attemptsResult = await attemptRepo.getByStudent(studentId);
        if (attemptsResult.isSuccess && attemptsResult.data != null) {
          _wrongQuestionIds = {
            for (final attempt in attemptsResult.data!)
              if (!attempt.isCorrect) attempt.questionId,
          };
        } else {
          _logger.w(
            'Could not load attempts; keeping the last wrong-question set',
            attemptsResult.error,
          );
        }
      }

      return Result<void>.success(null);
    } catch (e) {
      _logger.w('Error loading mastery data', e);
      return Result.failure(e.toString(),
          errorKind: classifyResultError(e));
    }
  }

  Future<Result<List<ScoredQuestion>>> scoreQuestions(
    List<Question> questions,
  ) async {
    if (questions.isEmpty) return Result.success(const []);
    final loadResult = await _ensureDataLoaded();
    if (loadResult.isFailure) {
      return Result.failure(
        loadResult.error,
        errorKind: loadResult.errorKind,
      );
    }

    final idToQuestion = {for (final q in questions) q.id: q};
    final wrongSet = _wrongQuestionIds;

    final byGroupId = <String, List<Question>>{};
    for (final q in questions) {
      if (q.variantGroupId.isNotEmpty) {
        (byGroupId[q.variantGroupId] ??= []).add(q);
      }
    }

    final scored = questions.map((q) {
      final topicMastery = _topicMasteryMap[q.topicId];
      final questionMastery = _questionMasteryMap[q.id];

      final relatedToWrong =
          wrongSet.isNotEmpty && _isRelatedToWrong(q, idToQuestion, wrongSet);

      // Concept-level mastery over the whole variant family (base +
      // siblings), so a concept proven across distinct surface forms is
      // deprioritized as a unit instead of per-question.
      final familyMasteries = _familyMasteriesFor(q, byGroupId);
      final conceptMastered =
          VariantMasteryRules.isConceptMastered(familyMasteries);
      final conceptLevel =
          VariantMasteryRules.conceptMasteryLevel(familyMasteries);

      final score = _computeScore(
        question: q,
        topicMastery: topicMastery,
        questionMastery: questionMastery,
        relatedToWrong: relatedToWrong,
        conceptMastered: conceptMastered,
      );

      return ScoredQuestion(
        question: q,
        score: score,
        topicMastery: topicMastery,
        questionMastery: questionMastery,
        conceptMastered: conceptMastered,
        conceptMasteryLevel: conceptLevel,
      );
    }).toList();

    // Variant deduplication: a variant family shares a non-empty group id. To
    // avoid showing near-duplicate surface forms in a single session, collapse
    // each family to its highest-scored member (the most urgent variant).
    final deduped = _deduplicateByVariantGroup(scored);

    deduped.sort((a, b) => b.score.compareTo(a.score));
    return Result.success(deduped);
  }

  /// Returns per-topic readiness scores for the current student — the SAME
  /// readiness signal ([MasteryState.readinessScore]) this scorer uses in
  /// [_computeScore] for difficulty selection. Sorted by readiness ascending
  /// so the least-ready (most at-risk) topics surface first.
  ///
  /// Used by [MentorContextBuilder] to inject readiness context into the mentor
  /// system prompt (Vision Next-Term §3.1): the mentor must see the readiness
  /// state that drives practice difficulty rather than only raw weak-topic
  /// accuracy. Each entry also carries [TopicReadiness.recentAccuracy] so the
  /// mentor can observe short accuracy trends per topic.
  Future<Result<List<TopicReadiness>>> topicReadiness() async {
    final loadResult = await _ensureDataLoaded();
    if (loadResult.isFailure) {
      return Result.failure(
        loadResult.error,
        errorKind: loadResult.errorKind,
      );
    }
    final topics = [
      for (final entry in _topicMasteryMap.entries)
        TopicReadiness(
          topicId: entry.key,
          subjectId: entry.value.subjectId,
          readinessScore: entry.value.readinessScore,
          accuracy: entry.value.accuracy,
          totalAttempts: entry.value.totalAttempts,
          recentAccuracy: entry.value.recentAccuracy,
        ),
    ];
    // Least-ready first — the mentor cares most about what the student is
    // not ready for, matching the practice tool's urgency-first ordering.
    topics.sort((a, b) => a.readinessScore.compareTo(b.readinessScore));
    return Result.success(topics);
  }

  /// Per-variant mastery states for [question]'s family: every question in
  /// the same `variantGroupId` (from the scored input), plus any ids named
  /// in `variantIds` links (so a lone family member still aggregates
  /// siblings that are not in this scoring batch). Members with no mastery
  /// record yet are simply absent — the rules treat them as unattempted.
  List<QuestionMasteryState> _familyMasteriesFor(
    Question question,
    Map<String, List<Question>> byGroupId,
  ) {
    final ids = <String>{question.id, ...question.variantIds};
    if (question.variantGroupId.isNotEmpty) {
      final members =
          byGroupId[question.variantGroupId] ?? const <Question>[];
      for (final member in members) {
        ids.add(member.id);
        ids.addAll(member.variantIds);
      }
    }
    return [
      for (final id in ids)
        if (_questionMasteryMap[id] != null) _questionMasteryMap[id]!,
    ];
  }

  /// True when [question] belongs to the same variant family as any question the
  /// student recently got wrong.
  bool _isRelatedToWrong(
    Question question,
    Map<String, Question> idToQuestion,
    Set<String> wrongSet,
  ) {
    if (wrongSet.contains(question.id)) return true;

    if (question.variantGroupId.isNotEmpty) {
      for (final wrongId in wrongSet) {
        final wrong = idToQuestion[wrongId];
        if (wrong != null && wrong.variantGroupId == question.variantGroupId) {
          return true;
        }
      }
    }

    if (question.variantIds.any((id) => wrongSet.contains(id))) return true;

    // A wrong question may itself be a variant of [question]'s base.
    for (final wrongId in wrongSet) {
      final wrong = idToQuestion[wrongId];
      if (wrong != null && wrong.variantIds.contains(question.id)) {
        return true;
      }
    }

    return false;
  }

  /// Collapses variant families to a single representative (highest score).
  List<ScoredQuestion> _deduplicateByVariantGroup(List<ScoredQuestion> scored) {
    final byGroup = <String, ScoredQuestion>{};
    final standalone = <ScoredQuestion>[];

    for (final sq in scored) {
      final groupId = sq.question.variantGroupId;
      if (groupId.isEmpty) {
        standalone.add(sq);
        continue;
      }
      final current = byGroup[groupId];
      if (current == null || sq.score > current.score) {
        byGroup[groupId] = sq;
      }
    }

    return [...standalone, ...byGroup.values];
  }

  double _computeScore({
    required Question question,
    MasteryState? topicMastery,
    QuestionMasteryState? questionMastery,
    bool relatedToWrong = false,
    bool conceptMastered = false,
  }) {
    final now = DateTime.now();
    double score = 0.0;

    if (topicMastery != null) {
      // Recompute urgency from the time since the last attempt: the persisted
      // value describes the gap before that attempt, so using it verbatim
      // ranks a freshly reviewed topic above a neglected one (#1351).
      score += topicMastery.reviewUrgencyAt(now) * urgencyWeight;
      score += (1.0 - topicMastery.readinessScore) * readinessInverseWeight;
    } else {
      score += 0.8 * urgencyWeight;
      score += 0.5 * readinessInverseWeight;
    }

    if (questionMastery != null) {
      // Calendar-day count, not elapsed 24h periods: a
      // question attempted late yesterday is one day stale
      // even when the elapsed span is under 24h (always the
      // case on a 23h DST-transition day).
      final daysSinceLastAttempt =
          calendarDaysBetween(now, questionMastery.lastAttempt).toDouble();
      final daysNorm = (daysSinceLastAttempt / 30.0).clamp(0.0, 1.0);
      score += daysNorm * daysSinceLastAttemptWeight;

      if (questionMastery.confidenceHistory.isNotEmpty) {
        final avgConfidence = questionMastery.confidenceHistory
                .reduce((a, b) => a + b) /
            questionMastery.confidenceHistory.length;
        final confidenceGap = (5.0 - avgConfidence) / 5.0;
        score += confidenceGap * confidenceGapWeight;
      } else {
        score += 0.5 * confidenceGapWeight;
      }
    } else {
      score += 0.7 * daysSinceLastAttemptWeight;
      score += 0.5 * confidenceGapWeight;
    }

    // Difficulty uses the canonical 1–3 scale; normalize to 0–1.
    final difficultyNorm = (question.difficulty - 1) / 2.0;
    score += difficultyNorm * 0.05;

    if (relatedToWrong) {
      score += wrongVariantBoost;
    }

    if (conceptMastered) {
      score -= conceptMasteredPenalty;
    }

    return score.clamp(0.0, 1.0);
  }
}
