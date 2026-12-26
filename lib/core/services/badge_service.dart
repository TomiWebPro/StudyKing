import 'package:studyking/core/constants/notification_ids.dart';
import 'package:studyking/features/dashboard/data/repositories/badge_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/dashboard/data/models/badge_model.dart';
import 'package:studyking/core/utils/localization_helpers.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'notification_service.dart';

class BadgeService {
  static final Logger _logger = const Logger('BadgeService');
  final BadgeRepository _repository;
  final Future<Result<Map<String, dynamic>>> Function(String)? _getStats;
  final NotificationService _notificationService;
  AppLocalizations? _l10n;

  BadgeService({
    BadgeRepository? repository,
    Future<Result<Map<String, dynamic>>> Function(String)? getStats,
    NotificationService? notificationService,
    AppLocalizations? l10n,
  })  : _repository = repository ?? BadgeRepository(),
        _getStats = getStats,
        _notificationService = notificationService ?? NotificationService(),
        _l10n = l10n;

  void updateLocalization(AppLocalizations l10n) {
    _l10n = l10n;
  }

  /// Derives a stable, int32-bounded OS notification ID for a badge.
  ///
  /// Uses the same deterministic DJB2 string hash as
  /// `NotificationService.lessonReadyNotificationId` (not Dart's
  /// runtime-salted [String.hashCode], and never an epoch-millisecond
  /// timestamp, which exceeds the plugin's int32 range and is rejected by
  /// `validateId`). The hash is masked into the badge band (see
  /// [NotificationIds.badgeBase]) so every badge id stays in
  /// `[0, 0x7FFFFFFF]` and distinct badges get distinct ids.
  static int badgeNotificationId(String badgeId) {
    var hash = 5381;
    for (final c in badgeId.codeUnits) {
      hash = ((hash << 5) + hash + c) & NotificationIds.badgeHashMask;
    }
    return NotificationIds.badgeBase + hash;
  }

  Future<Result<List<BadgeModel>>> getBadges(String studentId) async {
    try {
      final opened = await _repository.init();
      if (opened.isFailure) return Result.failure(opened.error);
      final result = await _repository.getByStudent(studentId);
      if (result.isFailure) {
        _logger.w('getBadges failed for $studentId: ${result.error}');
        return Result.failure(result.error);
      }
      return Result.success(result.data!);
    } catch (e) {
      _logger.w('getBadges failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<BadgeModel>>> checkAndUnlockBadges(String studentId) async {
    try {
      final opened = await _repository.init();
      if (opened.isFailure) return Result.failure(opened.error);
      final statsResult = _getStats != null ? await _getStats(studentId) : null;
      if (statsResult != null && statsResult.isFailure) {
        _logger.w('getStats failed for $studentId: ${statsResult.error}');
      }
      final stats = statsResult != null && statsResult.isSuccess
          ? statsResult.data ?? <String, dynamic>{}
          : <String, dynamic>{};
      final existingResult = await _repository.getBadgeMap(studentId);
      if (existingResult.isFailure) {
        _logger.w('getBadgeMap failed for $studentId: ${existingResult.error}');
        return Result.failure(existingResult.error);
      }
      final existing = existingResult.data!;
      final newlyUnlocked = <BadgeModel>[];

      for (final definition in BadgeDefinitions.all) {
        if (existing.containsKey(BadgeIdCodec.encode(definition.id, studentId))) continue;

        if (definition.isSatisfiedBy(stats)) {
          final badge = BadgeModel(
            id: BadgeIdCodec.encode(definition.id, studentId),
            studentId: studentId,
            name: definition.name,
            description: definition.description,
            iconName: definition.iconName,
            category: definition.category,
            criteria: {
              'key': definition.checkKey,
              'value': definition.checkValue,
              'actual': stats[definition.checkKey],
            },
          );

          final createResult = await _repository.create(badge);
          if (createResult.isFailure) {
            _logger.w(
              'Failed to persist badge ${badge.id}: ${createResult.error}',
            );
            continue;
          }
          newlyUnlocked.add(badge);

          // Resolve the badge name/description through l10n so the
          // notification body is fully localized; fall back to the
          // English definitions when no localization is available yet.
          final l10n = _l10n;
          final unlockedName =
              l10n != null ? badgeName(definition.id, l10n) : definition.name;
          final unlockedDescription = l10n != null
              ? badgeDescription(definition.id, l10n)
              : definition.description;

          final notifResult = await _notificationService.showBadgeUnlocked(
            id: badgeNotificationId(badge.id),
            badgeName: unlockedName,
            badgeDescription: unlockedDescription,
          );
          if (notifResult.isFailure) {
            _logger.w('Failed to show badge notification: ${notifResult.error}');
          }
        }
      }

      return Result.success(newlyUnlocked);
    } catch (e) {
      _logger.w('checkAndUnlockBadges failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<bool>> hasBadge(String studentId, String badgeId) async {
    try {
      final opened = await _repository.init();
      if (opened.isFailure) return Result.failure(opened.error);
      final result = await _repository.hasBadge(studentId, badgeId);
      if (result.isFailure) {
        _logger.w('hasBadge failed for $studentId badge $badgeId: ${result.error}');
        return Result.failure(result.error);
      }
      return Result.success(result.data!);
    } catch (e) {
      _logger.w('hasBadge failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<int>> getBadgeCount(String studentId) async {
    try {
      final opened = await _repository.init();
      if (opened.isFailure) return Result.failure(opened.error);
      final result = await _repository.getBadgeCount(studentId);
      if (result.isFailure) {
        _logger.w('getBadgeCount failed for $studentId: ${result.error}');
        return Result.failure(result.error);
      }
      return Result.success(result.data!);
    } catch (e) {
      _logger.w('getBadgeCount failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<Map<String, List<BadgeModel>>>> getBadgesByCategory(
      String studentId) async {
    try {
      final badgesResult = await getBadges(studentId);
      if (badgesResult.isFailure) return Result.failure(badgesResult.error);
      final badges = badgesResult.data!;
      final categorized = <String, List<BadgeModel>>{};
      for (final badge in badges) {
        categorized.putIfAbsent(badge.category, () => []);
        categorized[badge.category]!.add(badge);
      }
      return Result.success(categorized);
    } catch (e) {
      _logger.w('getBadgesByCategory failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<List<BadgeDefinition>>> getLockedBadges(String studentId) async {
    try {
      final opened = await _repository.init();
      if (opened.isFailure) return Result.failure(opened.error);
      final existingResult = await _repository.getBadgeMap(studentId);
      if (existingResult.isFailure) {
        _logger.w('getLockedBadges failed for $studentId: ${existingResult.error}');
        return Result.failure(existingResult.error);
      }
      final existing = existingResult.data!;
      return Result.success(BadgeDefinitions.all
          .where((d) => !existing.containsKey(BadgeIdCodec.encode(d.id, studentId)))
          .toList());
    } catch (e) {
      _logger.w('getLockedBadges failed', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<Map<String, dynamic>>> getBadgeStats(String studentId) async {
    try {
      final badgesResult = await getBadges(studentId);
      if (badgesResult.isFailure) return Result.failure(badgesResult.error);
      final badges = badgesResult.data!;
      final allDefs = BadgeDefinitions.all;
      return Result.success({
        'total': allDefs.length,
        'unlocked': badges.length,
        'locked': allDefs.length - badges.length,
        'completionPercentage':
            allDefs.isEmpty ? 0.0 : badges.length / allDefs.length,
      });
    } catch (e) {
      _logger.w('getBadgeStats failed', e);
      return Result.failure(e.toString());
    }
  }
}
