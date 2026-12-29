// ignore_for_file: unused_result
// Test setup: memory writes are seeded fixtures; their Result is asserted
// where the test cares about it, not on every seeding call.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/conversation_memory.dart';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';

class _FakeConversationRepository extends ConversationRepository {
  final List<ConversationMessage> _saved = [];
  final List<String> deletedIds = [];
  List<ConversationMessage>? getSessionMessagesResult;

  @override
  Future<Result<void>> saveMessage(ConversationMessage msg) async {
    _saved.add(msg);
    return Result.success(null);
  }

  @override
  Future<Result<List<ConversationMessage>>> getSessionMessages(String sessionId) async {
    return Result.success(getSessionMessagesResult ?? []);
  }

  @override
  Future<Result<void>> deleteMessage(String id) async {
    deletedIds.add(id);
    return Result.success(null);
  }
}

class _FailingConversationRepository extends ConversationRepository {
  final List<ConversationMessage> saveAttempts = [];

  @override
  Future<Result<void>> saveMessage(ConversationMessage msg) async {
    saveAttempts.add(msg);
    return Result.failure('Hive box not open');
  }

  @override
  Future<Result<List<ConversationMessage>>> getSessionMessages(String sessionId) async {
    return Result.success([]);
  }
}

class _FailingLoadRepository extends ConversationRepository {
  @override
  Future<Result<void>> saveMessage(ConversationMessage msg) async {
    return Result.success(null);
  }

  @override
  Future<Result<List<ConversationMessage>>> getSessionMessages(String sessionId) async {
    return Result.failure('load failed');
  }
}

/// Hand-written fake that mimics Hive's `put` semantics: saving a message
/// under an id that already exists overwrites the previous message, so
/// colliding ids silently lose the earlier message.
class _HiveConversationRepository extends ConversationRepository {
  final Map<String, ConversationMessage> _store = {};
  final List<String> deleteAttempts = [];
  final Set<String> failingDeleteIds = {};
  bool failAllDeletes = false;
  Duration deleteDelay = Duration.zero;

  @override
  Future<Result<void>> saveMessage(ConversationMessage msg) async {
    _store[msg.id] = msg;
    return Result.success(null);
  }

  @override
  Future<Result<List<ConversationMessage>>> getSessionMessages(String sessionId) async {
    final stored = _store.values
        .where((m) => m.sessionId == sessionId)
        .toList()
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return Result.success(stored);
  }

  @override
  Future<Result<void>> deleteMessage(String id) async {
    deleteAttempts.add(id);
    if (deleteDelay > Duration.zero) {
      await Future<void>.delayed(deleteDelay);
    }
    if (failAllDeletes || failingDeleteIds.contains(id)) {
      return Result.failure('delete failed for $id');
    }
    _store.remove(id);
    return Result.success(null);
  }

  int get storedMessageCount => _store.length;
}

ConversationMessage _storedMessage(
  String id, {
  String sessionId = 'sess1',
  DateTime? timestamp,
  String? content,
}) {
  return ConversationMessage(
    id: id,
    sessionId: sessionId,
    role: MessageRole.student,
    type: MessageType.text,
    content: content ?? 'content $id',
    timestamp: timestamp ?? DateTime(2026, 1, 1),
  );
}

void main() {
  group('ConversationMemory', () {
    test('starts with empty messages', () {
      final memory = ConversationMemory();
      expect(memory.messages, isEmpty);
      expect(memory.getHistory(), isEmpty);
    });

    test('addUserMessage adds message with student role', () async {
      final memory = ConversationMemory();
      await memory.addUserMessage('Hello');
      expect(memory.messages, hasLength(1));
      expect(memory.messages.first.role, equals(MessageRole.student));
      expect(memory.messages.first.content, equals('Hello'));
    });

    test('addAssistantMessage adds message with tutor role', () async {
      final memory = ConversationMemory();
      await memory.addAssistantMessage('Hi there');
      expect(memory.messages, hasLength(1));
      expect(memory.messages.first.role, equals(MessageRole.tutor));
      expect(memory.messages.first.content, equals('Hi there'));
    });

    test('addSystemMessage adds message with system role', () async {
      final memory = ConversationMemory();
      await memory.addSystemMessage('System instruction');
      expect(memory.messages, hasLength(1));
      expect(memory.messages.first.role, equals(MessageRole.system));
      expect(memory.messages.first.content, equals('System instruction'));
    });

    test('addMessage with user role maps to student', () async {
      final memory = ConversationMemory();
      await memory.addMessage('user', 'user text');
      expect(memory.messages.first.role, equals(MessageRole.student));
    });

    test('addMessage with unknown role maps to student', () async {
      final memory = ConversationMemory();
      await memory.addMessage('unknown', 'text');
      expect(memory.messages.first.role, equals(MessageRole.student));
    });

    group('turn assembly (#2252)', () {
      test('persistTurnAndBuildHistory persists once and excludes the turn',
          () async {
        final memory = ConversationMemory();
        await memory.addAssistantMessage('earlier reply');

        final result = await ConversationMemory.persistTurnAndBuildHistory(
          memory,
          'current question',
        );

        expect(result.isSuccess, isTrue);
        expect(
          memory.messages.where((m) => m.content == 'current question'),
          hasLength(1),
        );
        final history = result.data!;
        expect(history.where((m) => m['role'] == 'user'), isEmpty);
        expect(history.last['role'], equals('assistant'));
      });

      test(
          'historyForRequest excludes by identity, not content, and keeps '
          'later system messages', () async {
        final memory = ConversationMemory();
        await memory.addUserMessage('same text');
        final turn = (await memory.addUserTurn('same text')).data!;
        await memory.addSystemMessage('evaluation result');

        final history = ConversationMemory.historyForRequest(
          memory,
          currentTurn: turn,
        );

        // The repeated text from the earlier turn stays; only the current
        // turn is removed.
        expect(
          history.where((m) => m['content'] == 'same text'),
          hasLength(1),
        );
        expect(
          history.where((m) => m['role'] == 'system'),
          hasLength(1),
        );
      });
    });

    test('getHistory returns a copy of messages', () async {
      final memory = ConversationMemory();
      await memory.addUserMessage('test');
      final history = memory.getHistory();
      expect(history, hasLength(1));
      history.clear();
      expect(memory.messages, hasLength(1));
    });

    test('clear removes all messages', () async {
      final memory = ConversationMemory();
      await memory.addUserMessage('a');
      await memory.addAssistantMessage('b');
      memory.clear();
      expect(memory.messages, isEmpty);
    });

    test('respects maxTurns and trims older messages', () async {
      final memory = ConversationMemory(maxTurns: 2);
      await memory.addUserMessage('msg1');
      await memory.addAssistantMessage('resp1');
      await memory.addUserMessage('msg2');
      await memory.addAssistantMessage('resp2');
      await memory.addUserMessage('msg3');
      // The truncation notice occupies a reserved slot, so the hard cap of
      // maxTurns * 2 is never exceeded (#1423).
      expect(memory.messages.length, equals(4));
      expect(memory.messages.first.content, equals('msg2'));
      expect(memory.messages.last.content, contains('trimmed'));
    });

    test('does not trim when under maxTurns', () async {
      final memory = ConversationMemory(maxTurns: 5);
      await memory.addUserMessage('a');
      await memory.addAssistantMessage('b');
      expect(memory.messages, hasLength(2));
    });

    test('getRecent returns last N turns', () async {
      final memory = ConversationMemory();
      await memory.addUserMessage('1');
      await memory.addAssistantMessage('r1');
      await memory.addUserMessage('2');
      await memory.addAssistantMessage('r2');
      await memory.addUserMessage('3');

      final recent = memory.getRecent(turns: 1);
      expect(recent, hasLength(2));
      expect(recent.first.content, equals('r2'));
    });

    test('getRecent returns all when less than requested', () async {
      final memory = ConversationMemory();
      await memory.addUserMessage('only');
      final recent = memory.getRecent(turns: 10);
      expect(recent, hasLength(1));
    });

    test('fromConversationMessages converts to list of maps', () {
      final messages = [
        ConversationMessage(
          id: '1',
          sessionId: 's1',
          role: MessageRole.student,
          type: MessageType.text,
          content: 'Hello',
          timestamp: DateTime.now(),
        ),
        ConversationMessage(
          id: '2',
          sessionId: 's1',
          role: MessageRole.tutor,
          type: MessageType.text,
          content: 'Hi',
          timestamp: DateTime.now(),
        ),
        ConversationMessage(
          id: '3',
          sessionId: 's1',
          role: MessageRole.system,
          type: MessageType.text,
          content: 'sys',
          isStreaming: true,
          timestamp: DateTime.now(),
        ),
      ];

      final result = ConversationMemory.fromConversationMessages(messages);
      expect(result, hasLength(2));
      expect(result[0]['role'], equals('user'));
      expect(result[1]['role'], equals('assistant'));
    });

    test('fromConversationMessages maps mentor role to assistant', () {
      final messages = [
        ConversationMessage(
          id: '1',
          sessionId: 's1',
          role: MessageRole.mentor,
          type: MessageType.text,
          content: 'mentor msg',
          timestamp: DateTime.now(),
        ),
      ];
      final result = ConversationMemory.fromConversationMessages(messages);
      expect(result.first['role'], equals('assistant'));
    });

    test('getHistory returns messages in order', () async {
      final memory = ConversationMemory();
      await memory.addUserMessage('first');
      await memory.addAssistantMessage('second');
      final history = memory.getHistory();
      expect(history[0].content, equals('first'));
      expect(history[1].content, equals('second'));
    });

    group('with sessionId and repository', () {
      test('generates id using sessionId prefix', () async {
        final memory = ConversationMemory(sessionId: 'abc123');
        await memory.addUserMessage('test');
        expect(memory.messages.first.id, startsWith('abc123_'));
      });

      test('generates id with mem prefix when no sessionId', () async {
        final memory = ConversationMemory();
        await memory.addUserMessage('test');
        expect(memory.messages.first.id, startsWith('mem_'));
      });

      test('persists message via repository', () async {
        final repo = _FakeConversationRepository();
        final memory = ConversationMemory(
          sessionId: 'sess1',
          repository: repo,
        );
        await memory.addUserMessage('persist me');
        expect(repo._saved, hasLength(1));
        expect(repo._saved.first.content, equals('persist me'));
      });

      test('does not persist when repository is null', () async {
        final memory = ConversationMemory(sessionId: 'sess1');
        final result = await memory.addUserMessage('no persist');
        // The null-repository guard keeps the write path a no-op instead of
        // throwing: the message still lands in memory and the call succeeds.
        expect(result.isSuccess, isTrue);
        expect(memory.messages, hasLength(1));
        expect(memory.messages.single.content, equals('no persist'));
      });

      test('persists summary message via repository', () async {
        final repo = _FakeConversationRepository();
        final summaries = <List<ConversationMessage>>[];
        Future<String?> summarizer(List<ConversationMessage> msgs) async {
          summaries.add(msgs);
          return 'Summary of ${msgs.length} messages';
        }

        final memory = ConversationMemory(
          maxTurns: 5,
          repository: repo,
          summarizer: summarizer,
        );

        for (var i = 0; i < 12; i++) {
          await memory.addUserMessage('msg$i');
        }

        expect(summaries, isNotEmpty);
        expect(
          repo._saved.any((m) => m.content.contains('[Earlier conversation summary]')),
          isTrue,
        );
      });
    });

    group('persistence failure handling', () {
      final originalDebugPrint = debugPrint;
      final logs = <String>[];

      setUp(() {
        logs.clear();
        debugPrint = (String? message, {int? wrapWidth}) {
          logs.add(message ?? '');
        };
      });

      tearDown(() {
        debugPrint = originalDebugPrint;
      });

      test('returns a failure and logs a warning when repository save fails', () async {
        final repo = _FailingConversationRepository();
        final memory = ConversationMemory(
          sessionId: 'sess1',
          repository: repo,
        );

        final result = await memory.addUserMessage('persist me');

        expect(result.isFailure, isTrue);
        expect(result.error, equals('Hive box not open'));
        expect(repo.saveAttempts, hasLength(1));
        expect(repo.saveAttempts.first.content, equals('persist me'));
        expect(
          logs.join('\n'),
          contains('Failed to persist conversation message'),
        );
      });

      test('keeps the message in memory when persistence fails', () async {
        final repo = _FailingConversationRepository();
        final memory = ConversationMemory(
          sessionId: 'sess1',
          repository: repo,
        );

        await memory.addUserMessage('still in memory');

        expect(memory.messages, hasLength(1));
        expect(memory.messages.first.content, equals('still in memory'));
      });

      test('does not log a persistence warning when save succeeds', () async {
        final repo = _FakeConversationRepository();
        final memory = ConversationMemory(
          sessionId: 'sess1',
          repository: repo,
        );

        await memory.addUserMessage('saved fine');

        expect(repo._saved, hasLength(1));
        expect(
          logs.where((l) => l.contains('Failed to persist')),
          isEmpty,
        );
      });
    });

    group('loadFromRepository', () {
      test('loads messages from repository', () async {
        final repo = _FakeConversationRepository();
        repo.getSessionMessagesResult = [
          ConversationMessage(
            id: 'm1',
            sessionId: 'sess1',
            role: MessageRole.student,
            type: MessageType.text,
            content: 'Hello',
            timestamp: DateTime.now(),
          ),
          ConversationMessage(
            id: 'm2',
            sessionId: 'sess1',
            role: MessageRole.tutor,
            type: MessageType.text,
            content: 'Hi there',
            timestamp: DateTime.now(),
          ),
        ];

        final memory = ConversationMemory(
          sessionId: 'sess1',
          repository: repo,
        );
        await memory.loadFromRepository();

        expect(memory.messages, hasLength(2));
        expect(memory.messages.first.content, equals('Hello'));
        expect(memory.messages.last.content, equals('Hi there'));
      });

      test('clears existing messages before loading', () async {
        final repo = _FakeConversationRepository();
        repo.getSessionMessagesResult = [
          ConversationMessage(
            id: 'm1',
            sessionId: 'sess1',
            role: MessageRole.student,
            type: MessageType.text,
            content: 'From repo',
            timestamp: DateTime.now(),
          ),
        ];

        final memory = ConversationMemory(
          sessionId: 'sess1',
          repository: repo,
        );
        await memory.addUserMessage('temp message');
        expect(memory.messages, hasLength(1));

        await memory.loadFromRepository();

        expect(memory.messages, hasLength(1));
        expect(memory.messages.first.content, equals('From repo'));
      });

      test('does nothing when sessionId is null', () async {
        final repo = _FakeConversationRepository();
        final memory = ConversationMemory(repository: repo);
        await memory.loadFromRepository();
        expect(memory.messages, isEmpty);
      });

      test('does nothing when repository is null', () async {
        final memory = ConversationMemory(sessionId: 'sess1');
        await memory.loadFromRepository();
        expect(memory.messages, isEmpty);
      });

      test('a failed load preserves the current history', () async {
        final memory = ConversationMemory(
          sessionId: 'sess1',
          repository: _FailingLoadRepository(),
          maxTurns: 500,
        );
        await memory.addUserMessage('keep me');

        await memory.loadFromRepository();

        expect(memory.messages, hasLength(1));
        expect(memory.messages.first.content, equals('keep me'));
      });

      test('a failed load logs the error', () async {
        final originalDebugPrint = debugPrint;
        final logs = <String>[];
        debugPrint = (String? message, {int? wrapWidth}) {
          logs.add(message ?? '');
        };
        try {
          final memory = ConversationMemory(
            sessionId: 'sess1',
            repository: _FailingLoadRepository(),
          );
          await memory.loadFromRepository();
        } finally {
          debugPrint = originalDebugPrint;
        }
        expect(
          logs.join('\n'),
          contains('Failed to load conversation messages'),
        );
      });
    });

    group('message id uniqueness', () {
      test('rapidly added messages get unique ids', () async {
        final memory = ConversationMemory(
          sessionId: 'sess1',
          maxTurns: 500,
        );
        for (var i = 0; i < 500; i++) {
          await memory.addAssistantMessage('msg$i');
        }
        final ids = memory.messages.map((m) => m.id).toList();
        expect(ids.toSet().length, ids.length);
      });

      test('same-millisecond messages all persist and reload', () async {
        final repo = _HiveConversationRepository();
        final memory = ConversationMemory(
          sessionId: 'sess1',
          repository: repo,
          maxTurns: 500,
        );
        // A tight loop makes several messages land in the same
        // millisecond. Without a uniqueness component in the id, the
        // earlier ones are overwritten under the same Hive key and are
        // gone after a reload.
        for (var i = 0; i < 500; i++) {
          await memory.addAssistantMessage('msg$i');
        }
        expect(repo.storedMessageCount, 500);

        await memory.loadFromRepository();
        expect(memory.messages, hasLength(500));
      });
    });

    group('summarization', () {
      test('compresses old messages when summarizer is provided', () async {
        final summaries = <List<ConversationMessage>>[];
        Future<String?> summarizer(List<ConversationMessage> msgs) async {
          summaries.add(msgs);
          return 'Summary of ${msgs.length} messages';
        }

        final memory = ConversationMemory(
          maxTurns: 10,
          summarizer: summarizer,
        );

        for (var i = 0; i < 16; i++) {
          await memory.addUserMessage('msg$i');
        }

        expect(summaries, isNotEmpty);
        expect(
          memory.messages.first.content,
          contains('Summary of'),
        );
        expect(
          memory.messages.first.content,
          contains('[Earlier conversation summary]'),
        );
      });

      test('skips compression when no summarizer provided', () async {
        final memory = ConversationMemory(maxTurns: 10);
        for (var i = 0; i < 20; i++) {
          await memory.addUserMessage('msg$i');
        }

        expect(
          memory.messages.any((m) => m.content.contains('Summary')),
          isFalse,
        );
      });

      test('compression fails gracefully on summarizer error', () async {
        Future<String?> summarizer(List<ConversationMessage> msgs) async {
          throw Exception('LLM unavailable');
        }

        final memory = ConversationMemory(
          maxTurns: 10,
          summarizer: summarizer,
        );

        for (var i = 0; i < 20; i++) {
          await memory.addUserMessage('msg$i');
        }

        expect(
          memory.messages.any((m) => m.content.contains('Summary')),
          isFalse,
        );
      });

      test('compression fails gracefully when summarizer returns null', () async {
        Future<String?> summarizer(List<ConversationMessage> msgs) async => null;

        final memory = ConversationMemory(
          maxTurns: 10,
          summarizer: summarizer,
        );

        for (var i = 0; i < 20; i++) {
          await memory.addUserMessage('msg$i');
        }

        expect(
          memory.messages.any((m) => m.content.contains('Summary')),
          isFalse,
        );
      });

      test('preserves recent messages after compression', () async {
        Future<String?> summarizer(List<ConversationMessage> msgs) async {
          return 'Compressed summary';
        }

        final memory = ConversationMemory(
          maxTurns: 10,
          summarizer: summarizer,
        );

        for (var i = 0; i < 16; i++) {
          await memory.addUserMessage('msg$i');
        }

        final recentContents = memory.messages
            .where((m) => m.role == MessageRole.student)
            .map((m) => m.content)
            .toList();

        expect(recentContents, contains('msg15'));
        expect(recentContents, contains('msg14'));
      });

      test('drop summarization preserves semantic content when compression fails', () async {
        var callCount = 0;
        Future<String?> summarizer(List<ConversationMessage> msgs) async {
          callCount++;
          if (callCount == 1) {
            return null;
          }
          return 'Summary of ${msgs.length} dropped messages';
        }

        final memory = ConversationMemory(
          maxTurns: 10,
          summarizer: summarizer,
        );

        for (var i = 0; i < 22; i++) {
          await memory.addUserMessage('msg$i');
        }

        expect(
          memory.messages.any((m) => m.content.contains('Summary of')),
          isTrue,
        );
        expect(
          memory.messages.any((m) => m.content.contains('[Earlier conversation summary]')),
          isTrue,
        );
      });

      test('drop summarization falls back to truncation when summarizer returns null on drop', () async {
        Future<String?> summarizer(List<ConversationMessage> msgs) async => null;

        final memory = ConversationMemory(
          maxTurns: 10,
          summarizer: summarizer,
        );

        for (var i = 0; i < 22; i++) {
          await memory.addUserMessage('msg$i');
        }

        expect(
          memory.messages.any((m) => m.content.contains('trimmed')),
          isTrue,
        );
      });

      test('summarized drop keeps the list at the hard cap', () async {
        final memory = ConversationMemory(
          maxTurns: 10,
          summarizer: (msgs) async => 'Summary of ${msgs.length} messages',
        );
        // A list already over the cap, as when history is loaded from
        // storage before the next message arrives.
        for (var i = 0; i < 21; i++) {
          memory.messages.add(
            ConversationMessage(
              id: 'm$i',
              sessionId: '',
              role: MessageRole.student,
              type: MessageType.text,
              content: 'msg$i',
              timestamp: DateTime.now(),
            ),
          );
        }

        await memory.addUserMessage('trigger');

        expect(memory.messages.length, equals(20));
        expect(
          memory.messages.first.content,
          contains('[Earlier conversation summary]'),
        );
      });

      test('a failing summarizer is called at most once per added message', () async {
        var calls = 0;
        Future<String?> summarizer(List<ConversationMessage> msgs) async {
          calls++;
          return null;
        }

        final memory = ConversationMemory(
          maxTurns: 10,
          summarizer: summarizer,
        );

        for (var i = 0; i < 21; i++) {
          await memory.addUserMessage('msg$i');
        }
        final callsAfterCap = calls;

        await memory.addUserMessage('one more');

        // Before the fix, the failed compression was immediately retried by
        // the drop path for an overlapping prefix: two calls per message.
        expect(calls - callsAfterCap, equals(1));
      });

      test('compression runs before hard-limit drop', () async {
        final summaries = <List<ConversationMessage>>[];

        Future<String?> summarizer(List<ConversationMessage> msgs) async {
          summaries.add(msgs);
          return 'Summary of ${msgs.length} messages';
        }

        final memory = ConversationMemory(
          maxTurns: 10,
          summarizer: summarizer,
        );

        for (var i = 0; i < 20; i++) {
          await memory.addUserMessage('msg$i');
        }

        expect(summaries, isNotEmpty);
        expect(
          memory.messages.first.content,
          contains('[Earlier conversation summary]'),
        );
        expect(
          memory.messages.length,
          lessThanOrEqualTo(20),
        );
      });

      test('reload after compression does not resurrect summarised messages (#404)',
          () async {
        final repo = _HiveConversationRepository();
        final summarised = <String>[];
        Future<String?> summarizer(List<ConversationMessage> msgs) async {
          summarised.addAll(msgs
              .where((m) => m.role != MessageRole.system)
              .map((m) => m.content));
          return 'Summary of ${msgs.length} messages';
        }

        ConversationMemory build() => ConversationMemory(
              maxTurns: 5,
              sessionId: 'sess-404',
              repository: repo,
              summarizer: summarizer,
            );

        final memory = build();
        for (var i = 0; i < 8; i++) {
          await memory.addUserMessage('msg$i');
        }
        expect(summarised, isNotEmpty);

        final reloaded = build();
        await reloaded.loadFromRepository();

        // The repository holds exactly what memory holds: no originals
        // that were folded into the summary come back.
        expect(
          reloaded.messages.map((m) => m.id).toSet(),
          memory.messages.map((m) => m.id).toSet(),
        );
        for (final content in summarised) {
          expect(reloaded.messages.where((m) => m.content == content), isEmpty,
              reason: '$content was summarised and must not reload');
        }
        // The summary never sorts after the messages it precedes.
        final summary = reloaded.messages.singleWhere(
            (m) => m.content.startsWith('[Earlier conversation summary]'));
        for (final m in reloaded.messages.where((m) => m != summary)) {
          expect(summary.timestamp.isAfter(m.timestamp), isFalse);
        }

        // Continuing after the reload never summarises an original twice.
        final firstPass = summarised.toSet();
        final firstPassCount = summarised.length;
        for (var i = 8; i < 14; i++) {
          await reloaded.addUserMessage('msg$i');
        }
        final secondPass = summarised.skip(firstPassCount).toSet();
        expect(secondPass, isNotEmpty);
        expect(secondPass.intersection(firstPass), isEmpty);
      });
    });

    group('repository trimming (#1677)', () {
      final originalDebugPrint = debugPrint;
      final logs = <String>[];

      setUp(() {
        logs.clear();
        debugPrint = (String? message, {int? wrapWidth}) {
          logs.add(message ?? '');
        };
      });

      tearDown(() {
        debugPrint = originalDebugPrint;
      });

      test('logs a warning when a trim delete fails', () async {
        final repo = _HiveConversationRepository();
        for (var i = 0; i < 6; i++) {
          await repo.saveMessage(
            _storedMessage('old$i', timestamp: DateTime(2026, 1, 1, 0, i)),
          );
        }
        repo.failingDeleteIds.add('old0');

        final memory = ConversationMemory(
          maxTurns: 2,
          sessionId: 'sess1',
          repository: repo,
        );
        await memory.addUserMessage('new');

        expect(repo.deleteAttempts, isNotEmpty);
        expect(
          logs.join('\n'),
          contains('Failed to delete conversation message old0'),
        );
        // The failure does not abort the remaining deletes.
        expect(repo.deleteAttempts, contains('old2'));
      });

      test('trim deletes are awaited before addMessage completes', () async {
        final repo = _HiveConversationRepository();
        for (var i = 0; i < 6; i++) {
          await repo.saveMessage(
            _storedMessage('old$i', timestamp: DateTime(2026, 1, 1, 0, i)),
          );
        }
        repo.deleteDelay = const Duration(milliseconds: 10);

        final memory = ConversationMemory(
          maxTurns: 2,
          sessionId: 'sess1',
          repository: repo,
        );
        await memory.addUserMessage('new');

        // maxTurns * 2 == 4; the trim writes must have completed by the time
        // addMessage returns.
        expect(repo.storedMessageCount, lessThanOrEqualTo(4));
      });
    });

    group('truncation notice (#1833)', () {
      test('shows the notice again after clear', () async {
        final memory = ConversationMemory(maxTurns: 2);

        for (var i = 0; i < 5; i++) {
          await memory.addUserMessage('m$i');
        }
        expect(
          memory.messages.where((m) => m.content.contains('trimmed')),
          hasLength(1),
        );

        memory.clear();
        for (var i = 0; i < 5; i++) {
          await memory.addUserMessage('n$i');
        }

        expect(
          memory.messages.where((m) => m.content.contains('trimmed')),
          hasLength(1),
        );
      });

      test('shows the notice again after loadFromRepository', () async {
        final repo = _FakeConversationRepository();
        final memory = ConversationMemory(
          maxTurns: 2,
          sessionId: 'sess1',
          repository: repo,
        );

        for (var i = 0; i < 5; i++) {
          await memory.addUserMessage('m$i');
        }
        expect(
          memory.messages.where((m) => m.content.contains('trimmed')),
          hasLength(1),
        );

        repo.getSessionMessagesResult = [];
        await memory.loadFromRepository();
        for (var i = 0; i < 5; i++) {
          await memory.addUserMessage('n$i');
        }

        expect(
          memory.messages.where((m) => m.content.contains('trimmed')),
          hasLength(1),
        );
      });
    });

    group('compression removes persisted originals (#1897)', () {
      final originalDebugPrint = debugPrint;
      final logs = <String>[];

      setUp(() {
        logs.clear();
        debugPrint = (String? message, {int? wrapWidth}) {
          logs.add(message ?? '');
        };
      });

      tearDown(() {
        debugPrint = originalDebugPrint;
      });

      test('compress then reload keeps the summary and not its originals',
          () async {
        final repo = _HiveConversationRepository();
        Future<String?> summarizer(List<ConversationMessage> msgs) async {
          return 'Summary of ${msgs.length} messages';
        }

        final memory = ConversationMemory(
          maxTurns: 5,
          sessionId: 'sess1',
          repository: repo,
          summarizer: summarizer,
        );

        for (var i = 0; i < 8; i++) {
          await memory.addUserMessage('msg$i');
        }
        await memory.loadFromRepository();

        expect(
          memory.messages
              .any((m) => m.content.contains('[Earlier conversation summary]')),
          isTrue,
        );
        for (final i in [0, 1, 2]) {
          expect(
            memory.messages.any((m) => m.content == 'msg$i'),
            isFalse,
            reason: 'msg$i was summarised and must not be reloaded',
          );
        }
        expect(memory.messages.any((m) => m.content == 'msg3'), isTrue);
      });

      test('logs failed deletes and keeps the in-memory summary', () async {
        final repo = _HiveConversationRepository()..failAllDeletes = true;
        Future<String?> summarizer(List<ConversationMessage> msgs) async {
          return 'Summary of ${msgs.length} messages';
        }

        final memory = ConversationMemory(
          maxTurns: 5,
          sessionId: 'sess1',
          repository: repo,
          summarizer: summarizer,
        );

        for (var i = 0; i < 8; i++) {
          await memory.addUserMessage('msg$i');
        }

        expect(
          logs.join('\n'),
          contains('Failed to delete conversation message'),
        );
        expect(
          memory.messages.first.content,
          contains('[Earlier conversation summary]'),
        );
        expect(memory.messages, hasLength(6));
      });
    });

    group('concurrent mutations (#2129)', () {
      test('discards a summary that resolves after clear', () async {
        final gate = Completer<void>();
        final memory = ConversationMemory(
          maxTurns: 2,
          summarizer: (msgs) async {
            await gate.future;
            return 'late summary';
          },
        );

        final f1 = memory.addUserMessage('a');
        final f2 = memory.addUserMessage('b');
        final f3 = memory.addUserMessage('c');
        await Future<void>.delayed(Duration.zero);

        memory.clear();
        gate.complete();

        final results = await Future.wait([f1, f2, f3]);
        expect(results.every((r) => r.isSuccess), isTrue);
        expect(memory.messages, isEmpty);
      });

      test('discards a summary when the list is reloaded during the await',
          () async {
        final gate = Completer<void>();
        final repo = _FakeConversationRepository();
        final memory = ConversationMemory(
          maxTurns: 2,
          sessionId: 'sess1',
          repository: repo,
          summarizer: (msgs) async {
            await gate.future;
            return 'late summary';
          },
        );

        await memory.addUserMessage('a');
        await memory.addUserMessage('b');
        final pending = memory.addUserMessage('c');
        await Future<void>.delayed(Duration.zero);

        repo.getSessionMessagesResult = [_storedMessage('x')];
        await memory.loadFromRepository();
        gate.complete();

        final result = await pending;
        expect(result.isSuccess, isTrue);
        expect(
          memory.messages.any((m) => m.content.contains('late summary')),
          isFalse,
        );
        expect(memory.messages.any((m) => m.id == 'x'), isTrue);
      });

      test('serialises overlapping addMessage calls', () async {
        final gate = Completer<void>();
        var activeSummarizers = 0;
        var maxActiveSummarizers = 0;

        Future<String?> summarizer(List<ConversationMessage> msgs) async {
          activeSummarizers++;
          if (activeSummarizers > maxActiveSummarizers) {
            maxActiveSummarizers = activeSummarizers;
          }
          await gate.future;
          activeSummarizers--;
          return 'Summary of ${msgs.length}';
        }

        final memory = ConversationMemory(
          maxTurns: 5,
          summarizer: summarizer,
        );
        for (var i = 0; i < 7; i++) {
          await memory.addUserMessage('m$i');
        }

        final f1 = memory.addUserMessage('m7');
        final f2 = memory.addUserMessage('m8');
        await Future<void>.delayed(Duration.zero);

        expect(maxActiveSummarizers, 1);
        gate.complete();
        await f1;
        await f2;
      });
    });
  });

  group('localized truncation notice (#408)', () {
    test('uses the injected notice instead of the English default', () async {
      const notice =
          'Historial de conversación recortado. Los mensajes anteriores ya no son visibles para la IA.';
      final memory = ConversationMemory(maxTurns: 2, truncationNotice: notice);

      for (var i = 0; i < 5; i++) {
        await memory.addUserMessage('m$i');
      }

      expect(memory.messages.where((m) => m.content == notice), hasLength(1));
      expect(
        memory.messages.where((m) => m.content.contains('Conversation history trimmed')),
        isEmpty,
      );
    });
  });
}
