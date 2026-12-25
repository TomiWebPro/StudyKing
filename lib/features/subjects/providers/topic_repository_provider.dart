import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/utils/logger.dart';

final _logger = const Logger('TopicRepositoryProvider');

final topicRepositoryProvider = Provider<TopicRepository>((ref) {
  return TopicRepository();
});

/// Topic id -> title, for surfaces that persist only topic ids (for
/// example [FocusSession.masteryChanges]) and need readable labels.
/// A failed read resolves to an empty map so callers keep the raw id.
final topicTitlesProvider = FutureProvider<Map<String, String>>((ref) async {
  final repository = ref.watch(topicRepositoryProvider);
  final result = await repository.getAll();
  if (result.isFailure || result.data == null) {
    _logger.w('Failed to load topic titles', result.error);
    return const {};
  }
  return {for (final topic in result.data!) topic.id: topic.title};
});
