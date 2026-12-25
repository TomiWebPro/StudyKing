import 'dart:convert';
import '../../../../core/services/llm_agent/agent_tool.dart';
import '../../../../core/utils/llm_json.dart';
import '../../../../core/utils/logger.dart';

enum LessonSectionType { explanation, exercise, review, summary, quiz }

class LessonSection {
  final String title;
  final int durationMinutes;
  final LessonSectionType type;

  const LessonSection({
    required this.title,
    required this.durationMinutes,
    required this.type,
  });

  Map<String, dynamic> toJson() => {
    'title': title,
    'duration': durationMinutes,
    'type': type.name,
  };

  factory LessonSection.fromJson(Map<String, dynamic> json) {
    return LessonSection(
      title: json['title'] as String? ?? '',
      // LLMs emit durations as integral doubles (10.0) or numeric strings;
      // the shared codec accepts every spelling the gate and tools accept,
      // and logs a raw value it replaces with the default (#2405, #2618).
      // `durationMinutes` is the legacy alias this PR's acceptance keeps.
      durationMinutes:
          LlmNum.intOrNull(json['duration'] ?? json['durationMinutes'],
                  field: 'duration') ??
              10,
      type: LessonSectionType.values.firstWhere(
        (t) => t.name == json['type'],
        orElse: () => LessonSectionType.explanation,
      ),
    );
  }
}

class LessonPlan {
  static final Logger _logger = const Logger('LessonPlan');

  final List<String> goals;
  final List<LessonSection> sections;
  final List<String> checkpoints;
  final int estimatedDifficulty;
  final int totalDurationMinutes;

  LessonPlan({
    required this.goals,
    required this.sections,
    required this.checkpoints,
    required this.estimatedDifficulty,
  }) : totalDurationMinutes = sections.fold(0, (sum, s) => sum + s.durationMinutes);

  static LessonPlan? fromJson(String json) {
    final decoded = LlmJson.decodeObject(json, context: 'LessonPlan.fromJson');
    if (decoded.isFailure) {
      // Explicit map-to-default with a log: the caller surfaces the fallback
      // reason to the student, so a malformed reply is never a silent plan.
      _logger.w('Dropped lesson plan: reply is not a JSON object. Raw: $json');
      return null;
    }
    final data = decoded.data!;
    try {
      final rawGoals = data['goals'];
      if (rawGoals is! List || rawGoals.isEmpty) {
        _logger.w('Dropped lesson plan: no goals. Raw: $json');
        return null;
      }
      final rawSections = data['sections'];
      if (rawSections is! List || rawSections.isEmpty) {
        _logger.w('Dropped lesson plan: no sections. Raw: $json');
        return null;
      }
      final sections = <LessonSection>[];
      for (final (index, raw) in rawSections.indexed) {
        if (raw is! Map<String, dynamic>) {
          _logger.w(
            'Dropped lesson plan: section $index is not an object ($raw). '
            'Raw: $json',
          );
          return null;
        }
        final section = LessonSection.fromJson(raw);
        if (section.durationMinutes <= 0) {
          _logger.w(
            'Dropped lesson plan: section $index has non-positive duration '
            '(${raw['duration']}). Raw: $json',
          );
          return null;
        }
        sections.add(section);
      }
      return LessonPlan(
        goals: List<String>.from(rawGoals),
        sections: sections,
        checkpoints: List<String>.from(data['checkpoints'] ?? []),
        estimatedDifficulty: AgentTool.intArg(data, 'estimatedDifficulty') ?? 3,
      );
    } catch (e) {
      _logger.w('Dropped lesson plan: failed to decode. Raw: $json', e);
      return null;
    }
  }

  static LessonPlan defaultPlan(
    int durationMinutes, {
    required String goal,
    required String introTitle,
    required String mainTitle,
    required String practiceTitle,
    required String checkpointStarted,
    required String checkpointCovered,
    required String checkpointCompleted,
  }) {
    // Split the requested duration proportionally so the sections sum to
    // it (a fixed 5+10 frame overran short sessions, e.g. 15 min -> 20).
    // Tiny/negative inputs clamp to 1 minute per section instead of
    // producing non-positive durations.
    final intro = (durationMinutes * 0.2).round().clamp(1, 5);
    final practice = (durationMinutes * 0.25).round().clamp(1, 10);
    final main = (durationMinutes - intro - practice).clamp(1, 120);
    return LessonPlan(
      goals: [goal],
      sections: [
        LessonSection(title: introTitle, durationMinutes: intro, type: LessonSectionType.explanation),
        LessonSection(title: mainTitle, durationMinutes: main, type: LessonSectionType.explanation),
        LessonSection(title: practiceTitle, durationMinutes: practice, type: LessonSectionType.exercise),
      ],
      checkpoints: [checkpointStarted, checkpointCovered, checkpointCompleted],
      estimatedDifficulty: 3,
    );
  }

  String toJsonString() => jsonEncode({
    'goals': goals,
    'sections': sections.map((s) => s.toJson()).toList(),
    'checkpoints': checkpoints,
    'estimatedDifficulty': estimatedDifficulty,
  });
}
