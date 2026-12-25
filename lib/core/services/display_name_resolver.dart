import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';

/// Resolves persisted entity ids to human-readable display names for
/// user-facing text (notifications, nudge messages, cards).
///
/// Ids remain the identity used for targeting and navigation; only the
/// display text goes through this resolver. A successful lookup with no
/// matching entity returns `Result.success(null)` so callers can apply
/// their localized fallback instead of showing an internal id.
class DisplayNameResolver {
  static final Logger _logger = const Logger('DisplayNameResolver');

  final TopicRepository _topicRepository;

  DisplayNameResolver({required TopicRepository topicRepository})
      : _topicRepository = topicRepository;

  /// Title of the topic with [topicId], or `null` when it does not exist.
  ///
  /// A repository failure is propagated as a failed [Result], never
  /// collapsed into "not found".
  Future<Result<String?>> topicTitle(String topicId) async {
    final result = await _topicRepository.get(topicId);
    if (result.isFailure) {
      _logger.w('Failed to resolve topic title for "$topicId"', result.error);
      return Result.failure(result.error, errorKind: result.errorKind);
    }
    final title = result.data?.title;
    if (title == null || title.trim().isEmpty) {
      return Result.success(null);
    }
    return Result.success(title);
  }
}
