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

  const EvaluatedExercise({
    required this.questionText,
    required this.studentAnswer,
    required this.result,
    required this.evaluatedAt,
  });

  /// Whether this answer counts as correct for mastery/SM-2 purposes.
  ///
  /// Mirrors the in-lesson mastery threshold (`ConversationManager` counts an
  /// answer correct at 0.7), so per-exercise attempts agree with the session's
  /// `questionsCorrect` total. Partial-credit answers below 0.7 are recorded as
  /// incorrect attempts and therefore scheduled for review — the student did
  /// not master the concept.
  bool get isCorrect => result.score >= 0.7;
}
