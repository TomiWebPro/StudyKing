import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/conversation_memory.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/result_extensions.dart';

/// A memory whose writes always fail, modelled on a closed Hive box.
class _FailingMemory extends ConversationMemory {
  static const _error = 'HiveError: Box has already been closed';

  @override
  Future<Result<ConversationMessage>> addMessage(String role, String content) async =>
      Result.failure(_error);
}

void main() {
  group('ResultVoidFutureX.logFailure', () {
    final logger = const Logger('ResultExtensionsTest');
    late List<String> logs;
    late DebugPrintCallback originalDebugPrint;

    setUp(() {
      logs = [];
      originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
    });

    tearDown(() => debugPrint = originalDebugPrint);

    test('does not log a successful write', () async {
      await Future<Result<void>>.value(
        Result.success(null),
      ).logFailure(logger, 'Failed to persist turn');
      expect(logs, isEmpty);
    });

    test('logs a failed write with its message and error', () async {
      await Future<Result<void>>.value(
        Result.failure('disk full'),
      ).logFailure(logger, 'Failed to persist turn');
      expect(logs, hasLength(1));
      expect(logs.single, contains('Failed to persist turn'));
      expect(logs.single, contains('disk full'));
    });

    test('a failing memory write is logged, never silently dropped', () async {
      final memory = _FailingMemory();
      await memory
          .addAssistantMessage('mentor reply')
          .logFailure(logger, 'Failed to persist mentor reply');
      expect(logs, hasLength(1));
      expect(logs.single, contains('Failed to persist mentor reply'));
      expect(logs.single, contains('Box has already been closed'));
    });
  });
}
