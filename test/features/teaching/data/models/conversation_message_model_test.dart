import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/teaching/data/models/conversation_message_model.dart';

void main() {
  group('ConversationMessage', () {
    final now = DateTime(2026, 5, 16);
    const id = 'msg-1';
    const sessionId = 'session-1';
    const content = 'Hello, tutor!';

    group('constructor', () {
      test('creates with required fields', () {
        final msg = ConversationMessage(
          id: id, sessionId: sessionId,
          role: MessageRole.student, type: MessageType.text,
          content: content, timestamp: now,
        );
        expect(msg.id, id);
        expect(msg.sessionId, sessionId);
        expect(msg.role, MessageRole.student);
        expect(msg.type, MessageType.text);
        expect(msg.content, content);
        expect(msg.timestamp, now);
        expect(msg.metadataJson, isNull);
        expect(msg.tokenCount, 0);
        expect(msg.isStreaming, isFalse);
      });

      test('accepts all optional fields', () {
        final msg = ConversationMessage(
          id: id, sessionId: sessionId,
          role: MessageRole.tutor, type: MessageType.feedback,
          content: 'Good job!', timestamp: now,
          metadataJson: '{"key": "value"}',
          tokenCount: 150, isStreaming: true,
        );
        expect(msg.role, MessageRole.tutor);
        expect(msg.type, MessageType.feedback);
        expect(msg.metadataJson, '{"key": "value"}');
        expect(msg.tokenCount, 150);
        expect(msg.isStreaming, isTrue);
      });
    });

    group('toJson', () {
      test('serializes all fields', () {
        final msg = ConversationMessage(
          id: id, sessionId: sessionId,
          role: MessageRole.system, type: MessageType.system,
          content: 'System message', timestamp: now,
          metadataJson: '{}', tokenCount: 10, isStreaming: false,
        );
        final json = msg.toJson();
        expect(json['id'], id);
        expect(json['sessionId'], sessionId);
        expect(json['role'], 'system');
        expect(json['type'], 'system');
        expect(json['content'], 'System message');
        expect(json['timestamp'], now.toIso8601String());
        expect(json['tokenCount'], 10);
        expect(json['isStreaming'], isFalse);
      });

      test('serializes null metadataJson', () {
        final msg = ConversationMessage(
          id: id, sessionId: sessionId,
          role: MessageRole.student, type: MessageType.text,
          content: content, timestamp: now,
        );
        final json = msg.toJson();
        expect(json['metadataJson'], isNull);
      });
    });

    group('fromJson', () {
      test('deserializes all fields', () {
        final json = {
          'id': id, 'sessionId': sessionId,
          'role': 'tutor', 'type': 'exercise',
          'content': 'Solve this', 'timestamp': now.toIso8601String(),
          'metadataJson': null, 'tokenCount': 50, 'isStreaming': false,
        };
        final msg = ConversationMessage.fromJson(json);
        expect(msg.id, id);
        expect(msg.role, MessageRole.tutor);
        expect(msg.type, MessageType.exercise);
        expect(msg.content, 'Solve this');
        expect(msg.tokenCount, 50);
      });

      test('handles missing optional fields', () {
        final json = {
          'id': id, 'sessionId': sessionId,
          'role': 'student', 'type': 'text',
          'content': content, 'timestamp': now.toIso8601String(),
        };
        final msg = ConversationMessage.fromJson(json);
        expect(msg.metadataJson, isNull);
        expect(msg.tokenCount, 0);
        expect(msg.isStreaming, isFalse);
      });
    });

    group('fromJson robustness', () {
      test('unknown role falls back instead of throwing', () {
        final json = {
          'id': id, 'sessionId': sessionId,
          'role': 'assistant', 'type': 'text',
          'content': content, 'timestamp': now.toIso8601String(),
        };
        final msg = ConversationMessage.fromJson(json);
        expect(msg.role, MessageRole.student);
      });

      test('unknown type falls back instead of throwing', () {
        final json = {
          'id': id, 'sessionId': sessionId,
          'role': 'tutor', 'type': 'newKind',
          'content': content, 'timestamp': now.toIso8601String(),
        };
        final msg = ConversationMessage.fromJson(json);
        expect(msg.type, MessageType.text);
      });

      test('null role and type fall back instead of throwing', () {
        final json = {
          'id': id, 'sessionId': sessionId,
          'role': null, 'type': null,
          'content': content, 'timestamp': now.toIso8601String(),
        };
        final msg = ConversationMessage.fromJson(json);
        expect(msg.role, MessageRole.student);
        expect(msg.type, MessageType.text);
      });
    });

    group('serialization roundtrip', () {
      test('preserves all fields', () {
        final original = ConversationMessage(
          id: id, sessionId: sessionId,
          role: MessageRole.mentor, type: MessageType.plan,
          content: 'Plan content', timestamp: now,
          tokenCount: 200,
        );
        final restored = ConversationMessage.fromJson(original.toJson());
        expect(restored.id, original.id);
        expect(restored.role, original.role);
        expect(restored.type, original.type);
        expect(restored.tokenCount, original.tokenCount);
      });

      test('roundtrip with null metadataJson', () {
        final original = ConversationMessage(
          id: id, sessionId: sessionId,
          role: MessageRole.student, type: MessageType.text,
          content: content, timestamp: now,
        );
        final restored = ConversationMessage.fromJson(original.toJson());
        expect(restored.metadataJson, isNull);
      });
    });

    group('copyWith', () {
      test('returns identical copy with no args', () {
        final msg = ConversationMessage(
          id: id, sessionId: sessionId,
          role: MessageRole.student, type: MessageType.text,
          content: content, timestamp: now,
        );
        final copy = msg.copyWith();
        expect(copy.id, msg.id);
        expect(copy.content, msg.content);
      });

      test('updates specified fields', () {
        final msg = ConversationMessage(
          id: id, sessionId: sessionId,
          role: MessageRole.student, type: MessageType.text,
          content: content, timestamp: now,
        );
        final later = DateTime(2026, 5, 17);
        final copy = msg.copyWith(
          role: MessageRole.tutor, content: 'Updated', timestamp: later,
        );
        expect(copy.role, MessageRole.tutor);
        expect(copy.content, 'Updated');
        expect(copy.timestamp, later);
        expect(copy.id, id);
      });

      test('copyWith updates all fields', () {
        final msg = ConversationMessage(
          id: id, sessionId: sessionId,
          role: MessageRole.student, type: MessageType.text,
          content: content, timestamp: now,
        );
        final later = DateTime(2026, 5, 18);
        final copy = msg.copyWith(
          id: 'new-id',
          sessionId: 'new-session',
          role: MessageRole.system,
          type: MessageType.quiz,
          content: 'New content',
          metadataJson: '{"meta": true}',
          timestamp: later,
          tokenCount: 99,
          isStreaming: true,
        );
        expect(copy.id, 'new-id');
        expect(copy.sessionId, 'new-session');
        expect(copy.role, MessageRole.system);
        expect(copy.type, MessageType.quiz);
        expect(copy.metadataJson, '{"meta": true}');
        expect(copy.tokenCount, 99);
        expect(copy.isStreaming, isTrue);
      });

      test('copyWith preserves metadataJson when not provided', () {
        final msg = ConversationMessage(
          id: id, sessionId: sessionId,
          role: MessageRole.student, type: MessageType.text,
          content: content, timestamp: now,
          metadataJson: '{"old": "data"}',
        );
        final copy = msg.copyWith();
        expect(copy.metadataJson, '{"old": "data"}');
      });
    });

    group('isEvaluation', () {
      test('is false for plain text content', () {
        final msg = ConversationMessage(
          id: id, sessionId: sessionId,
          role: MessageRole.student, type: MessageType.text,
          content: 'Hello, how are you?', timestamp: now,
        );
        expect(msg.isEvaluation, isFalse);
      });

      test('is true for JSON content with type evaluation', () {
        final msg = ConversationMessage(
          id: id, sessionId: sessionId,
          role: MessageRole.tutor, type: MessageType.feedback,
          content: '{"type": "evaluation", "score": 85}', timestamp: now,
        );
        expect(msg.isEvaluation, isTrue);
      });

      test('is false for JSON content without evaluation type', () {
        final msg = ConversationMessage(
          id: id, sessionId: sessionId,
          role: MessageRole.tutor, type: MessageType.feedback,
          content: '{"type": "summary", "text": "Good work"}', timestamp: now,
        );
        expect(msg.isEvaluation, isFalse);
      });

      test('is false for empty content', () {
        final msg = ConversationMessage(
          id: id, sessionId: sessionId,
          role: MessageRole.student, type: MessageType.text,
          content: '', timestamp: now,
        );
        expect(msg.isEvaluation, isFalse);
      });

      test('can be explicitly set via constructor', () {
        final msg = ConversationMessage(
          id: id, sessionId: sessionId,
          role: MessageRole.tutor, type: MessageType.feedback,
          content: '{"type": "evaluation"}', timestamp: now,
          isEvaluation: false,
        );
        expect(msg.isEvaluation, isFalse);
      });
    });

    group('equality', () {
      test('identical instances are equal', () {
        final a = ConversationMessage(
          id: id, sessionId: sessionId,
          role: MessageRole.student, type: MessageType.text,
          content: content, timestamp: now,
        );
        expect(a == a, isTrue);
      });

      test('different instances are not equal', () {
        final a = ConversationMessage(
          id: id, sessionId: sessionId,
          role: MessageRole.student, type: MessageType.text,
          content: content, timestamp: now,
        );
        final b = ConversationMessage(
          id: 'other', sessionId: sessionId,
          role: MessageRole.student, type: MessageType.text,
          content: content, timestamp: now,
        );
        expect(a == b, isFalse);
      });

      test('hashCode is consistent', () {
        final a = ConversationMessage(
          id: id, sessionId: sessionId,
          role: MessageRole.student, type: MessageType.text,
          content: content, timestamp: now,
        );
        expect(a.hashCode, a.hashCode);
      });
    });
  });

  group('MessageRole enum', () {
    test('has correct values in order', () {
      expect(MessageRole.values, [
        MessageRole.system,
        MessageRole.tutor,
        MessageRole.student,
        MessageRole.mentor,
      ]);
    });

    test('every role serializes and deserializes correctly', () {
      for (final role in MessageRole.values) {
        final msg = ConversationMessage(
          id: 'role-test',
          sessionId: 'session',
          role: role,
          type: MessageType.text,
          content: 'Test',
          timestamp: DateTime(2026, 1, 1),
        );
        final restored = ConversationMessage.fromJson(msg.toJson());
        expect(restored.role, role, reason: 'Failed for role: $role');
      }
    });
  });

  group('MessageType enum', () {
    test('has correct values in order', () {
      expect(MessageType.values, [
        MessageType.text,
        MessageType.exercise,
        MessageType.quiz,
        MessageType.feedback,
        MessageType.plan,
        MessageType.system,
        MessageType.toolCall,
        MessageType.toolResult,
      ]);
    });

    test('every type serializes and deserializes correctly', () {
      for (final type in MessageType.values) {
        final msg = ConversationMessage(
          id: 'type-test',
          sessionId: 'session',
          role: MessageRole.student,
          type: type,
          content: 'Test $type',
          timestamp: DateTime(2026, 1, 1),
        );
        final restored = ConversationMessage.fromJson(msg.toJson());
        expect(restored.type, type, reason: 'Failed for type: $type');
      }
    });
  });

  group('tool fields', () {
    test('creates tool call message', () {
      final msg = ConversationMessage(
        id: 'tool-1',
        sessionId: 'session-1',
        role: MessageRole.tutor,
        type: MessageType.toolCall,
        content: '',
        timestamp: DateTime(2026, 1, 1),
        toolCallId: 'call_123',
        toolName: 'searchQuestions',
        toolArguments: '{"topic": "physics"}',
      );
      expect(msg.type, MessageType.toolCall);
      expect(msg.toolCallId, 'call_123');
      expect(msg.toolName, 'searchQuestions');
      expect(msg.toolArguments, '{"topic": "physics"}');
    });

    test('creates tool result message', () {
      final msg = ConversationMessage(
        id: 'result-1',
        sessionId: 'session-1',
        role: MessageRole.system,
        type: MessageType.toolResult,
        content: '',
        timestamp: DateTime(2026, 1, 1),
        toolCallId: 'call_123',
        toolResult: 'Found 5 questions',
      );
      expect(msg.type, MessageType.toolResult);
      expect(msg.toolCallId, 'call_123');
      expect(msg.toolResult, 'Found 5 questions');
    });

    test('serializes and deserializes tool fields', () {
      final original = ConversationMessage(
        id: 'tool-roundtrip',
        sessionId: 'session-1',
        role: MessageRole.tutor,
        type: MessageType.toolCall,
        content: '',
        timestamp: DateTime(2026, 1, 1),
        toolCallId: 'call_456',
        toolName: 'scheduleLesson',
        toolArguments: '{"time": "10:00"}',
        toolResult: null,
      );
      final json = original.toJson();
      expect(json['toolCallId'], 'call_456');
      expect(json['toolName'], 'scheduleLesson');
      expect(json['toolArguments'], '{"time": "10:00"}');

      final restored = ConversationMessage.fromJson(json);
      expect(restored.toolCallId, 'call_456');
      expect(restored.toolName, 'scheduleLesson');
      expect(restored.toolArguments, '{"time": "10:00"}');
      expect(restored.toolResult, isNull);
    });

    test('copyWith preserves tool fields', () {
      final msg = ConversationMessage(
        id: 'tool-copy',
        sessionId: 'session-1',
        role: MessageRole.tutor,
        type: MessageType.toolCall,
        content: '',
        timestamp: DateTime(2026, 1, 1),
        toolCallId: 'call_789',
        toolName: 'createPlan',
      );
      final copy = msg.copyWith(toolResult: 'Plan created');
      expect(copy.toolCallId, 'call_789');
      expect(copy.toolName, 'createPlan');
      expect(copy.toolResult, 'Plan created');
    });

    test('toJson includes all tool fields when set', () {
      final msg = ConversationMessage(
        id: 'tool-json',
        sessionId: 'session-1',
        role: MessageRole.tutor,
        type: MessageType.toolCall,
        content: '',
        timestamp: DateTime(2026, 1, 1),
        toolCallId: 'call_json',
        toolName: 'search',
        toolArguments: '{"q":"test"}',
        toolResult: null,
      );
      final json = msg.toJson();
      expect(json['toolCallId'], 'call_json');
      expect(json['toolName'], 'search');
      expect(json['toolArguments'], '{"q":"test"}');
      expect(json['toolResult'], isNull);
    });

    test('fromJson restores all tool fields', () {
      final json = {
        'id': 'tool-from',
        'sessionId': 'session-1',
        'role': 'tutor',
        'type': 'toolResult',
        'content': '',
        'timestamp': DateTime(2026, 1, 1).toIso8601String(),
        'tokenCount': 0,
        'isStreaming': false,
        'toolCallId': 'call_from',
        'toolName': null,
        'toolArguments': null,
        'toolResult': 'Found results',
      };
      final msg = ConversationMessage.fromJson(json);
      expect(msg.toolCallId, 'call_from');
      expect(msg.toolResult, 'Found results');
      expect(msg.toolName, isNull);
      expect(msg.toolArguments, isNull);
    });

    test('toJson serializes toolResult separately from toolCall fields', () {
      final msg = ConversationMessage(
        id: 'tool-both',
        sessionId: 'session-1',
        role: MessageRole.system,
        type: MessageType.toolResult,
        content: 'Result content',
        timestamp: DateTime(2026, 1, 1),
        toolCallId: 'call_both',
        toolName: 'func',
        toolArguments: '{"arg":1}',
        toolResult: 'Output',
      );
      final json = msg.toJson();
      expect(json['toolCallId'], 'call_both');
      expect(json['toolName'], 'func');
      expect(json['toolArguments'], '{"arg":1}');
      expect(json['toolResult'], 'Output');
    });

  });

  group('LiveVoiceContext', () {
    ConversationMessage message({
      MessageRole role = MessageRole.student,
      MessageType type = MessageType.text,
      String content = 'hello',
      bool isStreaming = false,
      bool isEvaluation = false,
    }) => ConversationMessage(
      id: 'm',
      sessionId: 's',
      role: role,
      type: type,
      content: content,
      timestamp: DateTime(2026, 1, 1),
      isStreaming: isStreaming,
      isEvaluation: isEvaluation,
    );

    test('keeps finished plain text from student and mentor', () {
      expect(message().isLiveVoiceContext, true);
      expect(message(role: MessageRole.tutor).isLiveVoiceContext, true);
      expect(message().liveVoiceTurn, (student: true, text: 'hello'));
      expect(
        message(role: MessageRole.mentor).liveVoiceTurn,
        (student: false, text: 'hello'),
      );
    });

    test('drops system, non-text, streaming, evaluation and blank', () {
      expect(message(role: MessageRole.system).isLiveVoiceContext, false);
      expect(message(type: MessageType.exercise).isLiveVoiceContext, false);
      expect(message(isStreaming: true).isLiveVoiceContext, false);
      expect(message(isEvaluation: true).isLiveVoiceContext, false);
      expect(message(content: '  ').isLiveVoiceContext, false);
    });
  });
}
