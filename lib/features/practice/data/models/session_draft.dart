/// In-progress study session state that survives process death.
///
/// A practice or exam session keeps its progress (question order, current
/// index, answered questions, typed drafts) only in memory while it runs;
/// this model is what gets persisted after every answer and on lifecycle
/// pause so a relaunch can offer to resume instead of silently dropping the
/// study period (#3437, #3482).
enum SessionDraftKind { practice, exam }

/// One question already answered inside a [SessionDraft].
class SessionDraftAnswer {
  final String questionId;
  final bool isCorrect;
  final String? userAnswer;
  final int timeSpentMs;
  final int confidence;
  final bool wasSkipped;

  const SessionDraftAnswer({
    required this.questionId,
    required this.isCorrect,
    this.userAnswer,
    required this.timeSpentMs,
    this.confidence = 3,
    this.wasSkipped = false,
  });

  Map<String, dynamic> toJson() => {
    'questionId': questionId,
    'isCorrect': isCorrect,
    'userAnswer': userAnswer,
    'timeSpentMs': timeSpentMs,
    'confidence': confidence,
    'wasSkipped': wasSkipped,
  };

  /// Defensive decode: the box is dynamic and may hold data written by an
  /// older or partially failed build, so every field falls back instead of
  /// throwing.
  factory SessionDraftAnswer.fromJson(Map<dynamic, dynamic> json) {
    final questionId = json['questionId'];
    final isCorrect = json['isCorrect'];
    final userAnswer = json['userAnswer'];
    final timeSpentMs = json['timeSpentMs'];
    final confidence = json['confidence'];
    final wasSkipped = json['wasSkipped'];
    return SessionDraftAnswer(
      questionId: questionId is String ? questionId : '',
      isCorrect: isCorrect is bool ? isCorrect : false,
      userAnswer: userAnswer is String ? userAnswer : null,
      timeSpentMs: timeSpentMs is int ? timeSpentMs : 0,
      confidence: confidence is int ? confidence : 3,
      wasSkipped: wasSkipped is bool ? wasSkipped : false,
    );
  }
}

class SessionDraft {
  final String id;
  final String studentId;
  final String subjectId;
  final SessionDraftKind kind;
  final DateTime startedAt;
  final DateTime updatedAt;
  final int currentIndex;

  /// Foreground study time so far. Null in drafts written before #4223.
  final int? activeMs;

  /// The question order as served, so a resume restores the exact sequence
  /// (including difficulty reordering and injected retry variants).
  final List<String> questionIds;
  final List<SessionDraftAnswer> answers;

  /// Unsubmitted typed answers per question id (practice Back/Next drafts,
  /// or the exam's current input), so nothing typed is lost either.
  final Map<String, String> pendingAnswers;

  /// Exam only: serialized [ExamConfig] fields needed to restart the timer
  /// and rebuild the result report.
  final Map<String, dynamic>? examConfig;

  const SessionDraft({
    required this.id,
    required this.studentId,
    required this.subjectId,
    required this.kind,
    required this.startedAt,
    required this.updatedAt,
    required this.currentIndex,
    required this.questionIds,
    this.activeMs,
    this.answers = const [],
    this.pendingAnswers = const {},
    this.examConfig,
  });

  int get answeredCount => answers.length;
  int get correctCount => answers.where((a) => a.isCorrect).length;

  Map<String, dynamic> toJson() => {
    'id': id,
    'studentId': studentId,
    'subjectId': subjectId,
    'kind': kind.name,
    'startedAt': startedAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'activeMs': activeMs,
    'currentIndex': currentIndex,
    'questionIds': questionIds,
    'answers': [for (final a in answers) a.toJson()],
    'pendingAnswers': pendingAnswers,
    'examConfig': examConfig,
  };

  /// Defensive decode for the dynamic Hive box. Returns null when the entry
  /// cannot be a usable draft (no id or a malformed kind) so the caller can
  /// skip it instead of crashing on stale data.
  static SessionDraft? fromJson(Map<dynamic, dynamic> json) {
    final id = json['id'];
    if (id is! String || id.isEmpty) return null;
    final kindName = json['kind'];
    SessionDraftKind? kind;
    for (final candidate in SessionDraftKind.values) {
      if (candidate.name == kindName) kind = candidate;
    }
    if (kind == null) return null;
    final rawAnswers = json['answers'];
    final answers = rawAnswers is List
        ? [
            for (final a in rawAnswers)
              if (a is Map) SessionDraftAnswer.fromJson(a),
          ]
        : const <SessionDraftAnswer>[];
    final rawPending = json['pendingAnswers'];
    final pending = <String, String>{};
    if (rawPending is Map) {
      for (final entry in rawPending.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is String && value is String) pending[key] = value;
      }
    }
    final rawIds = json['questionIds'];
    final questionIds = rawIds is List
        ? [
            for (final q in rawIds)
              if (q is String) q,
          ]
        : const <String>[];
    DateTime parseDate(Object? value) {
      final parsed = value is String ? DateTime.tryParse(value) : null;
      return parsed ?? DateTime.fromMillisecondsSinceEpoch(0);
    }
    final rawConfig = json['examConfig'];
    final examConfig = <String, dynamic>{};
    if (rawConfig is Map) {
      for (final entry in rawConfig.entries) {
        final key = entry.key;
        if (key is String) examConfig[key] = entry.value;
      }
    }
    final studentId = json['studentId'];
    final subjectId = json['subjectId'];
    final currentIndex = json['currentIndex'];
    return SessionDraft(
      id: id,
      studentId: studentId is String ? studentId : '',
      subjectId: subjectId is String ? subjectId : '',
      kind: kind,
      startedAt: parseDate(json['startedAt']),
      updatedAt: parseDate(json['updatedAt']),
      activeMs: json['activeMs'] is int ? json['activeMs'] as int : null,
      currentIndex: currentIndex is int ? currentIndex : 0,
      questionIds: questionIds,
      answers: answers,
      pendingAnswers: pending,
      examConfig: examConfig.isEmpty ? null : examConfig,
    );
  }
}
