import 'dart:async';

import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';
import 'package:studyking/features/teaching/data/repositories/conversation_repository.dart';

/// Callback that summarises a batch of older messages into a single
/// compressed context string. Returns null if summarisation is not available.
typedef ConversationSummarizer = Future<String?> Function(
  List<ConversationMessage> messages,
);

class ConversationMemory {
  static final Logger _logger = const Logger('ConversationMemory');
  static const double _compressionThreshold = 0.8;

  final List<ConversationMessage> messages;
  final int maxTurns;
  final String? sessionId;
  final ConversationRepository? _repository;
  final ConversationSummarizer? _summarizer;
  bool _truncationNotified = false;
  int _idCounter = 0;

  ConversationMemory({
    this.maxTurns = 20,
    this.sessionId,
    ConversationRepository? repository,
    ConversationSummarizer? summarizer,
  })  : messages = [],
        _repository = repository,
        _summarizer = summarizer;

  Future<void> _trimRepository() async {
    final repo = _repository;
    final sid = sessionId;
    if (repo == null || sid == null) return;
    final result = await Result.capture(() async {
      final storedResult = await repo.getSessionMessages(sid);
      final stored = storedResult.data ?? [];
      if (stored.length > maxTurns * 2) {
        final toRemove = stored.sublist(0, stored.length - maxTurns * 2);
        for (final msg in toRemove) {
          await repo.deleteMessage(msg.id);
        }
      }
    }, context: '_trimRepository');
    if (result.isFailure) {
      _logger.w('Failed to trim repository: ${result.error}');
    }
  }

  Future<Result<ConversationMessage>> addMessage(String role, String content) async {
    return Result.capture(() async {
      final messageRole = switch (role) {
        'assistant' => MessageRole.tutor,
        'system' => MessageRole.system,
        _ => MessageRole.student,
      };
      final msg = ConversationMessage(
        // Counter suffix keeps ids unique for messages created within
        // the same millisecond; Hive `put` would otherwise silently
        // overwrite the earlier message under the same key.
        id: '${sessionId ?? 'mem'}_${DateTime.now().millisecondsSinceEpoch}_${_idCounter++}',
        sessionId: sessionId ?? '',
        role: messageRole,
        type: MessageType.text,
        content: content,
        timestamp: DateTime.now(),
      );
      messages.add(msg);

      final threshold = (maxTurns * 2 * _compressionThreshold).toInt();
      if (messages.length >= threshold) {
        await _compressOldMessages();
      }
      if (messages.length > maxTurns * 2) {
        await _dropOldestMessages();
      }

      await _persistMessage(msg);
      unawaited(_trimRepository());
      return msg;
    }, context: 'addMessage');
  }

  Future<void> _compressOldMessages() async {
    final summarizer = _summarizer;
    if (summarizer == null) return;

    final maxKeep = (maxTurns * 2 * 0.5).toInt();
    if (messages.length <= maxKeep) return;

    final countToSummarise = messages.length - maxKeep;
    final toSummarise = messages.sublist(0, countToSummarise);

    try {
      final summary = await summarizer(toSummarise);
      if (summary == null || summary.isEmpty) return;

      final summaryMsg = ConversationMessage(
        id: '${sessionId ?? 'mem'}_summary_${DateTime.now().millisecondsSinceEpoch}_${_idCounter++}',
        sessionId: sessionId ?? '',
        role: MessageRole.system,
        type: MessageType.system,
        content: '[Earlier conversation summary]\n$summary',
        timestamp: DateTime.now(),
      );

      messages.removeRange(0, countToSummarise);
      messages.insert(0, summaryMsg);
      await _persistMessage(summaryMsg);

      _logger.i('Compressed ${toSummarise.length} messages into summary');
    } catch (e) {
      _logger.w('Failed to compress messages: $e');
    }
  }

  Future<void> _dropOldestMessages() async {
    final kept = messages.length - maxTurns * 2;
    if (kept <= 0) return;

    final toDrop = messages.sublist(0, kept);

    final summary = await _summarizeBatch(toDrop);
    if (summary != null && summary.isNotEmpty) {
      final summaryMsg = ConversationMessage(
        id: '${sessionId ?? 'mem'}_drop_summary_${DateTime.now().millisecondsSinceEpoch}_${_idCounter++}',
        sessionId: sessionId ?? '',
        role: MessageRole.system,
        type: MessageType.system,
        content: '[Earlier conversation summary]\n$summary',
        timestamp: DateTime.now(),
      );
      messages.removeRange(0, kept);
      messages.insert(0, summaryMsg);
      await _persistMessage(summaryMsg);
      _logger.i('Summarised ${toDrop.length} dropped messages into summary');
    } else {
      messages.removeRange(0, kept);
      if (!_truncationNotified) {
        _truncationNotified = true;
        final truncMsg = ConversationMessage(
          id: '${sessionId ?? 'mem'}_trunc_${DateTime.now().millisecondsSinceEpoch}_${_idCounter++}',
          sessionId: sessionId ?? '',
          role: MessageRole.system,
          type: MessageType.system,
          content: 'Conversation history trimmed. Older messages are no longer visible to the AI.',
          timestamp: DateTime.now(),
        );
        messages.add(truncMsg);
        await _persistMessage(truncMsg);
      }
    }
  }

  Future<String?> _summarizeBatch(List<ConversationMessage> messages) async {
    final summarizer = _summarizer;
    if (summarizer == null) return null;
    try {
      return await summarizer(messages);
    } catch (e) {
      _logger.w('Failed to summarise batch: $e');
      return null;
    }
  }

  Future<void> _persistMessage(ConversationMessage msg) async {
    final repo = _repository;
    if (repo == null) return;
    final result = await repo.saveMessage(msg);
    if (result.isFailure) {
      _logger.w(
        'Failed to persist conversation message ${msg.id}',
        result.error,
      );
    }
  }

  Future<Result<void>> addUserMessage(String content) async {
    final result = await addMessage('user', content);
    return result.isFailure
        ? Result.failure(result.error)
        : Result.success(null);
  }

  Future<Result<void>> addAssistantMessage(String content) async {
    final result = await addMessage('assistant', content);
    return result.isFailure
        ? Result.failure(result.error)
        : Result.success(null);
  }

  Future<Result<void>> addSystemMessage(String content) async {
    final result = await addMessage('system', content);
    return result.isFailure
        ? Result.failure(result.error)
        : Result.success(null);
  }

  /// Persists a user turn and returns the stored message, so a live request
  /// can exclude exactly that turn from its history by identity (#2252).
  Future<Result<ConversationMessage>> addUserTurn(String content) =>
      addMessage('user', content);

  /// The single turn-assembly rule for live chat requests (#2252).
  ///
  /// [currentTurn] is the message already persisted for this request. The
  /// returned history excludes it by message id - never by content equality,
  /// which silently fails whenever the outbound text differs from what was
  /// persisted (image prompts) or repeats an earlier message. System messages
  /// appended after the turn (exercise evaluations, tool results) stay in the
  /// history because exclusion is by identity, not position.
  static List<Map<String, String>> historyForRequest(
    ConversationMemory memory, {
    required ConversationMessage currentTurn,
  }) {
    return fromConversationMessages(
      memory.getHistory().where((m) => m.id != currentTurn.id).toList(),
    );
  }

  /// Convenience for callers with no messages added between persisting the
  /// turn and building the request: persists [userMessage] once and returns
  /// the history for the request via [historyForRequest].
  static Future<Result<List<Map<String, String>>>> persistTurnAndBuildHistory(
    ConversationMemory memory,
    String userMessage,
  ) async {
    final turn = await memory.addUserTurn(userMessage);
    if (turn.isFailure) return Result.failure(turn.error);
    return Result.success(
      historyForRequest(memory, currentTurn: turn.data!),
    );
  }

  List<ConversationMessage> getHistory() => List.from(messages);

  void clear() => messages.clear();

  List<ConversationMessage> getRecent({int turns = 5}) {
    final recent = messages.length > turns * 2
        ? messages.sublist(messages.length - turns * 2)
        : messages;
    return List.from(recent);
  }

  Future<void> loadFromRepository() async {
    final sid = sessionId;
    final repo = _repository;
    if (repo == null || sid == null) return;
    final storedResult = await repo.getSessionMessages(sid);
    final stored = storedResult.data ?? [];
    messages.clear();
    messages.addAll(stored);
  }

  static List<Map<String, String>> fromConversationMessages(
    List<ConversationMessage> messages,
  ) {
    return messages
        .where((m) => !m.isStreaming)
        .map((m) => {
              'role': m.role == MessageRole.tutor || m.role == MessageRole.mentor
                  ? 'assistant'
                  : m.role == MessageRole.system
                      ? 'system'
                      : 'user',
              'content': m.content,
            })
        .toList();
  }
}
