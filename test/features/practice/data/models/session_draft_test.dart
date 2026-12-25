import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/practice/data/models/session_draft.dart';

SessionDraft _draft({
  String id = 'practice_1',
  SessionDraftKind kind = SessionDraftKind.practice,
}) {
  return SessionDraft(
    id: id,
    studentId: 'student-1',
    subjectId: 'subject-1',
    kind: kind,
    startedAt: DateTime.utc(2026, 12, 19, 10, 30),
    updatedAt: DateTime.utc(2026, 12, 19, 10, 35),
    currentIndex: 2,
    questionIds: const ['q1', 'q2', 'q3'],
    answers: const [
      SessionDraftAnswer(
        questionId: 'q1',
        isCorrect: true,
        userAnswer: 'first answer',
        timeSpentMs: 1200,
        confidence: 4,
      ),
      SessionDraftAnswer(
        questionId: 'q2',
        isCorrect: false,
        userAnswer: 'second answer',
        timeSpentMs: 800,
      ),
    ],
    pendingAnswers: const {'q3': 'typed but not submitted'},
    examConfig: kind == SessionDraftKind.exam
        ? const {'durationMinutes': 30, 'questionCount': 3}
        : null,
  );
}

void main() {
  group('SessionDraft', () {
    test('round-trips every field through toJson/fromJson', () {
      final original = _draft();
      final restored = SessionDraft.fromJson(original.toJson());

      expect(restored, isNotNull);
      expect(restored!.id, original.id);
      expect(restored.studentId, original.studentId);
      expect(restored.subjectId, original.subjectId);
      expect(restored.kind, SessionDraftKind.practice);
      expect(restored.startedAt, original.startedAt);
      expect(restored.updatedAt, original.updatedAt);
      expect(restored.currentIndex, 2);
      expect(restored.questionIds, ['q1', 'q2', 'q3']);
      expect(restored.answers, hasLength(2));
      expect(restored.answers.first.questionId, 'q1');
      expect(restored.answers.first.isCorrect, isTrue);
      expect(restored.answers.first.confidence, 4);
      expect(restored.answers[1].wasSkipped, isFalse);
      expect(restored.pendingAnswers, {'q3': 'typed but not submitted'});
      expect(restored.examConfig, isNull);
      expect(restored.answeredCount, 2);
      expect(restored.correctCount, 1);
    });

    test('keeps the exam config for exam drafts', () {
      final restored =
          SessionDraft.fromJson(_draft(kind: SessionDraftKind.exam).toJson())!;
      expect(restored.kind, SessionDraftKind.exam);
      expect(restored.examConfig, {'durationMinutes': 30, 'questionCount': 3});
    });

    test('rejects entries without a usable id or kind', () {
      expect(SessionDraft.fromJson(const {}), isNull);
      expect(SessionDraft.fromJson(const {'id': ''}), isNull);
      expect(
        SessionDraft.fromJson(const {'id': 'd1', 'kind': 'unknown'}),
        isNull,
      );
    });

    test('decodes defensively from a partially corrupt map', () {
      final restored = SessionDraft.fromJson(const {
        'id': 'd1',
        'kind': 'practice',
        'startedAt': 'not a date',
        'answers': ['junk', 42],
        'pendingAnswers': {'q1': 7, 'q2': 'ok'},
      });
      expect(restored, isNotNull);
      expect(restored!.studentId, '');
      expect(restored.startedAt.millisecondsSinceEpoch, 0);
      expect(restored.answers, isEmpty);
      expect(restored.pendingAnswers, {'q2': 'ok'});
      expect(restored.questionIds, isEmpty);
    });

    test('answer json ignores wrongly-typed fields', () {
      final answer = SessionDraftAnswer.fromJson(const {
        'questionId': 'q1',
        'isCorrect': 'yes',
        'timeSpentMs': 'fast',
        'confidence': 'high',
      });
      expect(answer.questionId, 'q1');
      expect(answer.isCorrect, isFalse);
      expect(answer.timeSpentMs, 0);
      expect(answer.confidence, 3);
    });
  });
}
