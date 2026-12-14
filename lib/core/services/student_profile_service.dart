import 'package:studyking/core/data/models/student_profile_model.dart';
import 'package:studyking/core/data/repositories/student_profile_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';

/// Evolves a structured [StudentProfileModel] from LongTermMemory session
/// summaries.
///
/// The writer is heuristic and deterministic (regex + keyword scan, no LLM):
/// it extracts goals, preferred methods, workload limits, commitments and
/// fatigue signals from free-text summaries and merges them into the
/// persisted profile. All public methods return [Result] and never throw;
/// parse failures degrade to "no change" so a malformed summary can never
/// break lesson or mentor flows.
class StudentProfileService {
  static final Logger _logger = const Logger('StudentProfileService');

  final StudentProfileRepository _repository;

  StudentProfileService({StudentProfileRepository? repository})
      : _repository = repository ?? StudentProfileRepository();

  Future<Result<void>> init() async {
    return _repository.init();
  }

  Future<Result<StudentProfileModel?>> getProfile(String studentId) async {
    return Result.capture(() async {
      final result = await _repository.getProfile(studentId);
      if (result.isFailure) {
        _logger.w('Failed to load student profile for $studentId',
            result.error);
        return null;
      }
      return result.data;
    }, context: 'StudentProfileService.getProfile');
  }

  /// Parses [summary] and merges any detected signals into the stored
  /// profile for [studentId].
  ///
  /// Empty summaries are a no-op that still returns the current profile.
  /// The stored `summaryCount` increments on every non-empty update so the
  /// evolution of the profile stays observable in tests and debugging.
  Future<Result<StudentProfileModel>> updateFromSummary({
    required String studentId,
    required String summary,
  }) async {
    return Result.capture(() async {
      final existingResult = await _repository.getProfile(studentId);
      final existing = existingResult.data ??
          StudentProfileModel.empty(studentId);

      if (summary.trim().isEmpty) {
        return existing;
      }

      final parsed = _parseSummary(summary);
      final merged = _merge(existing, parsed, studentId);

      final saveResult = await _repository.saveProfile(merged);
      if (saveResult.isFailure) {
        _logger.w('Failed to save evolved student profile for $studentId',
            saveResult.error);
        // Return the merged in-memory profile even when persistence fails
        // so callers can still inject the fresh signals into the prompt.
        return merged;
      }
      return merged;
    }, context: 'StudentProfileService.updateFromSummary');
  }

  /// Builds the LLM-facing prompt block for [profile].
  ///
  /// Returns success with null when the profile is null or empty so callers
  /// can omit the block without branching on failure.
  Result<String?> buildPromptBlock(StudentProfileModel? profile) {
    return Result.captureSync(
      () => profile?.toPromptBlock(),
      context: 'StudentProfileService.buildPromptBlock',
    );
  }

  /// Clears the stored profile for [studentId].
  Future<Result<void>> clearProfile(String studentId) async {
    return Result.capture(() async {
      final result = await _repository.clearProfile(studentId);
      if (result.isFailure) {
        _logger.w('Failed to clear student profile for $studentId',
            result.error);
      }
    }, context: 'StudentProfileService.clearProfile');
  }

  // Internal parsed-signal holder (not persisted directly).
  _ParsedSignals _parseSummary(String summary) {
    try {
      final normalized = summary.normalized;
      final goals = _extractGoals(summary, normalized);
      final methods = _extractMethods(normalized);
      final dailyLimit = _extractDailyLimit(normalized);
      final sessionLimit = _extractSessionLimit(normalized);
      final commitments = _extractCommitments(summary, normalized);
      final fatigue = _extractFatigue(normalized);
      return _ParsedSignals(
        goals: goals,
        preferredMethods: methods,
        workloadLimitMinutesPerDay: dailyLimit,
        maxSessionMinutes: sessionLimit,
        commitments: commitments,
        fatigueLevel: fatigue,
      );
    } catch (e) {
      _logger.w('Failed to parse student summary for profile signals', e);
      return const _ParsedSignals();
    }
  }

  StudentProfileModel _merge(
    StudentProfileModel existing,
    _ParsedSignals parsed,
    String studentId,
  ) {
    List<String> union(List<String> a, List<String> b, int cap) {
      final seen = <String>{};
      final out = <String>[];
      for (final item in [...a, ...b]) {
        final key = item.normalized;
        if (key.isEmpty) continue;
        if (seen.add(key)) out.add(item);
        if (out.length >= cap) break;
      }
      return out;
    }

    return StudentProfileModel(
      studentId: studentId,
      goals: union(existing.goals, parsed.goals, 5),
      preferredMethods:
          union(existing.preferredMethods, parsed.preferredMethods, 6),
      workloadLimitMinutesPerDay:
          parsed.workloadLimitMinutesPerDay ??
              existing.workloadLimitMinutesPerDay,
      maxSessionMinutes:
          parsed.maxSessionMinutes ?? existing.maxSessionMinutes,
      commitments: union(existing.commitments, parsed.commitments, 8),
      fatigueLevel: parsed.fatigueLevel ?? existing.fatigueLevel,
      updatedAt: DateTime.now(),
      summaryCount: existing.summaryCount + 1,
    );
  }

  List<String> _extractGoals(String original, String normalized) {
    final goals = <String>[];
    // Explicit goal statements, matched case-insensitively on the original
    // so the stored goal preserves the student's casing ("Organic
    // Chemistry", not "organic chemistry").
    final goalPatterns = [
      RegExp(r'my goal is ([^.\n]{4,120})', caseSensitive: false),
      RegExp(r'goal:\s*([^.\n]{4,120})', caseSensitive: false),
      RegExp(r'aims? to ([^.\n]{4,120})', caseSensitive: false),
      RegExp(r'wants? to learn ([^.\n]{4,120})', caseSensitive: false),
      RegExp(r'plans? to learn ([^.\n]{4,120})', caseSensitive: false),
      RegExp(r'learn (.+?) in (\d+)\s*days?', caseSensitive: false),
    ];
    for (final pattern in goalPatterns) {
      for (final match in pattern.allMatches(original)) {
        String candidate;
        if (match.groupCount >= 2 && match.group(2) != null) {
          // "learn X in N days" keeps both parts for context.
          candidate =
              'Learn ${match.group(1)!.trim()} in ${match.group(2)} days';
        } else {
          candidate = (match.group(1) ?? '').trim();
        }
        if (candidate.length < 4) continue;
        final trimmed = candidate.length > 120
            ? candidate.substring(0, 120).trim()
            : candidate;
        if (trimmed.isEmpty) continue;
        // Avoid adding a goal that is already covered (case-insensitive
        // substring) by an earlier goal from the same summary — e.g.
        // "my goal is to learn X in N days" matches both the first and the
        // "learn X in N days" pattern and must not produce two entries.
        final low = trimmed.normalized;
        final covered = goals.any((g) {
          final gl = g.normalized;
          return gl.contains(low) || low.contains(gl);
        });
        if (covered) continue;
        goals.add(trimmed);
        if (goals.length >= 5) return goals;
      }
    }
    // Fallback: sentences mentioning long-term plans ("180-day plan", "roadmap for ...").
    if (normalized.contains('180-day') ||
        normalized.contains('roadmap') ||
        normalized.contains('long-term goal')) {
      final sentence = _firstSentenceContaining(
          original, ['180-day', 'roadmap', 'long-term goal']);
      if (sentence != null && goals.length < 5) goals.add(sentence);
    }
    return goals;
  }

  List<String> _extractMethods(String normalized) {
    final methods = <String>[];
    if (normalized.contains('visual') ||
        normalized.contains('diagram') ||
        normalized.contains('chart')) {
      methods.add('visual');
    }
    if (normalized.contains('step-by-step') ||
        normalized.contains('step by step')) {
      methods.add('step-by-step');
    }
    if (normalized.contains('example')) {
      methods.add('examples');
    }
    if (normalized.contains('practice') || normalized.contains('exercise')) {
      methods.add('practice');
    }
    if (normalized.contains('analogy') || normalized.contains('analogies')) {
      methods.add('analogies');
    }
    if (normalized.contains('prefers text') ||
        normalized.contains('text explanation')) {
      methods.add('text');
    }
    return methods;
  }

  int? _extractDailyLimit(String normalized) {
    // "max 90 minutes per day", "only 2 hours per day", "daily cap 120 min".
    final patterns = [
      RegExp(r'max(?:imum)?\s*(\d+(?:\.\d+)?)\s*(hour|hr|minute|min)s?\s*(?:per day|a day|daily)'),
      RegExp(r'only\s*(\d+(?:\.\d+)?)\s*(hour|hr|minute|min)s?\s*(?:per day|a day|daily)'),
      RegExp(r'(\d+(?:\.\d+)?)\s*(hour|hr|minute|min)s?\s*(?:per day|a day|daily)\s*max'),
      RegExp(r'daily cap\s*(\d+(?:\.\d+)?)\s*(hour|hr|minute|min)s?'),
      RegExp(r'(\d+(?:\.\d+)?)\s*(hour|hr|minute|min)s?\s*(?:per day|a day|daily)'),
    ];
    for (final pattern in patterns) {
      final match = pattern.firstMatch(normalized);
      if (match != null) {
        final value = double.tryParse(match.group(1) ?? '');
        final unit = match.group(2) ?? 'min';
        if (value == null) continue;
        final minutes = unit.startsWith('hour') || unit == 'hr'
            ? (value * 60).round()
            : value.round();
        if (minutes >= 10 && minutes <= 960) return minutes;
      }
    }
    return null;
  }

  int? _extractSessionLimit(String normalized) {
    // "45-minute sessions", "max 30 min per session", "prefers 25 min sessions".
    final patterns = [
      RegExp(r'max\s*(\d+)\s*min(?:ute)?s?\s*(?:per|a)?\s*session'),
      RegExp(r'(\d+)\s*min(?:ute)?s?\s*session'),
      RegExp(r'prefers?\s*(\d+)\s*min(?:ute)?s?\s*session'),
    ];
    for (final pattern in patterns) {
      final match = pattern.firstMatch(normalized);
      if (match != null) {
        final minutes = int.tryParse(match.group(1) ?? '');
        if (minutes != null && minutes >= 5 && minutes <= 240) {
          return minutes;
        }
      }
    }
    return null;
  }

  List<String> _extractCommitments(String original, String normalized) {
    final commitments = <String>[];
    const markers = [
      'football',
      'exam',
      'busy',
      'unavailable',
      'commitment',
      'training',
      'work shift',
      'monday',
      'tuesday',
      'wednesday',
      'thursday',
      'friday',
      'saturday',
      'sunday',
    ];
    final lowerOriginal = original;
    // Split into sentences on . ! ? or newlines and keep ones with markers.
    final sentences = lowerOriginal.split(RegExp(r'[.\n!?]+'));
    for (final sentence in sentences) {
      final trimmed = sentence.trim();
      if (trimmed.length < 4 || trimmed.length > 140) continue;
      final low = trimmed.normalized;
      if (markers.any((m) => low.contains(m))) {
        commitments.add(trimmed);
        if (commitments.length >= 8) break;
      }
    }
    // De-dupe case-insensitively while preserving original casing.
    final seen = <String>{};
    return commitments
        .where((c) => seen.add(c.normalized))
        .take(8)
        .toList();
  }

  String? _extractFatigue(String normalized) {
    final fatiguePattern =
        RegExp(r'fatigue(?: level)?(?: is|:)?\s*(low|medium|high)');
    final match = fatiguePattern.firstMatch(normalized);
    if (match != null) return match.group(1);

    final reversed = RegExp(r'(low|medium|high)\s*fatigue').firstMatch(normalized);
    if (reversed != null) return reversed.group(1);

    if (normalized.contains('exhausted') ||
        normalized.contains('overworked') ||
        normalized.contains('burnout') ||
        normalized.contains('burnt out')) {
      return 'high';
    }
    if (normalized.contains('tired') || normalized.contains('stressed')) {
      return 'medium';
    }
    if (normalized.contains('energetic') ||
        normalized.contains('rested') ||
        normalized.contains('well-rested')) {
      return 'low';
    }
    return null;
  }

  String? _firstSentenceContaining(String original, List<String> keys) {
    final sentences = original.split(RegExp(r'[.\n!?]+'));
    for (final sentence in sentences) {
      final trimmed = sentence.trim();
      if (trimmed.isEmpty) continue;
      final low = trimmed.normalized;
      if (keys.any((k) => low.contains(k))) {
        return trimmed.length > 120
            ? trimmed.substring(0, 120).trim()
            : trimmed;
      }
    }
    return null;
  }
}

class _ParsedSignals {
  final List<String> goals;
  final List<String> preferredMethods;
  final int? workloadLimitMinutesPerDay;
  final int? maxSessionMinutes;
  final List<String> commitments;
  final String? fatigueLevel;

  const _ParsedSignals({
    this.goals = const [],
    this.preferredMethods = const [],
    this.workloadLimitMinutesPerDay,
    this.maxSessionMinutes,
    this.commitments = const [],
    this.fatigueLevel,
  });
}
