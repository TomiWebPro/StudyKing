import 'package:studyking/core/data/hive_box_names.dart';
import 'package:studyking/core/data/repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';

/// Outcome of an [EngagementNudgeRepository.claimForDelivery] /
/// [EngagementNudgeRepository.holdForDelivery] call (#2880/#2881).
enum NudgeClaimStatus {
  /// The nudge was persisted/claimed; its notification may be shown now.
  claimed,

  /// Quiet hours: the nudge was persisted but not claimed, to deliver later.
  held,

  /// An identical nudge was already delivered today.
  alreadyDelivered,

  /// The failed nudge already spent its one allowed redelivery.
  retryExhausted,

  /// Another scheduler run holds an unexpired delivery claim on it.
  inProgress,

  /// The student's daily nudge budget is already spent.
  dailyCapReached,
}

/// Typed claim result so a caller cannot mistake a suppressed delivery for a
/// successful one. [nudge] is set only when [canDeliver] is true.
class NudgeDeliveryClaim {
  final NudgeClaimStatus status;
  final EngagementNudgeModel? nudge;

  const NudgeDeliveryClaim(this.status, {this.nudge});

  bool get canDeliver => status == NudgeClaimStatus.claimed;
}

class EngagementNudgeRepository extends Repository<EngagementNudgeModel> {
  static final Logger _logger = const Logger('EngagementNudgeRepository');

  /// Delivery attempts allowed for one persisted nudge: the first show plus
  /// exactly one redelivery after a failed show (#2880).
  static const int maxDeliveryAttempts = 2;

  /// How long a delivery claim blocks an overlapping scheduler run. Long
  /// enough to cover one OS show call, short enough that a crashed run does
  /// not suppress the nudge for the rest of the day.
  static const Duration deliveryClaimLease = Duration(minutes: 5);

  /// Serializes claims across every repository instance in this isolate: two
  /// overlapping scheduler runs share the Hive box, so an unserialized
  /// check-then-write would let both claim the same nudge and double-deliver.
  static Future<void> _claimChain = Future<void>.value();

  Future<T> _serialized<T>(Future<T> Function() action) {
    final result = _claimChain.then((_) => action());
    _claimChain = result.then<void>((_) {}, onError: (_, __) {});
    return result;
  }

  /// Maximum nudges persisted per student per calendar day (#1866). This
  /// repository is the single write path for every nudge writer (mentor
  /// wellbeing checks, engagement scheduler, settings "check now"), so
  /// enforcing the cap here makes all of them share one budget instead of
  /// each checking a stale count once per run and overshooting.
  static const int maxPerStudentPerDay = 5;

  EngagementNudgeRepository() : super(boxName: HiveBoxNames.engagementNudges);

  Future<void> init() async {
    await openBox(HiveBoxNames.engagementNudges);
  }

  /// Canonical idempotency key for one calendar day (#1865): the same
  /// (student, type, cause, discriminator) nudge must be recorded at most
  /// once per day no matter how often a check re-runs. The cause is the
  /// leading segment of the caller-minted id (`overwork_…`, `wellbeing_…`
  /// for late-night, `revision_…`, `streak_…`, `inactive_…`, `plan_…`,
  /// `missed_…`, `adp_…`), which distinguishes distinct causes that share
  /// a [EngagementNudgeModel.nudgeType]; topic/day-count discriminators
  /// keep legitimately distinct same-type nudges (e.g. revision per topic)
  /// apart.
  static String _dedupeKey(EngagementNudgeModel nudge) {
    final day = nudge.sentAt.dateOnly;
    final cause = nudge.id.split('_').first;
    return '${nudge.studentId}|${nudge.nudgeType}|'
        '${day.year}-${day.month}-${day.day}|$cause|'
        '${nudge.topicId ?? ''}|${nudge.dayCount ?? ''}';
  }

  /// Persists [nudge] unless an identical nudge was already recorded
  /// today or the student's daily budget is already spent. Both cases
  /// return a failure (callers already treat a failed create as "not
  /// persisted": no message/notification is shown), so a repeat check in
  /// the same day is a no-op instead of a duplicate record that also
  /// re-fires its notification.
  Future<Result<void>> create(EngagementNudgeModel nudge) async {
    try {
      final todaysForStudent = filterBy((n) => n.studentId, nudge.studentId)
          .where((n) => n.sentAt.isSameDay(nudge.sentAt))
          .toList();
      final key = _dedupeKey(nudge);
      final isDuplicate = todaysForStudent.any(
        (existing) => existing.id == nudge.id || _dedupeKey(existing) == key,
      );
      if (isDuplicate) {
        _logger.w(
          'Skipping duplicate nudge ${nudge.id} for student '
          '${nudge.studentId}: an identical nudge was already recorded '
          'on ${nudge.sentAt.dateOnly}',
        );
        return Result.failure(
          'Duplicate nudge for student ${nudge.studentId} on '
          '${nudge.sentAt.dateOnly}: already recorded today',
        );
      }
      if (todaysForStudent.length >= maxPerStudentPerDay) {
        _logger.w(
          'Skipping nudge ${nudge.id} for student ${nudge.studentId}: '
          'daily cap of $maxPerStudentPerDay nudges already reached',
        );
        return Result.failure(
          'Daily nudge cap of $maxPerStudentPerDay already reached for '
          'student ${nudge.studentId}',
        );
      }
      return await super.put(nudge.id, nudge);
    } catch (e) {
      _logger.w('Failed to create nudge ${nudge.id}', e);
      return Result.failure('Failed to create nudge: $e');
    }
  }

  /// Today's nudge that [nudge] would dedupe against, if any.
  EngagementNudgeModel? _todaysDuplicate(
    EngagementNudgeModel nudge,
    DateTime at,
  ) {
    final key = _dedupeKey(nudge);
    for (final existing
        in filterBy((n) => n.studentId, nudge.studentId)
            .where((n) => n.sentAt.isSameDay(at))) {
      if (existing.id == nudge.id || _dedupeKey(existing) == key) {
        return existing;
      }
    }
    return null;
  }

  /// Claims the right to deliver [nudge]'s OS notification (#2880).
  ///
  /// Persists the nudge as pending with a delivery marker, or reuses today's
  /// identical row: a delivered row is suppressed, a failed row may be
  /// redelivered exactly once, and a row claimed by an overlapping run within
  /// [deliveryClaimLease] is left to that run. The caller must follow a
  /// [NudgeClaimStatus.claimed] result with [markDelivered] or
  /// [markDeliveryFailed].
  Future<Result<NudgeDeliveryClaim>> claimForDelivery(
    EngagementNudgeModel nudge, {
    DateTime? now,
  }) {
    return _serialized(() async {
      try {
        final at = now ?? DateTime.now();
        final existing = _todaysDuplicate(nudge, at);
        if (existing != null) {
          return await _claimExisting(existing, at);
        }
        final todaysCount = filterBy((n) => n.studentId, nudge.studentId)
            .where((n) => n.sentAt.isSameDay(at))
            .length;
        if (todaysCount >= maxPerStudentPerDay) {
          _logger.w(
            'Skipping nudge ${nudge.id} for student ${nudge.studentId}: '
            'daily cap of $maxPerStudentPerDay nudges already reached',
          );
          return Result.success(
            const NudgeDeliveryClaim(NudgeClaimStatus.dailyCapReached),
          );
        }
        final row = nudge.copyWith(
          deliveryState: NudgeDeliveryState.pendingName,
          deliveryAttempts: 1,
          deliveryClaimedAt: at,
        );
        final putResult = await super.put(row.id, row);
        if (putResult.isFailure) {
          return Result.failure(putResult.error);
        }
        return Result.success(
          NudgeDeliveryClaim(NudgeClaimStatus.claimed, nudge: row),
        );
      } catch (e) {
        _logger.w('Failed to claim nudge for delivery', e);
        return Result.failure('Failed to claim nudge for delivery: $e');
      }
    });
  }

  Future<Result<NudgeDeliveryClaim>> _claimExisting(
    EngagementNudgeModel existing,
    DateTime at,
  ) async {
    final state = NudgeDeliveryState.fromName(existing.deliveryState);
    if (state == NudgeDeliveryState.delivered) {
      return Result.success(
        const NudgeDeliveryClaim(NudgeClaimStatus.alreadyDelivered),
      );
    }
    if (existing.deliveryAttempts >= maxDeliveryAttempts) {
      return Result.success(
        const NudgeDeliveryClaim(NudgeClaimStatus.retryExhausted),
      );
    }
    final claimedAt = existing.deliveryClaimedAt;
    if (claimedAt != null &&
        !at.isBefore(claimedAt) &&
        at.difference(claimedAt) < deliveryClaimLease) {
      return Result.success(
        const NudgeDeliveryClaim(NudgeClaimStatus.inProgress),
      );
    }
    final retried = existing.copyWith(
      deliveryState: NudgeDeliveryState.pendingName,
      deliveryAttempts: existing.deliveryAttempts + 1,
      deliveryClaimedAt: at,
    );
    final putResult = await super.put(existing.id, retried);
    if (putResult.isFailure) {
      return Result.failure(putResult.error);
    }
    return Result.success(
      NudgeDeliveryClaim(NudgeClaimStatus.claimed, nudge: retried),
    );
  }

  /// Persists [nudge] for later delivery without showing anything now
  /// (quiet hours, #2881). An identical row is reused; the daily cap still
  /// applies. The held row stays visible in the mentor nudge list and is
  /// claimed normally by the next check outside the quiet window.
  Future<Result<NudgeDeliveryClaim>> holdForDelivery(
    EngagementNudgeModel nudge, {
    DateTime? now,
  }) {
    return _serialized(() async {
      try {
        final at = now ?? DateTime.now();
        final existing = _todaysDuplicate(nudge, at);
        if (existing != null) {
          if (NudgeDeliveryState.fromName(existing.deliveryState) ==
              NudgeDeliveryState.delivered) {
            return Result.success(
              const NudgeDeliveryClaim(NudgeClaimStatus.alreadyDelivered),
            );
          }
          return Result.success(
            NudgeDeliveryClaim(NudgeClaimStatus.held, nudge: existing),
          );
        }
        final todaysCount = filterBy((n) => n.studentId, nudge.studentId)
            .where((n) => n.sentAt.isSameDay(at))
            .length;
        if (todaysCount >= maxPerStudentPerDay) {
          return Result.success(
            const NudgeDeliveryClaim(NudgeClaimStatus.dailyCapReached),
          );
        }
        final row = nudge.copyWith(
          deliveryState: NudgeDeliveryState.pendingName,
          deliveryAttempts: 0,
        );
        final putResult = await super.put(row.id, row);
        if (putResult.isFailure) {
          return Result.failure(putResult.error);
        }
        return Result.success(
          NudgeDeliveryClaim(NudgeClaimStatus.held, nudge: row),
        );
      } catch (e) {
        _logger.w('Failed to hold nudge for later delivery', e);
        return Result.failure('Failed to hold nudge for later delivery: $e');
      }
    });
  }

  /// Marks the claimed nudge [id] as successfully delivered, clearing the
  /// delivery marker so the per-day dedupe suppresses it as a duplicate.
  Future<Result<void>> markDelivered(String id, {DateTime? now}) async {
    try {
      final nudge = box.get(id);
      if (nudge == null) {
        return Result.success(null);
      }
      return await super.put(
        id,
        nudge.copyWith(
          deliveryState: NudgeDeliveryState.delivered.name,
          deliveredAt: now ?? DateTime.now(),
          clearDeliveryClaim: true,
        ),
      );
    } catch (e) {
      _logger.w('Failed to mark nudge $id delivered', e);
      return Result.failure('Failed to mark nudge delivered: $e');
    }
  }

  /// Marks the claimed nudge [id] as a failed delivery: it stays retryable
  /// exactly once (see [maxDeliveryAttempts]) and the claim is released.
  Future<Result<void>> markDeliveryFailed(String id) async {
    try {
      final nudge = box.get(id);
      if (nudge == null) {
        return Result.success(null);
      }
      return await super.put(
        id,
        nudge.copyWith(
          deliveryState: NudgeDeliveryState.failed.name,
          clearDeliveryClaim: true,
        ),
      );
    } catch (e) {
      _logger.w('Failed to mark nudge $id delivery failed', e);
      return Result.failure('Failed to mark nudge delivery failed: $e');
    }
  }

  Future<Result<List<EngagementNudgeModel>>> getByStudent(
      String studentId) async {
    return Result.capture(() async {
      final all = filterBy((n) => n.studentId, studentId)
        ..sort((a, b) => b.sentAt.compareTo(a.sentAt));
      return all;
    }, context: 'getByStudent');
  }

  Future<Result<List<EngagementNudgeModel>>> getRecentByStudent(
      String studentId, {int limit = 10}) async {
    try {
      final allResult = await getByStudent(studentId);
      if (allResult.isFailure) {
        return Result.failure(allResult.error);
      }
      return Result.success(allResult.data!.take(limit).toList());
    } catch (e) {
      _logger.w(e.toString(), e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<EngagementNudgeModel>>> getUnactedByStudent(
      String studentId) async {
    return Result.capture(() async {
      final byStudent = filterBy((n) => n.studentId, studentId);
      return byStudent.where((n) => !n.wasActedUpon).toList()
        ..sort((a, b) => b.sentAt.compareTo(a.sentAt));
    }, context: 'getUnactedByStudent');
  }

  Future<Result<void>> markActedUpon(String id) async {
    try {
      final nudge = box.get(id);
      if (nudge == null) {
        return Result.success(null);
      }
      final result = await super.put(
          id, nudge.copyWith(wasActedUpon: true, actedUponAt: DateTime.now()));
      if (result.isFailure) {
        _logger.w('Failed to mark nudge $id acted upon', result.error);
      }
      return result;
    } catch (e) {
      _logger.w('markActedUpon failed for nudge $id: $e', e);
      return Result.failure('markActedUpon failed: $e');
    }
  }

  Future<Result<int>> getTodayCount(String studentId) async {
    return Result.capture(() async {
      final today = DateTime.now();
      return filterBy((n) => n.studentId, studentId)
          .where((n) => n.sentAt.isSameDay(today))
          .length;
    }, context: 'getTodayCount');
  }

  Future<Result<List<EngagementNudgeModel>>> getByType(
      String studentId, String nudgeType) async {
    return Result.capture(() async {
      final byStudent = filterBy((n) => n.studentId, studentId);
      return byStudent.where((n) => n.nudgeType == nudgeType).toList()
        ..sort((a, b) => b.sentAt.compareTo(a.sentAt));
    }, context: 'getByType');
  }

  Future<Result<void>> deleteOld(int daysOld) async {
    try {
      final cutoff = DateTime.now().subtract(Duration(days: daysOld));
      final old = box.values.where((n) => n.sentAt.isBefore(cutoff)).toList();
      for (final n in old) {
        final result = await super.delete(n.id);
        if (result.isFailure) {
          _logger.w('Failed to delete old nudge ${n.id}', result.error);
          return result;
        }
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('deleteOld failed: $e', e);
      return Result.failure('deleteOld failed: $e');
    }
  }
}
