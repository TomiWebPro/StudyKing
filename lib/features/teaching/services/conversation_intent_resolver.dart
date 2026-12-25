import 'dart:convert';

import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm/llm_chat_service.dart';
import 'package:studyking/core/utils/llm_json.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

import 'conversation_phase.dart';

/// One intent the LLM may attribute to a message in a live tutoring
/// conversation.
///
/// These are the structured outcomes the tutor loop acts on. They replace the
/// former per-locale keyword tables in `conversation_manager.dart`: meaning is
/// decided by the model's tool call, never by substring matching over the
/// student's or tutor's text (AGENTS.md: "No Regex / Keyword Matching for User
/// Intent").
enum ConversationIntent {
  /// The student signals understanding or wants to move on.
  continueConversation,

  /// The student expresses confusion or asks for the explanation to change.
  confusion,

  /// The student explicitly asks for an exercise, practice problems or a quiz.
  exerciseRequest,

  /// The student asks the tutor to slow the lesson down.
  paceSlower,

  /// The student asks the tutor to speed the lesson up.
  paceFaster,

  /// The tutor's reply actually poses an exercise the student must answer.
  posesExercise,
}

/// Structured result of conversation-intent resolution.
///
/// This is the tool-call-shaped decision described in AGENTS.md: the LLM emits
/// the intents, and Dart code only validates the structured output (known
/// intent names, allowed for the speaker) — it never pattern-matches the
/// user's words.
class ConversationIntentDecision {
  /// Every intent the model attributed to the message.
  final Set<ConversationIntent> intents;

  /// True when the model could tell an intent may be present but could not
  /// decide which. Callers must treat this like [noMatch] (never guess), and
  /// may ask the student to clarify.
  final bool ambiguous;

  /// A validated index into the supplied syllabi, or -1 to clear focus.
  final int? syllabusIndex;

  const ConversationIntentDecision(this.intents, {this.ambiguous = false, this.syllabusIndex});

  /// Nothing was confidently attributed: the message flows on untouched.
  static const ConversationIntentDecision none =
      ConversationIntentDecision(<ConversationIntent>{});

  bool has(ConversationIntent intent) => intents.contains(intent);

  /// Whether the decision carries no actionable intent.
  bool get isNoMatch => intents.isEmpty && syllabusIndex == null && !ambiguous;

  @override
  String toString() =>
      'ConversationIntentDecision(intents: $intents, ambiguous: $ambiguous)';
}

/// Resolves the meaning of messages in a live tutoring conversation.
///
/// Implementations must decide from meaning (LLM judgement), never from
/// substring/keyword matching over the text.
abstract class ConversationIntentResolver {
  /// Classifies the student's latest [message].
  ///
  /// [phase] and [pendingExerciseQuestion] are context for the model: a reply
  /// that answers a pending exercise is an answer, not a request for a new
  /// exercise, even when it mentions exercise words.
  ///
  /// [previousTutorReply] folds the tutor-reply judgement into the same call
  /// (#3471): when it is given, the decision may also carry
  /// [ConversationIntent.posesExercise] if that reply actually posed an
  /// exercise. One LLM decision per turn instead of two.
  Future<Result<ConversationIntentDecision>> classifyStudentMessage({
    required String message,
    required ConversationPhase phase,
    String? pendingExerciseQuestion,
    String? previousTutorReply,
    String? currentSyllabusTitle,
    String localeName = 'en',
  });

  /// Classifies the tutor's latest [reply]: does it actually pose an exercise
  /// the student must answer (as opposed to merely mentioning practice)?
  ///
  /// Used by the bounded deferred retry (#3473) when the folded judgement in
  /// [classifyStudentMessage] could not be made.
  Future<Result<ConversationIntentDecision>> classifyTutorReply({
    required String reply,
    String localeName = 'en',
  });
}

/// LLM-backed [ConversationIntentResolver].
///
/// Sends the message (plus conversation context) to the model with an
/// MCP-style tool description for `resolve_conversation_intent` and parses the
/// structured JSON decision. Only deterministic syntax work happens locally:
/// fence stripping, JSON decoding, and validation against the known intent
/// names allowed for the speaker.
class LlmConversationIntentResolver implements ConversationIntentResolver {
  static final Logger _logger = const Logger('ConversationIntentResolver');

  final LlmService _llmService;
  final String _modelId;

  final List<String> syllabusTitles;

  LlmConversationIntentResolver({
    this.syllabusTitles = const [],
    required LlmService llmService,
    required String modelId,
  }) : _llmService = llmService,
       _modelId = modelId;

  /// Intents the model may return for a student message.
  static const Set<ConversationIntent> studentIntents = {
    ConversationIntent.continueConversation,
    ConversationIntent.confusion,
    ConversationIntent.exerciseRequest,
    ConversationIntent.paceSlower,
    ConversationIntent.paceFaster,
  };

  /// Intents the model may return for a tutor reply. Folded into the student
  /// classification (#3471) when the previous tutor reply is in context, so
  /// one LLM call decides both.
  static const Set<ConversationIntent> tutorIntents = {
    ConversationIntent.posesExercise,
  };

  /// MCP-style description of the decision the model must emit. Written for
  /// the model: what to match, what NOT to match (mentions, negations,
  /// hypotheticals, rhetorical questions), and the allowed values, so it
  /// works in any locale instead of only the ones someone remembered to
  /// enumerate.
  static const String toolDescription =
      'resolve_conversation_intent: Decide which intents the latest message '
      'in a live tutoring conversation expresses BY MEANING, and return ONLY '
      'a JSON object with keys "intents" (array of strings), "ambiguous" '
      '(boolean) and, only when applicable, "syllabusIndex" (integer).\n'
      '\n'
      'Allowed intent values for a STUDENT message:\n'
      '- "continue": the student signals they understood or wants to move on '
      '("got it", "next", "entiendo", "sigue").\n'
      '- "confusion": the student says they do not understand, are lost, or '
      'want the explanation changed ("I don\'t get it", "no entiendo", '
      '"estoy perdido").\n'
      '- "exercise_request": the student explicitly asks for an exercise, '
      'practice problems, or a quiz ("give me an exercise", "dame ejercicios", '
      '"quiero practicar").\n'
      '- "pace_slower": the student asks the tutor to slow down ("this is too '
      'fast", "más despacio").\n'
      '- "pace_faster": the student asks the tutor to speed up ("too slow", '
      '"más rápido").\n'
      '\n'
      'Changing the active syllabus (only when available syllabi are listed '
      'in the request):\n'
      '- If the student explicitly asks to switch to, change to or use one '
      'of the listed syllabi ("switch to Math", "cambiar a Matemáticas"), '
      'set "syllabusIndex" to its zero-based index.\n'
      '- Set "syllabusIndex": -1 only when the student explicitly asks to '
      'clear the active syllabus or use all syllabi.\n'
      '- Never set it for a mere mention, a negation, a hypothetical, a '
      'question about a syllabus, or a target that is not listed ("I have a '
      'question about Math", "don\'t switch to Math", "what if I switched?" '
      '→ no "syllabusIndex").\n'
      '\n'
      'Allowed intent value for the PREVIOUS TUTOR REPLY or TUTOR reply '
      '(only when one is included in the prompt):\n'
      '- "poses_exercise": the tutor actually asks the student to solve or '
      'answer something (a concrete task or question addressed to the '
      'student).\n'
      '\n'
      'Do NOT emit an intent for:\n'
      '- Mere mentions: talking ABOUT a topic without asking for it ("I have '
      'a question about quiz formats", "me gusta practicar").\n'
      '- Negations and refusals: "I\'m not confused" → NO "confusion"; "this '
      'isn\'t too fast" → NO "pace_slower"; "I don\'t want a quiz right now" → '
      'NO "exercise_request"; "no quiero practicar" → NO "exercise_request".\n'
      '- Hypotheticals, past events, or questions about the topic itself.\n'
      '- Tutor teaching prose that merely mentions practice, or a rhetorical '
      'question ("Practice makes perfect, does that make sense?") → NO '
      '"poses_exercise". Only a real task directed at the student counts.\n'
      '- Words that merely contain another word as a substring. Meaning, not '
      'spelling, decides.\n'
      '\n'
      'If an intent may be present but you cannot decide which, set '
      '"ambiguous": true and leave "intents" empty. Never guess.\n'
      '\n'
      'Examples (student):\n'
      '- "I\'m not confused, keep going" → {"intents":["continue"]}\n'
      '- "I\'m confused about denominators" → {"intents":["confusion"]}\n'
      '- "Can you give me a quiz?" → {"intents":["exercise_request"]}\n'
      '- "This is too fast" → {"intents":["pace_slower"]}\n'
      '- "I don\'t want a quiz right now" → {"intents":[]}\n'
      '- "Hablemos de práctica" → {"intents":[]}\n'
      '- "cambiar a Matemáticas" (Matemáticas listed at index 1) → '
      '{"intents":[],"syllabusIndex":1}\n'
      '- "I have a question about Math" (Math listed) → {"intents":[]}\n'
      'Examples (tutor reply):\n'
      '- "Try this: solve 2x + 3 = 7" → {"intents":["poses_exercise"]}\n'
      '- "Practice makes perfect, does that make sense?" → {"intents":[]}';

  static const String _systemPrompt =
      'You are an intent classifier for a live tutoring conversation. '
      '$toolDescription\n'
      'Respond with ONLY the JSON object. No prose, no markdown fences.';

  @override
  Future<Result<ConversationIntentDecision>> classifyStudentMessage({
    required String message,
    required ConversationPhase phase,
    String? pendingExerciseQuestion,
    String? previousTutorReply,
    String? currentSyllabusTitle,
    String localeName = 'en',
  }) async {
    final guard = _unavailableResult();
    if (guard != null) return guard;

    final pending = pendingExerciseQuestion == null ||
            pendingExerciseQuestion.trim().isEmpty
        ? 'none'
        : '"""\n$pendingExerciseQuestion\n"""';
    final hasPreviousReply = previousTutorReply != null &&
        previousTutorReply.trim().isNotEmpty;
    final previous = hasPreviousReply
        ? 'Previous tutor reply (the student may be responding to it; also '
            'decide whether it posed an exercise):\n'
            '"""\n$previousTutorReply\n"""\n'
            '\n'
        : '';
    final currentSyllabus = currentSyllabusTitle == null
        ? 'none'
        : jsonEncode(currentSyllabusTitle);
    final syllabus = syllabusTitles.isEmpty ? '' :
        'Available syllabi (zero-based): ${jsonEncode(syllabusTitles)}. '
        'Current active syllabus: $currentSyllabus. '
        'Only for an explicit request to change active syllabus, include '
        'an integer "syllabusIndex" in the JSON (-1 to clear focus). Omit '
        'for mentions, negation, uncertainty or unknown targets.\n';
    final prompt = '${syllabus}Speaker: student\n'
        'Lesson phase: ${phase.name}\n'
        'Lesson locale: $localeName (the student may write in this language '
        'or any other)\n'
        'Pending exercise question awaiting an answer: $pending\n'
        '\n'
        '$previous'
        'If a pending exercise question is listed and the message attempts '
        'to answer it, do NOT emit "exercise_request" just because the answer '
        'mentions exercise words: it is an answer, not a request for a new '
        'exercise.\n'
        '\n'
        'Student message:\n'
        '"""\n$message\n"""';

    // poses_exercise is only allowed when there is a tutor reply to judge;
    // otherwise a model that volunteers it is ignored by _parseDecision.
    final allowed = hasPreviousReply
        ? <ConversationIntent>{...studentIntents, ...tutorIntents}
        : studentIntents;
    return _decide(prompt, allowed, 'student');
  }

  @override
  Future<Result<ConversationIntentDecision>> classifyTutorReply({
    required String reply,
    String localeName = 'en',
  }) async {
    final guard = _unavailableResult();
    if (guard != null) return guard;

    final prompt = 'Speaker: tutor\n'
        'Lesson locale: $localeName\n'
        '\n'
        'Tutor reply:\n'
        '"""\n$reply\n"""';

    return _decide(prompt, tutorIntents, 'tutor');
  }

  /// Returns a failure when the LLM cannot be called (no key for a hosted
  /// provider), so callers degrade to no-match instead of attempting a
  /// doomed request. Null means the call may proceed.
  Result<ConversationIntentDecision>? _unavailableResult() {
    final config = _llmService.config;
    if (config.apiKey.isEmpty && config.provider != LlmProvider.ollama) {
      _logger.w(
        'Conversation intent resolution skipped: no API key configured',
      );
      return Result.failure(
        'Conversation intent resolution unavailable: no API key',
      );
    }
    return null;
  }

  Future<Result<ConversationIntentDecision>> _decide(
    String prompt,
    Set<ConversationIntent> allowed,
    String speaker,
  ) async {
    final result = await _llmService.chat(
      message: prompt,
      modelId: _modelId,
      systemPrompt: _systemPrompt,
      feature: 'conversation_intent',
    );
    if (result.isFailure) {
      _logger.w(
        'Conversation intent LLM call failed for $speaker message: '
        '${result.error}',
      );
      return Result.failure(result.error);
    }
    return _parseDecision(result.data ?? '', allowed, speaker);
  }

  /// Parses and validates the model's structured decision. This is
  /// deterministic syntax work over LLM output (not over user text): shared
  /// JSON decoding via [LlmJson], then allowed-intent validation.
  Result<ConversationIntentDecision> _parseDecision(
    String raw,
    Set<ConversationIntent> allowed,
    String speaker,
  ) {
    final decoded = LlmJson.decodeObject(raw, context: 'conversation intent');
    if (decoded.isFailure) {
      _logger.w(
        'Conversation intent output was not a JSON object for $speaker '
        'message: ${decoded.error}',
      );
      return Result.failure('Unparseable conversation intent output');
    }

    final intents = <ConversationIntent>{};
    final rawIntents = decoded.data!['intents'];
    if (rawIntents is List) {
      for (final item in rawIntents) {
        final intent = _intentFromWire(item?.toString().normalized ?? '');
        if (intent == null) {
          _logger.w(
            'Conversation intent output had unknown intent "$item" for '
            '$speaker message; ignoring',
          );
          continue;
        }
        if (!allowed.contains(intent)) {
          _logger.w(
            'Conversation intent "$intent" is not allowed for a $speaker '
            'message; ignoring',
          );
          continue;
        }
        intents.add(intent);
      }
    } else if (rawIntents != null) {
      _logger.w(
        'Conversation intent "intents" field was not a list: $rawIntents',
      );
      return Result.failure('Unexpected conversation intent list shape');
    }

    final ambiguous = decoded.data!['ambiguous'] == true;
    return Result.success(
      ConversationIntentDecision(ambiguous ? {} : intents, ambiguous: ambiguous,
        syllabusIndex: _syllabusIndex(decoded.data!, speaker, ambiguous)),
    );
  }

  int? _syllabusIndex(Map<String, dynamic> data, String speaker, bool ambiguous) {
    final index = data['syllabusIndex'];
    if (speaker != 'student' || ambiguous || syllabusTitles.isEmpty ||
        data['intents'] is! List || index is! int || index < -1 || index >= syllabusTitles.length) {
      return null;
    }
    return index;
  }

  /// Maps the model's wire name to the enum. Unknown names stay null and are
  /// dropped by the caller (never coerced into a guess).
  static ConversationIntent? _intentFromWire(String raw) {
    switch (raw) {
      case 'continue':
        return ConversationIntent.continueConversation;
      case 'confusion':
        return ConversationIntent.confusion;
      case 'exercise_request':
        return ConversationIntent.exerciseRequest;
      case 'pace_slower':
        return ConversationIntent.paceSlower;
      case 'pace_faster':
        return ConversationIntent.paceFaster;
      case 'poses_exercise':
        return ConversationIntent.posesExercise;
      default:
        return null;
    }
  }
}
