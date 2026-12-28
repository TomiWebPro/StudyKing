import 'package:meta/meta.dart' show useResult;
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

  /// Student-visible notice inserted once when old messages are dropped
  /// without a summary (#408). Localized by the owner; English by default.
  final String _truncationNotice;
  bool _truncationNotified = false;
  int _idCounter = 0;

  /// Serialises [addMessage] work so two overlapping calls cannot compress
  /// or drop the same range concurrently (issue #2129).
  Future<void> _mutationChain = Future<void>.value();

  ConversationMemory({
    this.maxTurns = 20,
    this.sessionId,
    ConversationRepository? repository,
    ConversationSummarizer? summarizer,
    String? truncationNotice,
  })  : messages = [],
        _repository = repository,
        _summarizer = summarizer,
        _truncationNotice = truncationNotice ?? _defaultTruncationNotice;

  static const String _defaultTruncationNotice =
      'Conversation history trimmed. Older messages are no longer visible to the AI.';

  Future<void> _trimRepository() async {
    final repo = _repository;
    final sid = sessionId;
    if (repo == null || sid == null) return;
    final result = await Result.capture(() async {
      final storedResult = await repo.getSessionMessages(sid);
      if (storedResult.isFailure) {
        _logger.w(
          'Failed to read stored messages for trimming',
          storedResult.error,
        );
        return;
      }
      final stored = storedResult.data ?? [];
      if (stored.length > maxTurns * 2) {
        final toRemove = stored.sublist(0, stored.length - maxTurns * 2);
        await _deleteStoredMessages(toRemove);
      }
    }, context: '_trimRepository');
    if (result.isFailure) {
      _logger.w('Failed to trim repository: ${result.error}');
    }
  }

  /// Deletes [toDelete] from the repository, logging (but not rethrowing)
  /// each failed delete so a single bad key cannot abort the rest.
  Future<void> _deleteStoredMessages(List<ConversationMessage> toDelete) async {
    final repo = _repository;
    if (repo == null) return;
    for (final msg in toDelete) {
      final result = await repo.deleteMessage(msg.id);
      if (result.isFailure) {
        _logger.w(
          'Failed to delete conversation message ${msg.id} from repository',
          result.error,
        );
      }
    }
  }

  /// Whether the first [prefix.length] messages are still exactly [prefix].
  ///
  /// Checked after every `await` that precedes a destructive list mutation:
  /// a `clear()` or `loadFromRepository()` may have replaced the list while
  /// the summarizer was running, and indices captured before the await must
  /// not be applied to a different list (issue #2129).
  bool _stillCoversPrefix(List<ConversationMessage> prefix) {
    if (messages.length < prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (messages[i].id != prefix[i].id) return false;
    }
    return true;
  }

  @useResult
  Future<Result<ConversationMessage>> addMessage(String role, String content) {
    final result = _mutationChain.then((_) => _addMessage(role, content));
    // Keep the chain alive even if a mutation errors, so later calls run.
    _mutationChain = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<Result<ConversationMessage>> _addMessage(String role, String content) async {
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

    final reduceResult = await Result.capture(() async {
      final threshold = (maxTurns * 2 * _compressionThreshold).toInt();
      // Exactly one reduce step per added message: once the hard cap is
      // exceeded the drop path owns the summarisation, so a compression that
      // just failed is never retried on an overlapping prefix (#1424).
      if (messages.length > maxTurns * 2) {
        await _dropOldestMessages();
      } else if (messages.length >= threshold) {
        await _compressOldMessages();
      }
    }, context: 'addMessage');

    // The in-memory message may stay, but a failed Hive write must reach the
    // caller instead of being masked as success (#1417).
    final persistResult = await _persistMessage(msg);
    // Awaited so the queued deletes are not lost when the app exits
    // (issue #1677).
    await _trimRepository();

    if (persistResult.isFailure) {
      return Result<ConversationMessage>.failure(persistResult.error,
          errorKind: persistResult.errorKind);
    }
    if (reduceResult.isFailure) {
      return Result<ConversationMessage>.failure(reduceResult.error,
          errorKind: reduceResult.errorKind);
    }
    // The persisted message, so live requests can exclude exactly this turn
    // from their history by identity (#2252).
    return Result<ConversationMessage>.success(msg);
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
      if (!_stillCoversPrefix(toSummarise)) {
        _logger.w(
          'Discarding summary: conversation changed while it was being generated',
        );
        return;
      }

      final summaryMsg = ConversationMessage(
        id: '${sessionId ?? 'mem'}_summary_${DateTime.now().millisecondsSinceEpoch}_${_idCounter++}',
        sessionId: sessionId ?? '',
        role: MessageRole.system,
        type: MessageType.system,
        content: '[Earlier conversation summary]\n$summary',
        // Stamped at the last message it covers so a reload (sorted by
        // timestamp) puts it before the kept messages, not at the end.
        timestamp: toSummarise.last.timestamp,
      );

      messages.removeRange(0, countToSummarise);
      messages.insert(0, summaryMsg);
      final persisted = await _persistMessage(summaryMsg);
      if (persisted.isSuccess) {
        // The summary now covers them: drop the originals from storage so a
        // reload cannot send both the summary and its source messages
        // (issue #1897).
        await _deleteStoredMessages(toSummarise);
      }

      _logger.i('Compressed ${toSummarise.length} messages into summary');
    } catch (e) {
      _logger.w('Failed to compress messages: $e');
    }
  }

  Future<void> _dropOldestMessages() async {
    final cap = maxTurns * 2;
    if (messages.length <= cap) return;

    // Keep one slot free for the summary (or truncation notice) inserted
    // below, so the hard cap is enforced instead of exceeded by one on every
    // drop (#1423).
    final keepCount = cap > 1 ? cap - 1 : 0;
    final dropCount = messages.length - keepCount;

    final toDrop = messages.sublist(0, dropCount);

    final summary = await _summarizeBatch(toDrop);
    if (!_stillCoversPrefix(toDrop)) {
      _logger.w(
        'Discarding dropped-message summary: conversation changed while it was being generated',
      );
      return;
    }
    if (summary != null && summary.isNotEmpty) {
      final summaryMsg = ConversationMessage(
        id: '${sessionId ?? 'mem'}_drop_summary_${DateTime.now().millisecondsSinceEpoch}_${_idCounter++}',
        sessionId: sessionId ?? '',
        role: MessageRole.system,
        type: MessageType.system,
        content: '[Earlier conversation summary]\n$summary',
        timestamp: toDrop.last.timestamp,
      );
      messages.removeRange(0, dropCount);
      messages.insert(0, summaryMsg);
      final persisted = await _persistMessage(summaryMsg);
      if (persisted.isSuccess) {
        await _deleteStoredMessages(toDrop);
      }
      _logger.i('Summarised ${toDrop.length} dropped messages into summary');
    } else {
      messages.removeRange(0, dropCount);
      // They are no longer visible to the AI, so do not reload them into the
      // next session either (issue #1897).
      await _deleteStoredMessages(toDrop);
      if (!_truncationNotified) {
        _truncationNotified = true;
        final truncMsg = ConversationMessage(
          id: '${sessionId ?? 'mem'}_trunc_${DateTime.now().millisecondsSinceEpoch}_${_idCounter++}',
          sessionId: sessionId ?? '',
          role: MessageRole.system,
          type: MessageType.system,
          content: _truncationNotice,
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

  Future<Result<void>> _persistMessage(ConversationMessage msg) async {
    final repo = _repository;
    if (repo == null) return Result.success(null);
    try {
      final result = await repo.saveMessage(msg);
      if (result.isFailure) {
        _logger.w(
          'Failed to persist conversation message ${msg.id}',
          result.error,
        );
      }
      return result;
    } catch (e) {
      _logger.w('Failed to persist conversation message ${msg.id}: $e');
      return Result.failure(e.toString(), errorKind: classifyResultError(e));
    }
  }

  @useResult
  Future<Result<void>> addUserMessage(String content) async {
    final result = await addMessage('user', content);
    return result.isFailure
        ? Result.failure(result.error, errorKind: result.errorKind)
        : Result.success(null);
  }

  @useResult
  Future<Result<void>> addAssistantMessage(String content) async {
    final result = await addMessage('assistant', content);
    return result.isFailure
        ? Result.failure(result.error, errorKind: result.errorKind)
        : Result.success(null);
  }

  @useResult
  Future<Result<void>> addSystemMessage(String content) async {
    final result = await addMessage('system', content);
    return result.isFailure
        ? Result.failure(result.error, errorKind: result.errorKind)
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

  void clear() {
    messages.clear();
    // The next overflow must notify again: the notice was about the history
    // that no longer exists (issue #1833).
    _truncationNotified = false;
  }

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
    if (storedResult.isFailure) {
      _logger.w('Failed to load conversation messages', storedResult.error);
      return;
    }
    messages.clear();
    messages.addAll(storedResult.data ?? []);
    // The loaded history has not been truncated yet in this session, so a
    // later overflow must show the notice again (issue #1833).
    _truncationNotified = false;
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
