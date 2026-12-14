import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/teaching/services/conversation_phase.dart';
import 'package:studyking/features/teaching/services/prompts/prompts.dart';

void main() {
  group('ConversationPromptSet.tutorMessage student profile', () {
    test('injects profile block when provided (behavioral)', () {
      const prompts = ConversationPromptSet(localeName: 'en');
      final entry = prompts.tutorMessage(
        subjectId: 'math',
        topicTitle: 'Algebra',
        adaptivePace: 1.0,
        phase: ConversationPhase.teaching,
        studentProfileContext:
            'Student profile (evolving, from past session summaries):\n- Goals: learn Chemistry',
      );
      expect(entry.systemPrompt, contains('Student profile'));
      expect(entry.systemPrompt, contains('learn Chemistry'));
    });

    test('omits profile block when null or empty', () {
      const prompts = ConversationPromptSet(localeName: 'en');
      final without = prompts.tutorMessage(
        subjectId: 'math',
        topicTitle: 'Algebra',
        adaptivePace: 1.0,
        phase: ConversationPhase.teaching,
      );
      expect(without.systemPrompt.contains('Student profile (evolving'), isFalse);

      final empty = prompts.tutorMessage(
        subjectId: 'math',
        topicTitle: 'Algebra',
        adaptivePace: 1.0,
        phase: ConversationPhase.teaching,
        studentProfileContext: '',
      );
      expect(empty.systemPrompt.contains('Student profile (evolving'), isFalse);
    });
  });
}
