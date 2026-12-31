import 'package:studyking/core/services/mastery_thresholds.dart';

import 'evaluation_result.dart';

/// A single exercise answer captured during a lesson.
///
/// Teaching mode evaluates every exercise answer in memory, but before this
/// record existed only the aggregate exercise/correct counters and the *last*
/// `EvaluationResult` survived to the end of the lesson. Persisting only the
/// last exercise meant every other in-class answer was lost, so mastery, spaced
/// repetition, and adaptive practice never saw what the student actually got
/// wrong in class (agent_must_read.md §14, §86-96).
///
/// [EvaluatedExercise] carries enough information for `TutorService.endLesson`
/// to persist a real question and record a real attempt for each answer.
class EvaluatedExercise {
  /// The exercise text the student answered (captured from the tutor turn that
  /// generated it).
  final String questionText;

  /// The student's raw answer.
  final String studentAnswer;

  /// The evaluator's grade, feedback, correct answer, and options.
  final EvaluationResult result;

  /// When the answer was evaluated, used as the attempt timestamp.
  final DateTime evaluatedAt;

  /// Active time the student spent on this exercise before answering, in
  /// milliseconds, measured from when the question was posed (or from the
  /// previous answer in the same exercise block) to [evaluatedAt].
  ///
  /// This is deliberately an interval of the exercise itself, not a share of
  /// the whole class hour: explanation time and idle time between exercises
  /// must not be charged to the attempt (#3312). Null means the interval was
  /// not measured (e.g. a question restored from a previous app run); readers
  /// must represent that as a missing observation, never invent a duration.
  final int? activeDurationMs;

  /// Whether the evaluator actually graded this answer.
  ///
  /// When the evaluator fails or throws, the manager records a neutral
  /// placeholder score (0.5) so pacing and UI keep working — but that
  /// placeholder must never reach the mastery pipeline. Lesson end skips
  /// question creation and SM-2/mastery write-through for exercises where
  /// this is false, so an infrastructure failure is not persisted as the
  /// student's wrong answer.
  final bool evaluable;

  /// Subject/syllabus id in scope when this answer was evaluated.
  ///
  /// Captured per answer so a mid-lesson syllabus switch cannot re-attribute
  /// answers given before it (#3307). Null means the identity was not
  /// captured; readers fall back to the session-level scope.
  final String? subjectId;

  /// Topic id (or switched syllabus id) in scope when this answer was
  /// evaluated. See [subjectId].
  final String? topicId;

  const EvaluatedExercise({
    required this.questionText,
    required this.studentAnswer,
    required this.result,
    required this.evaluatedAt,
    this.activeDurationMs,
    this.evaluable = true,
    this.subjectId,
    this.topicId,
  });

  /// Encodes the exercise for the [TutorSession] checkpoint row so a lesson
  /// that dies mid-flight can be resumed without losing it (#3495).
  Map<String, dynamic> toJson() => {
    'questionText': questionText,
    'studentAnswer': studentAnswer,
    'result': result.toJson(),
    'evaluatedAt': evaluatedAt.toIso8601String(),
    'evaluable': evaluable,
    // Master fields added after this checkpoint format was designed must
    // survive a restart too, or a resumed lesson silently loses the
    // measured interval / syllabus attribution of pre-restart answers.
    'activeDurationMs': activeDurationMs,
    'subjectId': subjectId,
    'topicId': topicId,
  };

  /// Decodes a checkpoint entry.
  ///
  /// Throws [FormatException] on malformed input (including the score
  /// validation in [EvaluationResult.fromJson]) so the restoring caller can
  /// skip the corrupt entry and keep the rest of the lesson.
  factory EvaluatedExercise.fromJson(Map<String, dynamic> json) {
    final resultRaw = json['result'];
    if (resultRaw is! Map) {
      throw FormatException('EvaluatedExercise missing result', json);
    }
    final evaluatedAtRaw = json['evaluatedAt'];
    final evaluatedAt = evaluatedAtRaw is String
        ? DateTime.parse(evaluatedAtRaw)
        : DateTime.fromMillisecondsSinceEpoch(0);
    return EvaluatedExercise(
      questionText: json['questionText'] as String? ?? '',
      studentAnswer: json['studentAnswer'] as String? ?? '',
      result: EvaluationResult.fromJson(
        Map<String, dynamic>.from(resultRaw),
      ),
      evaluatedAt: evaluatedAt,
      evaluable: json['evaluable'] as bool? ?? true,
      activeDurationMs: json['activeDurationMs'] as int?,
      subjectId: json['subjectId'] as String?,
      topicId: json['topicId'] as String?,
    );
  }

  /// Whether this answer counts as correct for mastery/SM-2 purposes.
  ///
  /// Uses the threshold `ConversationManager` counts with, so per-exercise
  /// attempts agree with the session's `questionsCorrect` total (#4104).
  /// Partial-credit answers below it are recorded as
  /// incorrect attempts and therefore scheduled for review — the student did
  /// not master the concept. Only meaningful when [evaluable] is true.
  bool get isCorrect => result.score >= MasteryThresholds.defaultThreshold;
}
