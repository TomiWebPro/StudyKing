import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/features/practice/data/models/session_draft.dart';
import 'package:studyking/features/practice/data/repositories/session_draft_repository.dart';

SessionDraft _draft({
  String id = 'practice_1',
  String studentId = 'student-1',
  String subjectId = 'subject-1',
  SessionDraftKind kind = SessionDraftKind.practice,
  DateTime? updatedAt,
  int answers = 1,
}) {
  return SessionDraft(
    id: id,
    studentId: studentId,
    subjectId: subjectId,
    kind: kind,
    startedAt: DateTime.utc(2026, 12, 19, 10),
    updatedAt: updatedAt ?? DateTime.utc(2026, 12, 19, 10, 5),
    currentIndex: answers,
    questionIds: const ['q1', 'q2', 'q3'],
    answers: [
      for (var i = 0; i < answers; i++)
        SessionDraftAnswer(
          questionId: 'q${i + 1}',
          isCorrect: i.isEven,
          userAnswer: 'answer $i',
          timeSpentMs: 100 * i,
        ),
    ],
  );
}

void main() {
  late Directory tempDir;
  late Box<dynamic> box;
  late SessionDraftRepository repo;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('session_draft_repo');
    Hive.init(tempDir.path);
    box = await Hive.openBox<dynamic>('session_drafts_test');
    repo = SessionDraftRepository()..attachBox(box);
  });

  tearDown(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  group('SessionDraftRepository', () {
    test('saves and reads back a draft', () async {
      final save = await repo.save(_draft());
      expect(save.isSuccess, isTrue);

      final read = await repo.get('practice_1');
      expect(read.isSuccess, isTrue);
      final draft = read.data;
      expect(draft, isNotNull);
      expect(draft!.id, 'practice_1');
      expect(draft.answers, hasLength(1));
      expect(draft.questionIds, ['q1', 'q2', 'q3']);
    });

    test('saving the same id twice updates instead of duplicating', () async {
      await repo.save(_draft(answers: 1));
      await repo.save(_draft(answers: 2));

      expect(box.length, 1);
      final all = await repo.getForStudent('student-1');
      expect(all.data, hasLength(1));
      expect(all.data!.single.answeredCount, 2);
    });

    test('filters by student, kind and subject and sorts newest first',
        () async {
      await repo.save(_draft(
        id: 'old',
        updatedAt: DateTime.utc(2026, 12, 19, 9),
      ));
      await repo.save(_draft(
        id: 'new',
        updatedAt: DateTime.utc(2026, 12, 19, 11),
      ));
      await repo.save(_draft(id: 'exam', kind: SessionDraftKind.exam));
      await repo.save(_draft(id: 'other-student', studentId: 'student-2'));
      await repo.save(_draft(id: 'other-subject', subjectId: 'subject-2'));

      final practice = await repo.getForStudent(
        'student-1',
        kind: SessionDraftKind.practice,
        subjectId: 'subject-1',
      );
      expect(practice.isSuccess, isTrue);
      expect(practice.data!.map((d) => d.id), ['new', 'old']);

      final exams = await repo.getForStudent('student-1',
          kind: SessionDraftKind.exam);
      expect(exams.data!.map((d) => d.id), ['exam']);
    });

    test('deletes a draft', () async {
      await repo.save(_draft());
      final deleted = await repo.delete('practice_1');
      expect(deleted.isSuccess, isTrue);
      expect((await repo.get('practice_1')).data, isNull);
      expect(box.length, 0);
    });

    test('skips unreadable entries instead of failing the listing', () async {
      await box.put('corrupt', 'not a draft map');
      await box.put('missing-kind', {'id': 'x'});
      await repo.save(_draft());

      final all = await repo.getForStudent('student-1');
      expect(all.isSuccess, isTrue);
      expect(all.data, hasLength(1));
    });

    test('returns a failure Result when the box is not open', () async {
      final unopened = SessionDraftRepository();
      expect((await unopened.save(_draft())).isFailure, isTrue);
      expect((await unopened.get('practice_1')).isFailure, isTrue);
      expect((await unopened.getForStudent('student-1')).isFailure, isTrue);
      expect((await unopened.delete('practice_1')).isFailure, isTrue);
    });
  });
}
