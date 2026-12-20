import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/utils/time_utils.dart';

@HiveType(typeId: 35)
class StudentAvailabilityModel extends HiveObject {
  @HiveField(0)
  final String studentId;

  @HiveField(1)
  final List<int> preferredStudyDays;

  @HiveField(2)
  final int preferredStartHour;

  @HiveField(3)
  final int preferredEndHour;

  @HiveField(4)
  final int maxSessionsPerDay;

  @HiveField(5)
  final int defaultSessionDurationMinutes;

  @HiveField(6)
  final List<DateTime> blackoutDates;

  StudentAvailabilityModel({
    required this.studentId,
    this.preferredStudyDays = const [1, 2, 3, 4, 5, 6, 7],
    this.preferredStartHour = 9,
    this.preferredEndHour = 21,
    this.maxSessionsPerDay = 3,
    this.defaultSessionDurationMinutes = 30,
    this.blackoutDates = const [],
  });

  Map<String, dynamic> toJson() => {
    'studentId': studentId,
    'preferredStudyDays': preferredStudyDays,
    'preferredStartHour': preferredStartHour,
    'preferredEndHour': preferredEndHour,
    'maxSessionsPerDay': maxSessionsPerDay,
    'defaultSessionDurationMinutes': defaultSessionDurationMinutes,
    'blackoutDates': blackoutDates.map((d) => d.toIso8601String()).toList(),
  };

  factory StudentAvailabilityModel.fromJson(Map<String, dynamic> json) => StudentAvailabilityModel(
    studentId: json['studentId'] as String,
    preferredStudyDays: json['preferredStudyDays'] is List ? List<int>.from(json['preferredStudyDays'] as List) : const [1, 2, 3, 4, 5, 6, 7],
    preferredStartHour: json['preferredStartHour'] as int? ?? 9,
    preferredEndHour: json['preferredEndHour'] as int? ?? 21,
    maxSessionsPerDay: json['maxSessionsPerDay'] as int? ?? 3,
    defaultSessionDurationMinutes: json['defaultSessionDurationMinutes'] as int? ?? 30,
    blackoutDates: json['blackoutDates'] is List ? (json['blackoutDates'] as List).map((d) => DateTime.parse(d as String)).toList() : const [],
  );

  StudentAvailabilityModel copyWith({
    String? studentId,
    List<int>? preferredStudyDays,
    int? preferredStartHour,
    int? preferredEndHour,
    int? maxSessionsPerDay,
    int? defaultSessionDurationMinutes,
    List<DateTime>? blackoutDates,
  }) {
    return StudentAvailabilityModel(
      studentId: studentId ?? this.studentId,
      preferredStudyDays: preferredStudyDays ?? this.preferredStudyDays,
      preferredStartHour: preferredStartHour ?? this.preferredStartHour,
      preferredEndHour: preferredEndHour ?? this.preferredEndHour,
      maxSessionsPerDay: maxSessionsPerDay ?? this.maxSessionsPerDay,
      defaultSessionDurationMinutes: defaultSessionDurationMinutes ?? this.defaultSessionDurationMinutes,
      blackoutDates: blackoutDates ?? this.blackoutDates,
    );
  }

  bool isAvailableOn(DateTime date) {
    // Compare local calendar days: a blackout parsed from a UTC ISO string
    // (restore/import) must block the matching local day, not its UTC day.
    if (blackoutDates.any((b) => b.isSameLocalCalendarDay(date))) {
      return false;
    }
    return preferredStudyDays.contains(date.localCalendarDay.weekday);
  }

  int get preferredStudyHoursPerDay => preferredEndHour - preferredStartHour;
}
