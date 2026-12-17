import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:uuid/uuid.dart';

/// One tolerant decoder for LLM-produced lesson blocks (architect redirect
/// on #1392): every field is coerced, every per-block error is logged with
/// its index, and valid blocks are salvaged instead of silently dropped.
///
/// Both the JSON decoder and the marker-text fallback of the lesson agent
/// route through this class so the two paths cannot drift apart.
class LessonBlockDecoder {
  LessonBlockDecoder._();

  static final Logger _logger = const Logger('LessonBlockDecoder');

  /// Decodes a list of raw block items for [subjectId].
  ///
  /// A malformed item is skipped with an index-tagged log; when every item is
  /// malformed the result is a failure, never a successful empty list. An
  /// empty input list is a success with no blocks.
  static Result<List<LessonBlock>> decodeItems(
    List<dynamic> items, {
    required String subjectId,
  }) {
    final blocks = <LessonBlock>[];
    final errors = <String>[];

    for (var index = 0; index < items.length; index++) {
      final result = decodeItem(
        items[index],
        subjectId: subjectId,
        index: index,
      );
      if (result.isSuccess) {
        blocks.add(result.data!);
      } else {
        errors.add('$index: ${result.error}');
      }
    }

    if (items.isNotEmpty && blocks.isEmpty) {
      return Result.failure(
        'all ${items.length} lesson block(s) were malformed '
        '(${errors.join('; ')})',
      );
    }
    return Result.success(blocks);
  }

  /// Decodes one raw [item] into a [LessonBlock], coercing every field.
  ///
  /// Returns a failure (and logs it with [index]) instead of throwing, so one
  /// badly typed block can never discard the rest of the lesson.
  static Result<LessonBlock> decodeItem(
    dynamic item, {
    required String subjectId,
    required int index,
    String lessonId = '',
  }) {
    if (item is! Map) {
      final error =
          'lesson block $index is ${item.runtimeType}, expected an object';
      _logger.w('Skipping malformed lesson block: $error');
      return Result.failure(error);
    }

    final typeStr = _coerceText(item['type']) ?? 'text';
    final type = LessonBlockType.values.firstWhere(
      (t) => t.name == typeStr.normalized,
      orElse: () => LessonBlockType.text,
    );

    return Result.success(
      LessonBlock(
        id: const Uuid().v4(),
        subjectId: subjectId,
        lessonId: lessonId,
        type: type,
        content: _coerceText(item['content']) ?? '',
        order: _coerceOrder(item['order']) ?? 0,
        // Keep the answer typed on the model: the LLM may name it either
        // answerKey or correctAnswer, and presentation reads
        // block.answerKey instead of re-parsing prose out of content (#2347).
        answerKey: _coerceText(item['answerKey'] ?? item['correctAnswer']) ?? '',
        options: _coerceOptions(item['options']),
      ),
    );
  }

  /// Coerces the LLM `options` field into a list of choice labels,
  /// preserving the lesson agent's policy: a JSON array of labels, a bare
  /// string tolerated as a single option, anything else means the producer
  /// declared no options.
  static List<String> _coerceOptions(dynamic value) {
    if (value is List) {
      return value
          .map((option) => option?.toString().trim() ?? '')
          .where((option) => option.isNotEmpty)
          .toList();
    }
    if (value is String && value.trim().isNotEmpty) {
      return [value.trim()];
    }
    return const [];
  }

  static String? _coerceText(dynamic value) {
    if (value == null) return null;
    return value is String ? value : value.toString();
  }

  static int? _coerceOrder(dynamic value) {
    if (value is num) return value.isFinite ? value.toInt() : null;
    if (value is String) {
      final parsed = int.tryParse(value) ?? double.tryParse(value);
      if (parsed is num && parsed.isFinite) return parsed.toInt();
    }
    return null;
  }
}
