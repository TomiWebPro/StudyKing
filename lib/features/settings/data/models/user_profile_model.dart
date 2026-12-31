import 'package:studyking/core/data/legacy_type_5.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/adapters/adapter_decode_utils.dart';
import 'accessibility_preferences.dart';

part 'user_profile_model.g.dart';

@HiveType(typeId: 10)
class UserProfile extends HiveObject implements LegacyType5 {
  @HiveField(0)
  final String id;

  @HiveField(1)
  final String name;

  @HiveField(2)
  final String? studentId;

  @HiveField(3)
  final String? avatarIcon;

  @HiveField(4)
  final String? learningGoal;

  @HiveField(5)
  final String? preferredStudyTime;

  @HiveField(6)
  final bool notificationsEnabled;

  @HiveField(7)
  final String language;

  @HiveField(8)
  final AccessibilityPreferences? accessibilityPrefs;

  UserProfile({
    required this.id,
    required this.name,
    this.studentId,
    this.avatarIcon,
    this.learningGoal,
    this.preferredStudyTime,
    this.notificationsEnabled = true,
    // '' means "no language chosen yet" so first-launch device-locale
    // detection in main.dart can run instead of a baked-in 'en' default.
    this.language = '',
    this.accessibilityPrefs,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'studentId': studentId,
        'avatarIcon': avatarIcon,
        'learningGoal': learningGoal,
        'preferredStudyTime': preferredStudyTime,
        'notificationsEnabled': notificationsEnabled,
        'language': language,
        'accessibilityPrefs': accessibilityPrefs?.toJson(),
      };

  /// Type-guards an optional string field so one malformed value in a
  /// profile record or backup drops that field instead of aborting the
  /// whole restore with a [TypeError] (#1700).
  static String? _stringOrNull(Object? value) => value is String ? value : null;

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
        id: json['id'] is String ? json['id'] as String : '',
        name: json['name'] is String ? json['name'] as String : '',
        studentId: _stringOrNull(json['studentId']),
        avatarIcon: _stringOrNull(json['avatarIcon']),
        learningGoal: _stringOrNull(json['learningGoal']),
        preferredStudyTime: _stringOrNull(json['preferredStudyTime']),
        notificationsEnabled: json['notificationsEnabled'] is bool
            ? json['notificationsEnabled'] as bool
            : true,
        language: json['language'] is String ? json['language'] as String : '',
        accessibilityPrefs: json['accessibilityPrefs'] is Map
            ? AccessibilityPreferences.fromJson(
                json['accessibilityPrefs'] as Map<String, dynamic>)
            : null,
      );

  UserProfile copyWith({
    String? id,
    String? name,
    String? studentId,
    String? avatarIcon,
    String? learningGoal,
    String? preferredStudyTime,
    bool? notificationsEnabled,
    String? language,
    AccessibilityPreferences? accessibilityPrefs,
  }) {
    return UserProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      studentId: studentId ?? this.studentId,
      avatarIcon: avatarIcon ?? this.avatarIcon,
      learningGoal: learningGoal ?? this.learningGoal,
      preferredStudyTime: preferredStudyTime ?? this.preferredStudyTime,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      language: language ?? this.language,
      accessibilityPrefs: accessibilityPrefs ?? this.accessibilityPrefs,
    );
  }
}
