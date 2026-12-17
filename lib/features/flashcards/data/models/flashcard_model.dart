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

  @HiveField(9)
  final DateTime? nextReview;

  @HiveField(10, defaultValue: 0)
  final double mastery;

  @HiveField(11)
  final String? srDataJson;

  /// Per-student review state, keyed by student id and encoded as a
  /// [FlashcardReviewState] JSON string. Card content stays shared: one
  /// student's review must never move another student's due date (#1666).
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

  /// Review state for [studentId]. A student without their own record
  /// inherits the pre-#1666 card-global fields, so existing review history
  /// migrates without loss (the legacy state is never deleted).
  FlashcardReviewState reviewStateFor(String studentId) {
    if (studentId.isEmpty) return FlashcardReviewState.legacy(this);
    final raw = reviewStatesByStudent[studentId];
    if (raw == null) {
      return FlashcardReviewState.legacy(this, studentId: studentId);
    }
    return FlashcardReviewState.fromJson(
      raw,
      studentId: studentId,
      cardId: id,
      fallbackUpdatedAt: updatedAt,
    );
  }

  /// Returns this card with [state] applied. The anonymous (`''`) state is
  /// written to the legacy global fields so unscoped readers and data written
  /// before #1666 keep working unchanged.
  Flashcard withReviewState(FlashcardReviewState state) {
    if (state.studentId.isEmpty) {
      return copyWith(
        nextReview: state.nextReview,
        srDataJson: state.srDataJson,
        mastery: state.mastery,
        updatedAt: state.updatedAt,
      );
    }
    return copyWith(
      updatedAt: state.updatedAt,
      reviewStatesByStudent: {
        ...reviewStatesByStudent,
        state.studentId: jsonEncode(state.toJson()),
      },
    );
  }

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

  /// Seeds from the pre-#1666 card-global fields. Used as a read-time
  /// migration fallback: a student with no record of their own still sees the
  /// card's existing schedule instead of it being lost.
  factory FlashcardReviewState.legacy(Flashcard card, {String studentId = ''}) =>
      FlashcardReviewState(
        studentId: studentId,
        cardId: card.id,
        nextReview: card.nextReview,
        mastery: card.mastery,
        srDataJson: card.srDataJson,
        updatedAt: card.updatedAt,
      );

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
      studentId: map['studentId'] as String? ?? studentId,
      cardId: map['cardId'] as String? ?? cardId,
      nextReview:
          nextReview is String ? DateTime.tryParse(nextReview) : null,
      mastery: (map['mastery'] as num?)?.toDouble() ?? 0.0,
      srDataJson: map['srDataJson'] as String?,
      updatedAt: updatedAt is String
          ? DateTime.tryParse(updatedAt) ?? fallbackUpdatedAt
          : fallbackUpdatedAt,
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
