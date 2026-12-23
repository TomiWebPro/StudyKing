import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/long_term_memory.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

/// Agent tool that persists a durable fact about the student into long-term
/// memory, giving `LongTermMemory.rememberFact`/`storeStudentProfile` their
/// missing production writer (issue #2436).
///
/// The written fact is read back by [MentorContextBuilder] on the next context
/// rebuild: `wellbeing_fatigue_level` feeds the wellbeing line, and every fact
/// is also merged into the student profile block emitted by
/// `LongTermMemory.buildMemoryContext`.
///
/// Follows the callback-free tool pattern of [GetWeakTopicsTool]: the tool
/// talks to services directly, so a test can inject a [LongTermMemory] over a
/// hand-written fake store with no Hive I/O.
class RememberStudentFactTool extends AgentTool {
  static final Logger _logger = const Logger('RememberStudentFactTool');

  /// Facts that have a dedicated consumer in the mentor context.
  ///
  /// `wellbeing_fatigue_level` is the one key [MentorContextBuilder] reads
  /// directly; its values are rendered to the LLM as-is. Keys outside this map
  /// are still stored in the profile, but nothing renders them yet.
  static const Map<String, List<String>> knownFacts = {
    'wellbeing_fatigue_level': ['low', 'medium', 'high'],
    'preferred_study_time': ['morning', 'afternoon', 'evening', 'night'],
    'learning_style': ['visual', 'auditory', 'reading', 'kinesthetic'],
  };

  final LongTermMemory _memory;
  final StudentIdService _studentIdService;

  RememberStudentFactTool({
    required LongTermMemory memory,
    required StudentIdService studentIdService,
  })  : _memory = memory,
        _studentIdService = studentIdService;

  @override
  String get name => 'remember_student_fact';

  @override
  String get description =>
      'Remember a durable fact about the student in long-term memory so future '
      'mentor sessions can use it. Call this when the student states a lasting '
      'preference, habit, goal constraint or self-reported state that should '
      'still be true next week (e.g. "I study best in the morning", "I am '
      'exhausted lately", "I prefer short lessons"). Do NOT call it for '
      'one-off requests, questions about a topic, hypotheticals, negations, or '
      'anything that is only true for this message. Use exactly the key '
      '"wellbeing_fatigue_level" with value low, medium or high when the '
      'student reports tiredness or energy level — the mentor context renders '
      'that key as the wellbeing line. Other keys should be short snake_case '
      'names (e.g. preferred_study_time, learning_style).';

  @override
  Map<String, dynamic> get parameters => {
        'type': 'object',
        'properties': {
          'key': {
            'type': 'string',
            'description':
                'Short snake_case fact name. Use exactly '
                'wellbeing_fatigue_level for tiredness/energy so the wellbeing '
                'line picks it up. Known keys: '
                '${knownFacts.keys.join(', ')}.',
          },
          'value': {
            'type': 'string',
            'description':
                'The fact value. For wellbeing_fatigue_level use low, medium '
                'or high; for preferred_study_time use morning, afternoon, '
                'evening or night; for learning_style use visual, auditory, '
                'reading or kinesthetic.',
          },
        },
        'required': ['key', 'value'],
      };

  static const int _maxKeyLength = 64;
  static const int _maxValueLength = 200;

  /// Facts are replayed into later system prompts, and the model picks them
  /// from untrusted input, so their shape is restricted (#3899).
  static String? _rejectionReason(String key, String value) {
    if (key.length > _maxKeyLength || value.length > _maxValueLength) {
      return 'key is limited to $_maxKeyLength characters and value to '
          '$_maxValueLength';
    }
    if ('$key$value'.contains(RegExp(r'[\r\n]'))) {
      return 'key and value must be a single line';
    }
    if (key == 'wellbeing_fatigue_level' &&
        !const ['low', 'medium', 'high'].contains(value.toLowerCase())) {
      return 'wellbeing_fatigue_level must be low, medium or high';
    }
    return null;
  }

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final key = (args['key']?.toString() ?? '').normalized;
    final value = (args['value']?.toString() ?? '').trim();
    if (key.isEmpty || value.isEmpty) {
      _logger.w('remember_student_fact received an empty key or value');
      return AgentTool.errorPayload(
        tool: name,
        context: 'validating fact',
        error: 'key and value must be non-empty',
      );
    }

    final invalid = _rejectionReason(key, value);
    if (invalid != null) {
      _logger.w('remember_student_fact rejected a fact: $invalid');
      return AgentTool.errorPayload(
        tool: name,
        context: 'validating fact',
        error: invalid,
      );
    }

    final (:studentId, :error) = AgentTool.readStudentId(
      _studentIdService.getStudentId(),
      tool: name,
    );
    if (error != null) return error;
    final sid = studentId!;

    final initResult = await _memory.init();
    if (initResult.isFailure) {
      return AgentTool.errorPayload(
        tool: name,
        context: 'initialising long-term memory',
        error: initResult.error,
      );
    }

    final factResult = await _memory.rememberFact(sid, key, value);
    if (factResult.isFailure) {
      return AgentTool.errorPayload(
        tool: name,
        context: 'remembering fact',
        error: factResult.error,
      );
    }

    // Merge the same fact into the student profile so the profile block of
    // the next memory context carries it too (#2436).
    final profileResult = await _memory.storeStudentProfile(sid, {key: value});
    if (profileResult.isFailure) {
      return AgentTool.errorPayload(
        tool: name,
        context: 'storing student profile',
        error: profileResult.error,
      );
    }

    return {
      'success': true,
      'key': key,
      'value': value,
      'message': 'Remembered $key=$value for the student.',
    };
  }
}
