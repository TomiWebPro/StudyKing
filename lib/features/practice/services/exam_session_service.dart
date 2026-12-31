import 'package:studyking/core/data/hive_initializer.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/constants/app_constants.dart';
import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/markscheme_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_answer_evaluator.dart';
import 'package:studyking/core/services/plan_adherence_orchestrator.dart';

class ExamConfig {
  final int durationMinutes;
  final int questionCount;
  final int? easyCount;
  final int? mediumCount;
  final int? hardCount;
  final List<String>? topicIds;
  final String subjectId;

  const ExamConfig({
    required this.durationMinutes,
    required this.questionCount,
    this.easyCount,
    this.mediumCount,
    this.hardCount,
    this.topicIds,
    required this.subjectId,
  });
}

class ExamQuestionResult {
  final Question question;
  final String? userAnswer;
  final bool isCorrect;
  final int timeSpentMs;
  final bool wasSkipped;

  ExamQuestionResult({
    required this.question,
    this.userAnswer,
    required this.isCorrect,
    required this.timeSpentMs,
    this.wasSkipped = false,
  });

  Map<String, dynamic> toJson() => {
    'questionId': question.id,
    'userAnswer': userAnswer,
    'isCorrect': isCorrect,
    'timeSpentMs': timeSpentMs,
    'wasSkipped': wasSkipped,
  };

  factory ExamQuestionResult.fromJson(Map<String, dynamic> json, Question q) => ExamQuestionResult(
    question: q,
    userAnswer: json['userAnswer'] as String?,
    isCorrect: json['isCorrect'] as bool,
    timeSpentMs: json['timeSpentMs'] as int,
    wasSkipped: json['wasSkipped'] as bool? ?? false,
  );
}

class ExamResult {
  final ExamConfig config;
  final List<ExamQuestionResult> questionResults;
  final int totalCorrect;
  final int totalIncorrect;
  final int totalSkipped;
  final DateTime startTime;
  final DateTime endTime;
  final bool wasAutoSubmitted;

  ExamResult({
    required this.config,
    required this.questionResults,
    required this.startTime,
    required this.endTime,
    this.wasAutoSubmitted = false,
  })  : totalCorrect = questionResults.where((r) => r.isCorrect).length,
        totalIncorrect = questionResults.where((r) => !r.isCorrect && !r.wasSkipped).length,
        totalSkipped = questionResults.where((r) => r.wasSkipped).length;

  double get accuracy {
    if (questionResults.isEmpty) return 0.0;
    final denominator = questionResults.length - totalSkipped;
    if (denominator <= 0) return 0.0;
    return totalCorrect / denominator;
  }

  Map<String, double> get topicBreakdown {
    final byTopic = <String, List<bool>>{};
    for (final r in questionResults) {
      if (r.wasSkipped) continue;
      // Prefer the human-readable topic name; unknown topics fall back
      // to the machine id so every answered question is still counted.
      final topicLabel = r.question.topic;
      final topic = (topicLabel == null || topicLabel.normalized.isEmpty)
          ? r.question.topicId
          : topicLabel;
      byTopic.putIfAbsent(topic, () => []);
      byTopic[topic]!.add(r.isCorrect);
    }
    return byTopic.map((topic, results) => MapEntry(
      topic,
      results.isEmpty ? 0.0 : results.where((c) => c).length / results.length,
    ));
  }

  double get averageTimePerQuestionMs {
    // Skipped questions are recorded with 0 ms and would dilute the
    // average (and make nearly every answered question look slow);
    // average over answered results only.
    final answered = questionResults.where((r) => !r.wasSkipped).toList();
    if (answered.isEmpty) return 0.0;
    final total = answered.fold<int>(0, (sum, r) => sum + r.timeSpentMs);
    return total / answered.length;
  }

  Map<String, dynamic> toJson() => {
    'configDurationMinutes': config.durationMinutes,
    'configQuestionCount': config.questionCount,
    'configSubjectId': config.subjectId,
    'configEasyCount': config.easyCount,
    'configMediumCount': config.mediumCount,
    'configHardCount': config.hardCount,
    'totalCorrect': totalCorrect,
    'totalIncorrect': totalIncorrect,
    'totalSkipped': totalSkipped,
    'accuracy': accuracy,
    'startTime': startTime.toIso8601String(),
    'endTime': endTime.toIso8601String(),
    'wasAutoSubmitted': wasAutoSubmitted,
  };

  factory ExamResult.fromJson(Map<String, dynamic> json, List<ExamQuestionResult> results) => ExamResult(
    config: ExamConfig(
      durationMinutes: json['configDurationMinutes'] as int,
      questionCount: json['configQuestionCount'] as int,
      subjectId: json['configSubjectId'] as String,
      easyCount: json['configEasyCount'] as int?,
      mediumCount: json['configMediumCount'] as int?,
      hardCount: json['configHardCount'] as int?,
    ),
    questionResults: results,
    startTime: DateTime.parse(json['startTime'] as String),
    endTime: DateTime.parse(json['endTime'] as String),
    wasAutoSubmitted: json['wasAutoSubmitted'] as bool? ?? false,
  );
}

class ExamSessionService {
  static final Logger _logger = const Logger('ExamSessionService');
  final SessionRepository _sessionRepo;
  final StudentIdService _studentIdService;
  final Clock _clock;
  final LlmAnswerEvaluator? _evaluator;
  final PlanAdherenceOrchestrator? _planOrchestrator;

  Timer? _examTimer;
  DateTime _examStartTime = DateTime.now();
  bool _isActive = false;

  /// Set once this exam's adherence has been recorded, so a retried
  /// [finishExam] cannot double-count the same exam. Reset in [startExam]
  /// because the service is an app-lifetime singleton.
  bool _hasRecordedAdherence = false;

  /// In-flight finish save, shared by duplicate [finishExam] calls.
  Future<Result<ExamResult>>? _finishInFlight;

  final ValueNotifier<Duration> timeRemainingNotifier = ValueNotifier(Duration.zero);
  final ValueNotifier<bool> examActiveNotifier = ValueNotifier(false);

  ExamSessionService({
    required SessionRepository sessionRepo,
    required StudentIdService studentIdService,
    Clock? clock,
    LlmAnswerEvaluator? evaluator,
    PlanAdherenceOrchestrator? planOrchestrator,
  })  : _sessionRepo = sessionRepo,
        _studentIdService = studentIdService,
        _clock = clock ?? SystemClock(),
        _evaluator = evaluator,
        _planOrchestrator = planOrchestrator;

  bool get isActive => _isActive;
  DateTime get examStartTime => _examStartTime;

  /// The current time on the same clock the countdown uses, so callers
  /// deciding whether a resumed exam is still live agree with the timer.
  DateTime get now => _clock.now();

  List<Question> selectQuestions({
    required List<Question> pool,
    required ExamConfig config,
  }) {
    var candidates = pool.where((q) => q.subjectId == config.subjectId).toList();

    if (config.topicIds != null && config.topicIds!.isNotEmpty) {
      candidates = candidates.where((q) => config.topicIds!.contains(q.topicId)).toList();
    }

    candidates.shuffle();

    if (config.easyCount != null ||
        config.mediumCount != null ||
        config.hardCount != null) {
      // Canonical difficulty scale is 1–3 (see difficultyWord):
      // easy=1, medium=2, hard=3.
      const easyMaxDifficulty = 1;
      const mediumDifficulty = 2;
      const hardMinDifficulty = 3;
      final easy = candidates.where((q) => q.difficulty <= easyMaxDifficulty).toList()..shuffle();
      final medium = candidates.where((q) => q.difficulty == mediumDifficulty).toList()..shuffle();
      final hard = candidates.where((q) => q.difficulty >= hardMinDifficulty).toList()..shuffle();

      var easyQuota = config.easyCount ?? 0;
      var mediumQuota = config.mediumCount ?? 0;
      var hardQuota = config.hardCount ?? 0;
      if (easyQuota + mediumQuota + hardQuota > config.questionCount) {
        // The requested quotas overflow the question budget. Scale them
        // down proportionally so the final truncation cannot silently
        // drop the trailing difficulty bucket (typically `hard`).
        final fitted = _fitQuotasToBudget(
          [easyQuota, mediumQuota, hardQuota],
          config.questionCount,
        );
        easyQuota = fitted[0];
        mediumQuota = fitted[1];
        hardQuota = fitted[2];
      }

      final selected = <Question>[];
      selected.addAll(easy.take(easyQuota));
      selected.addAll(medium.take(mediumQuota));
      selected.addAll(hard.take(hardQuota));

      if (selected.length < config.questionCount) {
        final remaining = candidates
            .where((q) => !selected.contains(q))
            .toList()
          ..shuffle();
        selected.addAll(remaining.take(config.questionCount - selected.length));
      }

      return selected.take(config.questionCount).toList();
    }

    return candidates.take(config.questionCount).toList();
  }

  /// Scales [requested] per-difficulty quotas down so they fit
  /// within [budget] questions.
  ///
  /// One seat per requested bucket is reserved first so that an
  /// explicitly requested difficulty is never dropped entirely when
  /// the budget allows it; the remaining seats are distributed
  /// proportionally to the leftover demand (largest-remainder
  /// method).
  static List<int> _fitQuotasToBudget(List<int> requested, int budget) {
    final reserved = requested.map((count) => count > 0 ? 1 : 0).toList();
    final reservedTotal = reserved.fold<int>(0, (sum, count) => sum + count);
    final seatsLeft = budget - reservedTotal;
    if (seatsLeft < 0) {
      // The budget cannot cover every requested bucket; keep the
      // earliest requested buckets so the selection still honors
      // the budget.
      final fitted = <int>[];
      var left = budget;
      for (final count in requested) {
        final seat = count > 0 && left > 0 ? 1 : 0;
        fitted.add(seat);
        left -= seat;
      }
      return fitted;
    }

    final residual = [
      for (var i = 0; i < requested.length; i++) requested[i] - reserved[i],
    ];
    final residualTotal = residual.fold<int>(0, (sum, count) => sum + count);
    if (residualTotal == 0) return reserved;

    final extra = residual
        .map((count) => count * seatsLeft ~/ residualTotal)
        .toList();
    var unallocated =
        seatsLeft - extra.fold<int>(0, (sum, count) => sum + count);
    // Hand out the seats lost to integer division to the buckets
    // with the largest fractional remainders.
    final byRemainder = List.generate(requested.length, (i) => i)
      ..sort((a, b) => (residual[b] * seatsLeft % residualTotal)
          .compareTo(residual[a] * seatsLeft % residualTotal));
    for (final i in byRemainder) {
      if (unallocated == 0) break;
      if (extra[i] < residual[i]) {
        extra[i]++;
        unallocated--;
      }
    }

    return [
      for (var i = 0; i < requested.length; i++) reserved[i] + extra[i],
    ];
  }

  void startExam(ExamConfig config, {DateTime? startedAt}) {
    // A resumed exam keeps its original start so the countdown reflects the
    // time already spent instead of restarting the full duration (#3482).
    // It is capped at the exam's own duration: a draft older than the time
    // limit is already over, and the downtime between launches must never
    // be credited to the saved session or its countdown (#3707).
    final now = _clock.now();
    final duration = Duration(minutes: config.durationMinutes);
    final start = startedAt ?? now;
    _examStartTime =
        now.difference(start) > duration ? now.subtract(duration) : start;
    // A resumed exam is a new exam as far as adherence is concerned: the
    // once-per-exam guard must not leak from the previous exam (singleton).
    _hasRecordedAdherence = false;
    _isActive = true;
    examActiveNotifier.value = true;
    timeRemainingNotifier.value = Duration(minutes: config.durationMinutes);

    _examTimer?.cancel();
    _examTimer = Timer.periodic(Timeouts.second, (_) {
      final elapsed = _clock.now().difference(_examStartTime);
      final remaining = Duration(
        minutes: config.durationMinutes,
      ) - elapsed;
      if (remaining.isNegative) {
        timeRemainingNotifier.value = Duration.zero;
      } else {
        timeRemainingNotifier.value = remaining;
      }
    });
  }

  bool isTimeUp() {
    return timeRemainingNotifier.value.isNegative ||
        timeRemainingNotifier.value == Duration.zero;
  }

  /// Grades a rich answer (graph drawing, file upload, audio recording) for exam
  /// mode using the injected [LlmAnswerEvaluator]. When no evaluator is
  /// configured the answer is flagged for manual review rather than silently
  /// graded correct. Returns a [Result] wrapping an [EvaluationResult].
  ///
  /// Graph answers may also be a typed description instead of image data
  /// (keyboard path); those are routed to the text evaluator. [questionText]
  /// and [options] improve that text grading when the caller has them.
  Future<Result<EvaluationResult>> evaluateRichAnswer(
    QuestionType questionType,
    String userAnswer,
    Markscheme? markscheme, {
    String? mediaType,
    String? questionText,
    List<String> options = const [],
  }) async {
    if (!_isRichType(questionType)) {
      return Result.failure('Question type ${questionType.name} is not a rich evaluation type');
    }
    if (_evaluator == null) {
      _logger.w('No LLM evaluator configured; rich answer flagged for manual review');
      return Result.success(EvaluationResult(
        isCorrect: false,
        score: 0.0,
        feedback: 'No automated evaluation available; flagged for manual review.',
        needsManualReview: true,
      ));
    }
    Result<EvaluationResult> evalResult;
    switch (questionType) {
      case QuestionType.graphDrawing:
        // Typed descriptions are not images: never send them to the
        // multimodal client as base64.
        if (LlmAnswerEvaluator.imageMimeType(userAnswer) == null) {
          if (markscheme == null) {
            return Result.failure('No markscheme for graph text answer');
          }
          evalResult = await _evaluator.evaluateTextAnswer(
            question: questionText ?? 'Graph drawing answer',
            options: options,
            kind: questionType.name,
            answer: userAnswer,
            markscheme: markscheme,
          );
        } else {
          evalResult = await _evaluator.evaluateGraphDrawing(userAnswer, markscheme, questionText: questionText);
        }
      case QuestionType.fileUpload:
        evalResult = await _evaluator.evaluateFileUpload(userAnswer, markscheme, mediaType: mediaType, questionText: questionText);
      case QuestionType.audioRecording:
        evalResult = await _evaluator.evaluateAudioRecording(userAnswer, markscheme);
      default:
        return Result.failure('Unsupported rich type: ${questionType.name}');
    }
    if (evalResult.isFailure) {
      _logger.w('Rich evaluation failed; flagging manual review', evalResult.error);
      return Result.success(EvaluationResult(
        isCorrect: false,
        score: 0.0,
        feedback: 'Evaluation failed; flagged for manual review.',
        needsManualReview: true,
      ));
    }
    return evalResult;
  }

  bool _isRichType(QuestionType type) =>
      type == QuestionType.graphDrawing ||
      type == QuestionType.fileUpload ||
      type == QuestionType.audioRecording;

  Future<Result<ExamResult>> finishExam({
    required ExamConfig config,
    required List<ExamQuestionResult> questionResults,
    bool autoSubmitted = false,
  }) {
    // Share the in-flight save between duplicate calls (manual finish racing
    // an auto-submit): a second call must never persist the same exam twice.
    final inFlight = _finishInFlight;
    if (inFlight != null) return inFlight;

    final future = _finishExamInternal(
      config: config,
      questionResults: questionResults,
      autoSubmitted: autoSubmitted,
    );
    _finishInFlight = future;
    return future.whenComplete(() {
      if (identical(_finishInFlight, future)) _finishInFlight = null;
    });
  }

  Future<Result<ExamResult>> _finishExamInternal({
    required ExamConfig config,
    required List<ExamQuestionResult> questionResults,
    required bool autoSubmitted,
  }) async {
    try {
      final endTime = _clock.now();
      final result = ExamResult(
        config: config,
        questionResults: questionResults,
        startTime: _examStartTime,
        endTime: endTime,
        wasAutoSubmitted: autoSubmitted,
      );

      // A failed read used to collapse to '' and persist the exam session
      // under no student, hiding it from every per-student history/export
      // query. Surface the failure instead of masking it.
      final studentIdResult = _studentIdService.getStudentId();
      final studentId = studentIdResult.data;
      if (studentIdResult.isFailure || studentId == null || studentId.isEmpty) {
        _logger.w(
          'Student id unavailable; not saving exam session or result',
          studentIdResult.error,
        );
        return Result.failure(studentIdResult.error ?? 'Student id unavailable');
      }
      final session = Session(
        id: 'exam_${_examStartTime.millisecondsSinceEpoch}',
        studentId: studentId,
        subjectId: config.subjectId,
        type: SessionType.practice,
        startTime: _examStartTime,
        endTime: endTime,
        actualDurationMs: endTime.difference(_examStartTime).inMilliseconds,
        // Skipped questions were never answered: counting them inflates the
        // denominator of getSubjectStats' average score (#2180).
        questionsAnswered: questionResults.where((r) => !r.wasSkipped).length,
        correctAnswers: result.totalCorrect,
        completed: true,
        tags: ['exam', 'auto_submit:${autoSubmitted ? 'true' : 'false'}'],
      );
      // The report first: the session row is what marks the exam finished (the
      // resume check then drops the draft), so it must never exist without
      // the report (#4153). Both keys are derived from the start time, so a
      // retry overwrites.
      final examSaveResult = await _saveExamResult(result, studentId);
      if (examSaveResult.isFailure) {
        _logger.w('Failed to save exam result', examSaveResult.error);
        return Result.failure(examSaveResult.error ?? 'Failed to save exam result');
      }

      final saveResult = await _sessionRepo.save(session.id, session);
      if (saveResult.isFailure) {
        _logger.w('Failed to save exam session', saveResult.error);
        return Result.failure(saveResult.error ?? 'Failed to save exam session');
      }

      // Feed the exam into plan adherence once both writes succeeded, so an
      // exam-only study day is not invisible to adherence stats and streaks
      // (#3418). Non-fatal: an adherence failure must never fail the finish.
      await _recordAdherence(
        studentId: studentId,
        endTime: endTime,
        questionResults: questionResults,
      );

      // Tear the exam down only once both writes succeeded: on failure the
      // exam must stay active with its countdown running so the student can
      // keep answering and retry the save (#1352).
      _examTimer?.cancel();
      _isActive = false;
      examActiveNotifier.value = false;

      return Result.success(result);
    } catch (e, stackTrace) {
      _logger.w('Failed to finish exam', e, stackTrace);
      return Result.failure(e.toString());
    }
  }

  Future<void> _recordAdherence({
    required String studentId,
    required DateTime endTime,
    required List<ExamQuestionResult> questionResults,
  }) async {
    final orchestrator = _planOrchestrator;
    if (orchestrator == null) return;
    // Guarded like the save-once flag: a retried finish must not
    // double-count the exam. Set before the await so a failed write is not
    // retried either (same contract as practice_session_screen).
    if (_hasRecordedAdherence) return;
    _hasRecordedAdherence = true;
    try {
      final elapsedMinutes = endTime.difference(_examStartTime).inMinutes;
      final answered = questionResults.where((r) => !r.wasSkipped).length;
      final result = await orchestrator.recordActivity(
        studentId: studentId,
        actualQuestions: answered,
        actualMinutes: elapsedMinutes.clamp(1, 480),
      );
      if (result.isFailure) {
        _logger.w('Failed to record exam adherence', result.error);
      }
    } catch (e) {
      _logger.w('Failed to record exam adherence', e);
    }
  }

  /// Saved exam results belonging to the current student.
  ///
  /// The box is shared by every profile, so an unfiltered listing mixed
  /// students after a `setStudentId` or a restored/remapped backup (#2111,
  /// the same cross-student leak as #1497 for sessions). Entries saved by
  /// current code carry their own `studentId`; entries saved before student
  /// scoping are attributed through the exam session row persisted with the
  /// same `exam_<startTime>` id. Entries that cannot be attributed are
  /// skipped (logged), never shown to every profile.
  ///
  /// [studentIdService] is injectable for tests; production uses the shared
  /// service. An unreadable/empty id is a failure, never an empty filter
  /// that silently falls back to all rows (#1498).
  static Future<Result<List<Map<String, dynamic>>>> getSavedExamResults({
    StudentIdService? studentIdService,
  }) async {
    try {
      final idService = studentIdService ?? StudentIdService.shared;
      await idService.init();
      final idResult = idService.getStudentId();
      if (idResult.isFailure) {
        return Result.failure(idResult.error ?? 'Student id unavailable');
      }
      final studentId = idResult.data ?? '';
      if (studentId.isEmpty) return Result.failure('Student id unavailable');

      final box = await HiveInitializer.box<dynamic>(HiveBoxNames.examResults);
      // Hive rebuilds stored maps as Map<dynamic, dynamic> after an app
      // restart, so casting the values to Map<String, dynamic> directly
      // throws and hides the whole history. Convert each entry (and its
      // nested result map) defensively instead.
      final list = <Map<String, dynamic>>[];
      for (final value in box.values) {
        if (value is! Map) {
          _logger.w(
            'Corrupted exam result entry of type ${value.runtimeType}',
          );
          return Result.failure('Corrupted exam result entry');
        }
        final entry = Map<String, dynamic>.from(value);
        final owner = _savedExamOwner(entry);
        if (owner != studentId) {
          _logger.d(
            'Skipping exam result ${entry['id']} owned by '
            '${owner ?? 'an unattributable student'}',
          );
          continue;
        }
        final result = entry['result'];
        if (result is Map) {
          entry['result'] = Map<String, dynamic>.from(result);
        }
        list.add(entry);
      }
      list.sort((a, b) {
        final aResult = a['result'];
        final bResult = b['result'];
        final aTime =
            aResult is Map && aResult['startTime'] is String
                ? aResult['startTime'] as String
                : '';
        final bTime =
            bResult is Map && bResult['startTime'] is String
                ? bResult['startTime'] as String
                : '';
        return bTime.compareTo(aTime);
      });
      return Result.success(list);
    } catch (e) {
      _logger.w('Failed to load saved exam results', e);
      return Result.failure(e.toString());
    }
  }

  /// The student id a saved exam entry belongs to, or null when it cannot
  /// be attributed.
  ///
  /// Entries saved by current code carry their own `studentId`. Entries
  /// saved before student scoping (#2111) do not; the exam session saved in
  /// the same [finishExam] call uses the same `exam_<startTime>` id and
  /// carries `studentId`, so it is the only reliable owner for legacy rows.
  /// Unknown ownership returns null: an exam that may belong to another
  /// profile must not be shown to everyone.
  static String? _savedExamOwner(Map<String, dynamic> entry) {
    final stored = entry['studentId'];
    if (stored is String && stored.isNotEmpty) return stored;
    final examId = entry['id'];
    if (examId is! String || !Hive.isBoxOpen(HiveBoxNames.sessionsTyped)) {
      return null;
    }
    try {
      final session = Hive.box<Session>(HiveBoxNames.sessionsTyped).get(examId);
      return session?.studentId;
    } catch (e, stackTrace) {
      _logger.w(
        'Could not resolve the owner of legacy exam result $examId',
        e,
        stackTrace,
      );
      return null;
    }
  }

  Future<Result<void>> _saveExamResult(ExamResult result, String studentId) async {
    try {
      final box = await HiveInitializer.box<dynamic>(HiveBoxNames.examResults);
      final id = 'exam_${result.startTime.millisecondsSinceEpoch}';
      final data = <String, dynamic>{
        'id': id,
        // Persisted at the top level so backup restore can remap it and the
        // history read can scope the shared box to one student (#2111).
        'studentId': studentId,
        'result': result.toJson(),
        'questionResults': result.questionResults.map((qr) => qr.toJson()).toList(),
        'questionIds': result.questionResults.map((qr) => qr.question.id).toList(),
      };
      await box.put(id, data);
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to save exam result', e);
      return Result.failure(e.toString());
    }
  }

  void cancelExam() {
    _examTimer?.cancel();
    _isActive = false;
    examActiveNotifier.value = false;
    timeRemainingNotifier.value = Duration.zero;
  }

  void dispose() {
    _examTimer?.cancel();
    timeRemainingNotifier.dispose();
    examActiveNotifier.dispose();
  }
}
