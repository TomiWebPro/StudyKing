class StudentProfileModel {
  final String studentId;

  final List<String> goals;

  final List<String> preferredMethods;

  final int? workloadLimitMinutesPerDay;

  final int? maxSessionMinutes;

  final List<String> commitments;

  final String? fatigueLevel;

  final DateTime updatedAt;

  final int summaryCount;

  StudentProfileModel({
    required this.studentId,
    this.goals = const [],
    this.preferredMethods = const [],
    this.workloadLimitMinutesPerDay,
    this.maxSessionMinutes,
    this.commitments = const [],
    this.fatigueLevel,
    DateTime? updatedAt,
    this.summaryCount = 0,
  }) : updatedAt = updatedAt ?? DateTime.now();

  factory StudentProfileModel.empty(String studentId) {
    return StudentProfileModel(studentId: studentId);
  }

  bool get isEmpty =>
      goals.isEmpty &&
      preferredMethods.isEmpty &&
      workloadLimitMinutesPerDay == null &&
      maxSessionMinutes == null &&
      commitments.isEmpty &&
      (fatigueLevel == null || fatigueLevel!.isEmpty);

  StudentProfileModel copyWith({
    List<String>? goals,
    List<String>? preferredMethods,
    int? Function()? workloadLimitMinutesPerDay,
    int? Function()? maxSessionMinutes,
    List<String>? commitments,
    String? Function()? fatigueLevel,
    DateTime? updatedAt,
    int? summaryCount,
  }) {
    return StudentProfileModel(
      studentId: studentId,
      goals: goals ?? this.goals,
      preferredMethods: preferredMethods ?? this.preferredMethods,
      workloadLimitMinutesPerDay: workloadLimitMinutesPerDay != null
          ? workloadLimitMinutesPerDay()
          : this.workloadLimitMinutesPerDay,
      maxSessionMinutes: maxSessionMinutes != null
          ? maxSessionMinutes()
          : this.maxSessionMinutes,
      commitments: commitments ?? this.commitments,
      fatigueLevel:
          fatigueLevel != null ? fatigueLevel() : this.fatigueLevel,
      updatedAt: updatedAt ?? DateTime.now(),
      summaryCount: summaryCount ?? this.summaryCount,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'studentId': studentId,
      'goals': goals,
      'preferredMethods': preferredMethods,
      'workloadLimitMinutesPerDay': workloadLimitMinutesPerDay,
      'maxSessionMinutes': maxSessionMinutes,
      'commitments': commitments,
      'fatigueLevel': fatigueLevel,
      'updatedAt': updatedAt.toIso8601String(),
      'summaryCount': summaryCount,
    };
  }

  factory StudentProfileModel.fromMap(Map<String, dynamic> map) {
    return StudentProfileModel(
      studentId: map['studentId'] as String? ?? '',
      goals: (map['goals'] as List?)?.whereType<String>().toList() ?? const [],
      preferredMethods:
          (map['preferredMethods'] as List?)?.whereType<String>().toList() ??
              const [],
      workloadLimitMinutesPerDay:
          (map['workloadLimitMinutesPerDay'] as num?)?.toInt(),
      maxSessionMinutes: (map['maxSessionMinutes'] as num?)?.toInt(),
      commitments:
          (map['commitments'] as List?)?.whereType<String>().toList() ??
              const [],
      fatigueLevel: map['fatigueLevel'] as String?,
      updatedAt: map['updatedAt'] != null
          ? DateTime.tryParse(map['updatedAt'] as String) ?? DateTime.now()
          : DateTime.now(),
      summaryCount: (map['summaryCount'] as num?)?.toInt() ?? 0,
    );
  }

  /// LLM-facing prompt block (invariant English per AGENTS.md).
  ///
  /// Returns null when the profile carries no signals so callers can omit
  /// the block and leave the prompt unchanged.
  String? toPromptBlock() {
    if (isEmpty) return null;
    final buffer = StringBuffer();
    buffer.writeln('Student profile (evolving, from past session summaries):');
    if (goals.isNotEmpty) {
      buffer.writeln('- Goals: ${goals.join('; ')}');
    }
    if (preferredMethods.isNotEmpty) {
      buffer.writeln('- Preferred methods: ${preferredMethods.join(', ')}');
    }
    if (workloadLimitMinutesPerDay != null) {
      buffer.writeln(
          '- Workload limit: $workloadLimitMinutesPerDay min/day max');
    }
    if (maxSessionMinutes != null) {
      buffer.writeln('- Preferred session length: $maxSessionMinutes min max');
    }
    if (commitments.isNotEmpty) {
      buffer.writeln('- Commitments: ${commitments.join('; ')}');
    }
    if (fatigueLevel != null && fatigueLevel!.isNotEmpty) {
      buffer.writeln('- Reported fatigue: $fatigueLevel');
    }
    return buffer.toString().trim();
  }
}
