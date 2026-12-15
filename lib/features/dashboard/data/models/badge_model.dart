import 'package:studyking/core/utils/localization_helpers.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/utils/logger.dart';

@HiveType(typeId: 8)
class BadgeModel extends HiveObject {
  static final Logger _logger = const Logger('BadgeModel');

  /// Sentinel for a restored record whose persisted timestamp is absent:
  /// epoch, never the wall clock (which would show "unlocked now").
  static final DateTime unknownUnlockedAt =
      DateTime.fromMillisecondsSinceEpoch(0);

  @HiveField(0)
  final String id;

  @HiveField(1)
  final String studentId;

  @HiveField(2)
  final String name;

  @HiveField(3)
  final String description;

  @HiveField(4)
  final String iconName;

  @HiveField(5)
  final String category;

  @HiveField(6)
  final DateTime unlockedAt;

  @HiveField(7)
  final Map<String, dynamic>? criteria;

  BadgeModel({
    required this.id,
    required this.studentId,
    required this.name,
    required this.description,
    this.iconName = 'emoji_events',
    this.category = 'general',
    DateTime? unlockedAt,
    this.criteria,
  }) : unlockedAt = unlockedAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'studentId': studentId,
        'name': name,
        'description': description,
        'iconName': iconName,
        'category': category,
        'unlockedAt': unlockedAt.toIso8601String(),
        'criteria': criteria,
      };

  factory BadgeModel.fromJson(Map<String, dynamic> json) {
    final unlockedAt = json['unlockedAt'] != null
        ? DateTime.tryParse(json['unlockedAt'] as String)
        : null;
    if (unlockedAt == null) {
      _logger.w(
        'BadgeModel ${json['id']} is missing a valid unlockedAt; '
        'using epoch sentinel instead of current time',
      );
    }
    return BadgeModel(
      id: json['id'] as String,
      studentId: json['studentId'] as String,
      name: json['name'] as String,
      description: json['description'] as String,
      iconName: json['iconName'] as String? ?? 'emoji_events',
      category: json['category'] as String? ?? 'general',
      unlockedAt: unlockedAt ?? unknownUnlockedAt,
      criteria: json['criteria'] is Map ? Map<String, dynamic>.from(json['criteria'] as Map) : null,
    );
  }
}

class BadgeDefinitions {
  static const List<BadgeDefinition> all = [
    BadgeDefinition(
      id: 'first_attempt',
      iconName: 'emoji_events',
      category: 'milestone',
      checkKey: 'totalAttempts',
      checkOperator: CheckOperator.greaterOrEqual,
      checkValue: 1,
    ),
    BadgeDefinition(
      id: 'century',
      iconName: 'military_tech',
      category: 'milestone',
      checkKey: 'totalAttempts',
      checkOperator: CheckOperator.greaterOrEqual,
      checkValue: 100,
    ),
    BadgeDefinition(
      id: 'accuracy_gold',
      iconName: 'workspace_premium',
      category: 'performance',
      checkKey: 'accuracy',
      checkOperator: CheckOperator.greaterOrEqual,
      checkValue: 90,
    ),
    BadgeDefinition(
      id: 'daily_streak',
      iconName: 'local_fire_department',
      category: 'consistency',
      checkKey: 'dailyActivity',
      checkOperator: CheckOperator.greaterOrEqual,
      checkValue: 5,
    ),
    BadgeDefinition(
      id: 'ten_hours',
      iconName: 'schedule',
      category: 'milestone',
      checkKey: 'totalStudyTimeHours',
      checkOperator: CheckOperator.greaterOrEqual,
      checkValue: 10,
    ),
    BadgeDefinition(
      id: 'week_streak',
      iconName: 'calendar_month',
      category: 'consistency',
      checkKey: 'weeklyActivity',
      checkOperator: CheckOperator.greaterOrEqual,
      checkValue: 7,
    ),
  ];

  static final Logger _logger = const Logger('BadgeDefinition');

  static BadgeDefinition? getById(String id) {
    try {
      return all.firstWhere((b) => b.id == id);
    } catch (e) {
      _logger.w('Badge not found: $id', e);
      return null;
    }
  }
}

enum CheckOperator { greaterOrEqual, greaterThan, lessOrEqual, lessThan }

class BadgeDefinition {
  final String id;
  // Legacy storage and callers that have no BuildContext use the English catalog.
  final String? _name;
  final String? _description;
  String get name => _name ?? badgeName(id, AppLocalizationsEn());
  String get description => _description ?? badgeDescription(id, AppLocalizationsEn());
  final String iconName;
  final String category;
  final String checkKey;
  final CheckOperator checkOperator;
  final num checkValue;

  const BadgeDefinition({
    required this.id,
    String? name,
    String? description,
    required this.iconName,
    required this.category,
    required this.checkKey,
    required this.checkOperator,
    required this.checkValue,
  }) : _name = name, _description = description;

  bool isSatisfiedBy(Map<String, dynamic> stats) {
    final value = stats[checkKey];
    if (value == null) return false;

    final numValue = value is String ? num.tryParse(value) ?? 0 : value as num;

    return switch (checkOperator) {
      CheckOperator.greaterOrEqual => numValue >= checkValue,
      CheckOperator.greaterThan => numValue > checkValue,
      CheckOperator.lessOrEqual => numValue <= checkValue,
      CheckOperator.lessThan => numValue < checkValue,
    };
  }
}
