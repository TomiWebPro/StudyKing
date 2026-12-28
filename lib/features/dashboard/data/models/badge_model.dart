import 'package:studyking/core/utils/localization_helpers.dart';
import 'package:studyking/l10n/generated/app_localizations_en.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/data/adapters/datetime_codec.dart';

@HiveType(typeId: 8)
class BadgeModel extends HiveObject {
  static final Logger _logger = const Logger('BadgeModel');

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

  /// The badge definition this row unlocked (`first_attempt`, ...).
  ///
  /// [id] is an opaque storage key: queries match on this typed field and
  /// never compose or parse the key. Rows written before this field existed
  /// only carry the legacy composite id, so the constructor backfills the
  /// definition id from it once (see [definitionIdFrom]).
  @HiveField(8)
  final String definitionId;

  BadgeModel({
    required this.id,
    required this.studentId,
    required this.name,
    required this.description,
    this.iconName = 'emoji_events',
    this.category = 'general',
    DateTime? unlockedAt,
    this.criteria,
    String? definitionId,
  }) : definitionId = definitionId ?? definitionIdFrom(id, studentId),
       unlockedAt = unlockedAt ?? DateTime.now();

  /// Recovers the definition id from a pre-migration composite storage key
  /// (`'<definitionId>_<studentId>'`). Only the adapter/constructor use this;
  /// no query may.
  static String definitionIdFrom(String id, String studentId) {
    final suffix = '_$studentId';
    if (studentId.isNotEmpty &&
        id.endsWith(suffix) &&
        id.length > suffix.length) {
      return id.substring(0, id.length - suffix.length);
    }
    return id;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'definitionId': definitionId,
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
      definitionId: json['definitionId'] as String?,
      studentId: json['studentId'] as String,
      name: json['name'] as String,
      description: json['description'] as String,
      iconName: json['iconName'] as String? ?? 'emoji_events',
      category: json['category'] as String? ?? 'general',
      unlockedAt: unlockedAt ?? DateTimeCodec.unknown,
      criteria: json['criteria'] is Map
          ? Map<String, dynamic>.from(json['criteria'] as Map)
          : null,
    );
  }
}

/// Codec for the composite badge id `<definitionId>_<studentId>`.
///
/// A badge id is identity: [BadgeService] builds it, the badge repository
/// dedupes on it and backup/restore remaps it when a backup crosses student
/// accounts. Encoding, decoding and remapping live here so no consumer
/// re-derives the format with string surgery (#2877 string-encoded-identity).
///
/// Definition and student ids may themselves contain [separator]; callers
/// always know the student id, so it is matched as the authoritative suffix.
class BadgeIdCodec {
  const BadgeIdCodec._();

  static const separator = '_';

  /// The id of the badge for [definitionId] awarded to [studentId].
  static String encode(String definitionId, String studentId) =>
      '$definitionId$separator$studentId';

  /// Splits [id] into its definition and student parts, using [studentId] as
  /// the authoritative suffix. Returns null when [id] does not belong to
  /// [studentId] or carries no definition part.
  static ({String definitionId, String studentId})? decode(
    String id,
    String studentId,
  ) {
    final suffix = '$separator$studentId';
    if (!id.endsWith(suffix) || id.length <= suffix.length) return null;
    return (
      definitionId: id.substring(0, id.length - suffix.length),
      studentId: studentId,
    );
  }

  /// Whether [id] is a badge id belonging to [studentId].
  static bool belongsTo(String id, String studentId) =>
      id.endsWith('$separator$studentId');

  /// Rewrites the student part of [id] from [previousId] to [currentId].
  /// Ids that do not belong to [previousId] are returned unchanged.
  static String remapStudent(
    String id, {
    required String previousId,
    required String currentId,
  }) {
    if (previousId.isEmpty || previousId == currentId) return id;
    final suffix = '$separator$previousId';
    if (!id.endsWith(suffix)) return id;
    return '${id.substring(0, id.length - suffix.length)}$separator$currentId';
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
      // `accuracyExact` is the unrounded percentage; the rounded `accuracy`
      // turned a true 89.5% into 90 and unlocked the badge early (#1264).
      checkKey: 'accuracyExact',
      checkOperator: CheckOperator.greaterOrEqual,
      checkValue: 90,
      // One lucky answer is not 90% accuracy (#539).
      minAttempts: 20,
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
      // "A full week" means seven different days, not seven answers (#539).
      checkKey: 'activeDaysLast7',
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
  String get description =>
      _description ?? badgeDescription(id, AppLocalizationsEn());
  final String iconName;
  final String category;
  final String checkKey;
  final CheckOperator checkOperator;
  final num checkValue;

  /// Fewest attempts before the badge can unlock at all.
  final int minAttempts;

  const BadgeDefinition({
    required this.id,
    String? name,
    String? description,
    required this.iconName,
    required this.category,
    required this.checkKey,
    required this.checkOperator,
    required this.checkValue,
    this.minAttempts = 0,
  }) : _name = name,
       _description = description;

  bool isSatisfiedBy(Map<String, dynamic> stats) {
    final value = stats[checkKey];
    if (value == null) return false;
    if (minAttempts > 0 &&
        ((stats['totalAttempts'] as num?) ?? 0) < minAttempts) {
      return false;
    }

    final numValue = value is String ? num.tryParse(value) ?? 0 : value as num;

    return switch (checkOperator) {
      CheckOperator.greaterOrEqual => numValue >= checkValue,
      CheckOperator.greaterThan => numValue > checkValue,
      CheckOperator.lessOrEqual => numValue <= checkValue,
      CheckOperator.lessThan => numValue < checkValue,
    };
  }
}
