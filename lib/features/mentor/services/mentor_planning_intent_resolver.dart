import 'dart:convert';

import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

/// How a mentor-chat planning decision turned out.
enum MentorPlanningIntent {
  /// The student explicitly asked to schedule a new lesson.
  schedule,

  /// The student explicitly asked to reschedule an existing lesson, and the
  /// lesson was resolved against the candidate list.
  reschedule,

  /// The student explicitly asked to create a study plan.
  plan,

  /// No planning action was requested. The message passes through untouched.
  noMatch,

  /// A planning action may be intended, but the target lesson/topic cannot be
  /// resolved from the candidates. The student must be asked to clarify;
  /// callers must never guess (e.g. fall back to the first lesson).
  ambiguous,
}

/// One scheduled lesson the LLM may resolve a reschedule request against.
class MentorLessonCandidate {
  final String sessionId;
  final String? topicTitle;
  final String? topicId;
  final DateTime startTime;

  const MentorLessonCandidate({
    required this.sessionId,
    this.topicTitle,
    this.topicId,
    required this.startTime,
  });

  Map<String, dynamic> toJson() => {
    'sessionId': sessionId,
    'topicTitle': topicTitle,
    'topicId': topicId,
    'startTime': startTime.toIso8601String(),
  };
}

/// One topic the LLM may resolve a schedule request against.
///
/// The candidate list (ids, titles, subjects) is put in the tool description
/// so the model picks a concrete [topicId] instead of the app re-guessing a
/// topic from free text afterwards (#2836).
class MentorTopicCandidate {
  final String topicId;
  final String subjectId;
  final String title;

  const MentorTopicCandidate({
    required this.topicId,
    required this.subjectId,
    required this.title,
  });

  Map<String, dynamic> toJson() => {
    'topicId': topicId,
    'subjectId': subjectId,
    'title': title,
  };
}

/// Structured result of mentor planning-intent resolution.
///
/// This is the tool-call-shaped decision described in AGENTS.md ("No Regex /
/// Keyword Matching for User Intent"): the LLM emits the intent plus resolved
/// arguments, and Dart code only validates the structured output (candidate
/// membership, numeric ranges) — it never pattern-matches the student's words.
class MentorPlanningIntentDecision {
  final MentorPlanningIntent intent;

  /// Resolved lesson to reschedule. Non-null only for a matched
  /// [MentorPlanningIntent.reschedule], and guaranteed to be one of the
  /// candidate session ids the resolver was given.
  final String? lessonId;

  /// Resolved topic for a schedule request. Non-null only when the model named
  /// a [MentorTopicCandidate] the resolver was given; never derived from free
  /// text by the app.
  final MentorTopicCandidate? topic;

  /// Requested lesson length in minutes (1–480), or null when unspecified.
  final int? durationMinutes;

  /// Local date and time the student asked for, or null when they asked for
  /// none. Never in the past.
  final DateTime? requestedTime;

  /// Requested plan length in days, or null when unspecified.
  final int? days;

  /// Plan goal, as stated by the student.
  final String? goal;

  /// For [MentorPlanningIntent.ambiguous]: the action that seemed intended,
  /// when the model could tell. Lets the caller open the topic picker for a
  /// scheduling ambiguity while keeping the lesson clarification for a
  /// reschedule ambiguity.
  final MentorPlanningIntent? ambiguousAction;

  const MentorPlanningIntentDecision(
    this.intent, {
    this.lessonId,
    this.topic,
    this.durationMinutes,
    this.requestedTime,
    this.days,
    this.goal,
    this.ambiguousAction,
  });

  const MentorPlanningIntentDecision.noMatch()
    : this(MentorPlanningIntent.noMatch);

  const MentorPlanningIntentDecision.ambiguous([MentorPlanningIntent? ambiguousAction])
    : this(MentorPlanningIntent.ambiguous, ambiguousAction: ambiguousAction);
}

/// Resolves whether a mentor-chat message requests a planning action.
///
/// Implementations must decide from the message's meaning (LLM judgement),
/// never from substring/keyword matching over the student's text.
abstract class MentorPlanningIntentResolver {
  Future<Result<MentorPlanningIntentDecision>> resolve({
    required String message,
    required List<MentorLessonCandidate> candidates,
    List<MentorTopicCandidate> topicCandidates,
  });
}

/// LLM-backed [MentorPlanningIntentResolver].
///
/// Sends the student message plus the scheduled-lesson candidates to the
/// model with an MCP-style tool description for
/// `resolve_mentor_planning_intent` and parses the structured JSON decision.
/// Only deterministic validation happens locally: fence stripping, JSON
/// decoding, candidate-membership checks, and numeric range checks.
class LlmMentorPlanningIntentResolver implements MentorPlanningIntentResolver {
  static final Logger _logger = const Logger('MentorPlanningIntentResolver');

  final LlmService _llmService;
  final String _modelId;

  final DateTime Function() _now;

  LlmMentorPlanningIntentResolver({
    required LlmService llmService,
    required String modelId,
    DateTime Function()? now,
  }) : _llmService = llmService,
       _modelId = modelId,
       _now = now ?? DateTime.now;

  /// MCP-style description of the decision the model must emit. Written for
  /// the model: what to match, what NOT to match, and the allowed values, in
  /// any locale. Deliberately defines intent by meaning, not spelling — a
  /// verb appearing inside another word ("remove", "solicitar", "promover")
  /// says nothing about intent.
  static const String toolDescription =
      'resolve_mentor_planning_intent: Decide whether the student\'s latest '
      'message explicitly requests a planning action, and return ONLY a JSON '
      'object with keys: "intent", "lessonId", "topicId", "durationMinutes", '
      '"days", "goal", "action", "startTime".\n'
      '\n'
      'Allowed intent values:\n'
      '- "schedule": the student explicitly asks to book/schedule a NEW '
      'lesson. "topicId" MUST be exactly one of the schedule topic candidate '
      'topicIds listed in the user message; "durationMinutes" when they state '
      'a length. "startTime" is the date AND time of day they asked for, as '
      'local ISO 8601 without a zone (yyyy-MM-ddTHH:mm), worked out from the '
      'current local date and time in the user message; omit it when they '
      'did not say when. If the student names no topic, or names one that is not in '
      'the candidate list, return "ambiguous" with "action":"schedule" '
      'instead of guessing.\n'
      '- "reschedule": the student explicitly asks to MOVE an existing '
      'lesson to a different time. "lessonId" MUST be exactly one of the '
      'candidate sessionIds listed in the user message. If you cannot tell '
      'which candidate they mean, return "ambiguous" with '
      '"action":"reschedule" instead of guessing.\n'
      '- "plan": the student explicitly asks to create a study plan or '
      'roadmap. Fill "days" and "goal" (the subject/goal they named) when '
      'stated.\n'
      '- "no_match": no planning action is requested. This is the default.\n'
      '- "ambiguous": a planning action seems intended but the target '
      'lesson/topic cannot be resolved from the candidates. Set "action" to '
      '"schedule" or "reschedule" when you can tell which one was meant.\n'
      '\n'
      'Do NOT return schedule/reschedule/plan for:\n'
      '- Mere mentions: talking ABOUT scheduling, plans, or lessons without '
      'asking to book/move/create one ("I have a question about scheduling", '
      '"me gusta el tema de reprogramación").\n'
      '- Negations and refusals: "don\'t reschedule anything", "no quiero '
      'reprogramar nada" → "no_match".\n'
      '- Questions about planning topics, hypotheticals, or past events.\n'
      '- Requests to remove/cancel something: cancelling is not '
      'rescheduling ("Can you remove the lesson tomorrow?" → "no_match").\n'
      '- Words that merely contain a planning verb as a substring. Meaning, '
      'not spelling, decides: "Quiero solicitar un plan de estudio" asks for '
      'a plan → "plan", even though "solicitar" contains "citar".\n'
      '\n'
      'Examples:\n'
      '- "Schedule a calculus lesson for 30 minutes" (calculus is a topic '
      'candidate) → '
      '{"intent":"schedule","topicId":"<calculus topicId>","durationMinutes":30}\n'
      '- "Schedule a lesson" (no topic named) → '
      '{"intent":"ambiguous","action":"schedule"}\n'
      '- "Can you remove the lesson tomorrow?" → {"intent":"no_match"}\n'
      '- "Quiero solicitar un plan de estudio" → {"intent":"plan"}\n'
      '- "No se te ocurra mover mi lección" → {"intent":"no_match"}\n'
      '- "Please move my calculus lesson to Thursday" (calculus is a '
      'candidate) → {"intent":"reschedule","lessonId":"<calculus sessionId>"}\n'
      '- "Muéveme la clase" (cannot tell which candidate) → '
      '{"intent":"ambiguous","action":"reschedule"}';

  static const String _systemPrompt =
      'You are an intent classifier for a study mentor chat. $toolDescription\n'
      'Respond with ONLY the JSON object. No prose, no markdown fences.';

  @override
  Future<Result<MentorPlanningIntentDecision>> resolve({
    required String message,
    required List<MentorLessonCandidate> candidates,
    List<MentorTopicCandidate> topicCandidates = const [],
  }) async {
    final config = _llmService.config;
    if (!config.canUseProvider) {
      _logger.w(
        'Mentor planning intent resolution skipped: no API key configured',
      );
      return Result.failure(
        'Mentor planning intent resolution unavailable: no API key',
      );
    }

    final candidatesJson = jsonEncode(
      candidates.map((c) => c.toJson()).toList(),
    );
    final topicsJson = jsonEncode(
      topicCandidates.map((t) => t.toJson()).toList(),
    );
    final now = _now();
    final prompt =
        'Current local date and time: ${now.toIso8601String()} '
        '(ISO weekday ${now.weekday}, Monday = 1)\n'
        '\n'
        'Scheduled lesson candidates (JSON): $candidatesJson\n'
        '\n'
        'Schedule topic candidates (JSON, pick topicId only from here): '
        '$topicsJson\n'
        '\n'
        'Student message:\n'
        '"""\n$message\n"""';

    final result = await _llmService.chat(
      message: prompt,
      modelId: _modelId,
      systemPrompt: _systemPrompt,
      feature: 'mentor_planning_intent',
    );
    if (result.isFailure) {
      _logger.w('Mentor planning intent LLM call failed: ${result.error}');
      return Result.failure(result.error);
    }

    return _parseDecision(result.data ?? '', candidates, topicCandidates);
  }

  /// Parses and validates the model's structured decision. This is
  /// deterministic syntax work over LLM output (not over user text): fence
  /// stripping, JSON decoding, and range/membership validation.
  Result<MentorPlanningIntentDecision> _parseDecision(
    String raw,
    List<MentorLessonCandidate> candidates,
    List<MentorTopicCandidate> topicCandidates,
  ) {
    final text = _stripCodeFences(raw);
    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException catch (e) {
      _logger.w('Mentor planning intent output was not valid JSON', e);
      return Result.failure('Unparseable planning intent output');
    }
    if (decoded is! Map<String, dynamic>) {
      _logger.w('Mentor planning intent output was not a JSON object: $text');
      return Result.failure('Unexpected planning intent output shape');
    }

    final intentRaw = decoded['intent']?.toString().normalized ?? '';
    switch (intentRaw) {
      case 'no_match' || 'nomatch' || 'none':
        return Result.success(const MentorPlanningIntentDecision.noMatch());
      case 'ambiguous':
        return Result.success(
          MentorPlanningIntentDecision.ambiguous(
            _actionArg(decoded),
          ),
        );
      case 'schedule':
        final topicId = _stringArg(decoded, 'topicId');
        final topic = topicId == null
            ? null
            : topicCandidates.where((t) => t.topicId == topicId).firstOrNull;
        if (topic == null) {
          // The model named no topic or one that is not a candidate:
          // ambiguous schedule. Never invent a topic or fall back to a
          // default; the UI asks the student with a picker instead. The
          // stated duration is kept so the picker can preselect it.
          return Result.success(
            MentorPlanningIntentDecision(
              MentorPlanningIntent.ambiguous,
              ambiguousAction: MentorPlanningIntent.schedule,
              durationMinutes: _boundedIntArg(
                decoded,
                'durationMinutes',
                min: 1,
                max: 480,
              ),
              requestedTime: _futureTimeArg(decoded, 'startTime'),
            ),
          );
        }
        return Result.success(
          MentorPlanningIntentDecision(
            MentorPlanningIntent.schedule,
            topic: topic,
            durationMinutes: _boundedIntArg(
              decoded,
              'durationMinutes',
              min: 1,
              max: 480,
            ),
            requestedTime: _futureTimeArg(decoded, 'startTime'),
          ),
        );
      case 'plan':
        return Result.success(
          MentorPlanningIntentDecision(
            MentorPlanningIntent.plan,
            days: _boundedIntArg(decoded, 'days', min: 1, max: 365),
            goal: _stringArg(decoded, 'goal'),
          ),
        );
      case 'reschedule':
        final lessonId = _stringArg(decoded, 'lessonId');
        final knownIds = candidates.map((c) => c.sessionId).toSet();
        if (lessonId == null || !knownIds.contains(lessonId)) {
          // The model named a lesson that is not a candidate (or named
          // none): ambiguous. Never guess the first lesson.
          _logger.w(
            'Mentor reschedule intent named unknown lessonId '
            '"$lessonId"; treating as ambiguous',
          );
          return Result.success(const MentorPlanningIntentDecision.ambiguous());
        }
        return Result.success(
          MentorPlanningIntentDecision(
            MentorPlanningIntent.reschedule,
            lessonId: lessonId,
          ),
        );
      default:
        _logger.w(
          'Mentor planning intent output had unknown intent "$intentRaw"',
        );
        return Result.failure('Unknown planning intent "$intentRaw"');
    }
  }

  static String _stripCodeFences(String raw) {
    var text = raw.trim();
    if (text.startsWith('```')) {
      final firstNewline = text.indexOf('\n');
      text = firstNewline == -1 ? '' : text.substring(firstNewline + 1);
    }
    if (text.endsWith('```')) {
      text = text.substring(0, text.length - 3);
    }
    return text.trim();
  }

  static String? _stringArg(Map<String, dynamic> args, String key) {
    final value = args[key]?.toString().trim();
    return (value == null || value.isEmpty) ? null : value;
  }

  /// A future date with a time of day, else null: a bare date or a past time
  /// is dropped so the caller falls back to the next free slot (#663).
  DateTime? _futureTimeArg(Map<String, dynamic> args, String key) {
    final raw = _stringArg(args, key);
    if (raw == null || !raw.contains(':')) return null;
    final value = DateTime.tryParse(raw)?.toLocal();
    if (value == null || !value.isAfter(_now())) return null;
    return value;
  }

  /// Which planning action an `ambiguous` answer was about, when the model
  /// said so. Unknown/absent actions stay null (generic clarification).
  static MentorPlanningIntent? _actionArg(Map<String, dynamic> args) {
    switch (args['action']?.toString().normalized) {
      case 'schedule':
        return MentorPlanningIntent.schedule;
      case 'reschedule':
        return MentorPlanningIntent.reschedule;
      default:
        return null;
    }
  }

  /// Parses an integer argument (LLMs emit numbers as strings despite the
  /// schema) and returns null when absent, unparseable, or out of range —
  /// out-of-range values are dropped, never clamped into a guess.
  static int? _boundedIntArg(
    Map<String, dynamic> args,
    String key, {
    required int min,
    required int max,
  }) {
    final raw = args[key];
    if (raw == null) return null;
    final value = raw is num ? raw.toInt() : int.tryParse(raw.toString());
    if (value == null || value < min || value > max) return null;
    return value;
  }
}
