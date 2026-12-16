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

  /// Topic for a schedule request, as stated by the student.
  final String? topicTitle;

  /// Requested lesson length in minutes (1–480), or null when unspecified.
  final int? durationMinutes;

  /// Requested plan length in days, or null when unspecified.
  final int? days;

  /// Plan goal, as stated by the student.
  final String? goal;

  const MentorPlanningIntentDecision(
    this.intent, {
    this.lessonId,
    this.topicTitle,
    this.durationMinutes,
    this.days,
    this.goal,
  });

  const MentorPlanningIntentDecision.noMatch()
    : this(MentorPlanningIntent.noMatch);

  const MentorPlanningIntentDecision.ambiguous()
    : this(MentorPlanningIntent.ambiguous);
}

/// Resolves whether a mentor-chat message requests a planning action.
///
/// Implementations must decide from the message's meaning (LLM judgement),
/// never from substring/keyword matching over the student's text.
abstract class MentorPlanningIntentResolver {
  Future<Result<MentorPlanningIntentDecision>> resolve({
    required String message,
    required List<MentorLessonCandidate> candidates,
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

  LlmMentorPlanningIntentResolver({
    required LlmService llmService,
    required String modelId,
  }) : _llmService = llmService,
       _modelId = modelId;

  /// MCP-style description of the decision the model must emit. Written for
  /// the model: what to match, what NOT to match, and the allowed values, in
  /// any locale. Deliberately defines intent by meaning, not spelling — a
  /// verb appearing inside another word ("remove", "solicitar", "promover")
  /// says nothing about intent.
  static const String toolDescription =
      'resolve_mentor_planning_intent: Decide whether the student\'s latest '
      'message explicitly requests a planning action, and return ONLY a JSON '
      'object with keys: "intent", "lessonId", "topicTitle", '
      '"durationMinutes", "days", "goal".\n'
      '\n'
      'Allowed intent values:\n'
      '- "schedule": the student explicitly asks to book/schedule a NEW '
      'lesson. Fill "topicTitle" with the topic they named and '
      '"durationMinutes" when they state a length.\n'
      '- "reschedule": the student explicitly asks to MOVE an existing '
      'lesson to a different time. "lessonId" MUST be exactly one of the '
      'candidate sessionIds listed in the user message. If you cannot tell '
      'which candidate they mean, return "ambiguous" instead of guessing.\n'
      '- "plan": the student explicitly asks to create a study plan or '
      'roadmap. Fill "days" and "goal" (the subject/goal they named) when '
      'stated.\n'
      '- "no_match": no planning action is requested. This is the default.\n'
      '- "ambiguous": a planning action seems intended but the target '
      'lesson/topic cannot be resolved from the candidates.\n'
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
      '- "Schedule a calculus lesson for 30 minutes" → '
      '{"intent":"schedule","topicTitle":"calculus","durationMinutes":30}\n'
      '- "Can you remove the lesson tomorrow?" → {"intent":"no_match"}\n'
      '- "Quiero solicitar un plan de estudio" → {"intent":"plan"}\n'
      '- "No se te ocurra mover mi lección" → {"intent":"no_match"}\n'
      '- "Please move my calculus lesson to Thursday" (calculus is a '
      'candidate) → {"intent":"reschedule","lessonId":"<calculus sessionId>"}\n'
      '- "Muéveme la clase" (cannot tell which candidate) → '
      '{"intent":"ambiguous"}';

  static const String _systemPrompt =
      'You are an intent classifier for a study mentor chat. $toolDescription\n'
      'Respond with ONLY the JSON object. No prose, no markdown fences.';

  @override
  Future<Result<MentorPlanningIntentDecision>> resolve({
    required String message,
    required List<MentorLessonCandidate> candidates,
  }) async {
    final config = _llmService.config;
    if (config.apiKey.isEmpty && config.provider != LlmProvider.ollama) {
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
    final prompt =
        'Scheduled lesson candidates (JSON): $candidatesJson\n'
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

    return _parseDecision(result.data ?? '', candidates);
  }

  /// Parses and validates the model's structured decision. This is
  /// deterministic syntax work over LLM output (not over user text): fence
  /// stripping, JSON decoding, and range/membership validation.
  Result<MentorPlanningIntentDecision> _parseDecision(
    String raw,
    List<MentorLessonCandidate> candidates,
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
        return Result.success(const MentorPlanningIntentDecision.ambiguous());
      case 'schedule':
        final topicTitle = _stringArg(decoded, 'topicTitle');
        if (topicTitle == null) {
          // A schedule request without a resolvable topic is ambiguous —
          // never invent a topic or fall back to a default.
          return Result.success(const MentorPlanningIntentDecision.ambiguous());
        }
        return Result.success(
          MentorPlanningIntentDecision(
            MentorPlanningIntent.schedule,
            topicTitle: topicTitle,
            durationMinutes: _boundedIntArg(
              decoded,
              'durationMinutes',
              min: 1,
              max: 480,
            ),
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
