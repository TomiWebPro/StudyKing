import 'dart:convert';

import 'package:hive_flutter/hive_flutter.dart';

@HiveType(typeId: 38)
class Flashcard extends HiveObject {
  @HiveField(0)
  final String id;

  @HiveField(1)
  final String sourceId;

  @HiveField(2)
  final String topicId;

  @HiveField(3)
  final String subjectId;

  @HiveField(4)
  final String front;

  @HiveField(5)
  final String back;

  @HiveField(6, defaultValue: [])
  final List<String> tags;

  @HiveField(7)
  final DateTime createdAt;

  @HiveField(8)
  DateTime updatedAt;

  /// Pre-#1666 card-global schedule. Retained only as the one-time
  /// migration source into [FlashcardReviewState]; review code never reads
  /// these fields. The migration clears them after a successful move.
  @Deprecated('Migration source only; review state lives in '
      'flashcard_review_states (see FlashcardReviewState).')
  @HiveField(9)
  final DateTime? nextReview;

  /// Pre-#1666 card-global mastery, migration source only.
  @Deprecated('Migration source only; see FlashcardReviewState.mastery.')
  @HiveField(10, defaultValue: 0)
  final double mastery;

  /// Pre-#1666 card-global SM-2 payload, migration source only.
  @Deprecated('Migration source only; see FlashcardReviewState.srDataJson.')
  @HiveField(11)
  final String? srDataJson;

  /// Intermediate per-student map written by early #1666 builds, keyed by
  /// student id. Migration source only: it is moved into the dedicated
  /// review-state box and cleared, never read for a review.
  @Deprecated('Migration source only; see flashcard_review_states.')
  @HiveField(12, defaultValue: {})
  final Map<String, String> reviewStatesByStudent;

  Flashcard({
    required this.id,
    required this.sourceId,
    required this.topicId,
    required this.subjectId,
    required this.front,
    required this.back,
    this.tags = const [],
    required this.createdAt,
    required this.updatedAt,
    this.nextReview,
    this.mastery = 0.0,
    this.srDataJson,
    this.reviewStatesByStudent = const {},
  });

  /// Whether this card still carries pre-#1666 review state that the
  /// one-time migration into the per-student box has to move.
  bool get hasLegacyReviewState =>
      nextReview != null ||
      srDataJson != null ||
      mastery != 0 ||
      reviewStatesByStudent.isNotEmpty;

  /// Returns this card with every legacy review-state field cleared. The
  /// card content is unchanged; the moved state lives in
  /// [FlashcardReviewState] records from now on.
  Flashcard withoutLegacyReviewState() => copyWith(
    clearNextReview: true,
    clearSrData: true,
    mastery: 0,
    reviewStatesByStudent: const {},
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'sourceId': sourceId,
    'topicId': topicId,
    'subjectId': subjectId,
    'front': front,
    'back': back,
    'tags': tags,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'nextReview': nextReview?.toIso8601String(),
    'mastery': mastery,
    'srDataJson': srDataJson,
    'reviewStatesByStudent': reviewStatesByStudent,
  };

  factory Flashcard.fromJson(Map<String, dynamic> json) => Flashcard(
    id: json['id'] as String? ?? '',
    sourceId: json['sourceId'] as String? ?? '',
    topicId: json['topicId'] as String? ?? '',
    subjectId: json['subjectId'] as String? ?? '',
    front: json['front'] as String? ?? '',
    back: json['back'] as String? ?? '',
    tags: List<String>.from(json['tags'] ?? []),
    createdAt: DateTime.parse(json['createdAt']),
    updatedAt: DateTime.parse(json['updatedAt']),
    nextReview: json['nextReview'] != null ? DateTime.tryParse(json['nextReview'] as String) : null,
    mastery: (json['mastery'] as num?)?.toDouble() ?? 0.0,
    srDataJson: json['srDataJson'] as String?,
    reviewStatesByStudent: (json['reviewStatesByStudent'] as Map?)
            ?.map((k, v) => MapEntry(k.toString(), v.toString())) ??
        const {},
  );

  Flashcard copyWith({
    String? id,
    String? sourceId,
    String? topicId,
    String? subjectId,
    String? front,
    String? back,
    List<String>? tags,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? nextReview,
    double? mastery,
    String? srDataJson,
    Map<String, String>? reviewStatesByStudent,
    bool clearSrData = false,
    bool clearNextReview = false,
  }) {
    return Flashcard(
      id: id ?? this.id,
      sourceId: sourceId ?? this.sourceId,
      topicId: topicId ?? this.topicId,
      subjectId: subjectId ?? this.subjectId,
      front: front ?? this.front,
      back: back ?? this.back,
      tags: tags ?? this.tags,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      nextReview: clearNextReview ? null : (nextReview ?? this.nextReview),
      mastery: mastery ?? this.mastery,
      srDataJson: clearSrData ? null : (srDataJson ?? this.srDataJson),
      reviewStatesByStudent:
          reviewStatesByStudent ?? this.reviewStatesByStudent,
    );
  }
}

/// Spaced-repetition state for one student reviewing one [Flashcard].
///
/// Keyed by student id + card id so a shared deck keeps one schedule and
/// mastery per student (#1666).
class FlashcardReviewState {
  final String studentId;
  final String cardId;
  final DateTime? nextReview;
  final double mastery;
  final String? srDataJson;
  final DateTime updatedAt;

  const FlashcardReviewState({
    required this.studentId,
    required this.cardId,
    this.nextReview,
    this.mastery = 0.0,
    this.srDataJson,
    required this.updatedAt,
  });

  /// The record's storage key: student id and card id, length-prefixed so no
  /// id content can make two different pairs collide.
  static String keyFor(String studentId, String cardId) =>
      '${studentId.length}:$studentId:$cardId';

  String get storageKey => keyFor(studentId, cardId);

  /// Re-keys a stored state after a backup restore remapped the student id.
  /// Keys that do not carry [previousId] are returned unchanged.
  static String remapStudentId(
    String storageKey, {
    required String previousId,
    required String currentId,
  }) {
    if (previousId == currentId || previousId.isEmpty) return storageKey;
    final separator = storageKey.indexOf(':');
    if (separator <= 0) return storageKey;
    final length = int.tryParse(storageKey.substring(0, separator));
    if (length == null || length != previousId.length) return storageKey;
    final rest = storageKey.substring(separator + 1);
    if (!rest.startsWith('$previousId:')) return storageKey;
    return keyFor(currentId, rest.substring(previousId.length + 1));
  }

  /// Decodes a persisted state payload filed under [studentId]/[cardId].
  ///
  /// The storage key is authoritative: ids embedded in an older payload
  /// never override the student and card the record was filed under.
  factory FlashcardReviewState.fromJson(
    String json, {
    required String studentId,
    required String cardId,
    required DateTime fallbackUpdatedAt,
  }) {
    final map = jsonDecode(json) as Map<String, dynamic>;
    final nextReview = map['nextReview'];
    final updatedAt = map['updatedAt'];
    return FlashcardReviewState(
      studentId: studentId,
      cardId: cardId,
      nextReview:
          nextReview is String ? DateTime.tryParse(nextReview) : null,
      mastery: (map['mastery'] as num?)?.toDouble() ?? 0.0,
      srDataJson: map['srDataJson'] as String?,
      updatedAt: updatedAt is String
          ? DateTime.tryParse(updatedAt) ?? fallbackUpdatedAt
          : fallbackUpdatedAt,
    );
  }

  /// Rebuilds a record from its backup JSON (restore path). Real backups
  /// always carry every field; missing ones degrade to safe defaults so one
  /// hand-edited record cannot abort the restore.
  factory FlashcardReviewState.fromBackup(Map<String, dynamic> map) {
    final nextReview = map['nextReview'];
    final updatedAt = map['updatedAt'];
    return FlashcardReviewState(
      studentId: map['studentId'] as String? ?? '',
      cardId: map['cardId'] as String? ?? '',
      nextReview: nextReview is String ? DateTime.tryParse(nextReview) : null,
      mastery: (map['mastery'] as num?)?.toDouble() ?? 0.0,
      srDataJson: map['srDataJson'] as String?,
      updatedAt: updatedAt is String
          ? DateTime.tryParse(updatedAt) ??
                DateTime.fromMillisecondsSinceEpoch(0)
          : DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  Map<String, dynamic> toJson() => {
    'studentId': studentId,
    'cardId': cardId,
    'nextReview': nextReview?.toIso8601String(),
    'mastery': mastery,
    'srDataJson': srDataJson,
    'updatedAt': updatedAt.toIso8601String(),
  };
}
