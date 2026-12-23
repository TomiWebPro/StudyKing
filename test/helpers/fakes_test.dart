// Contract tests for the shared hand-written fakes in test/helpers/fakes.dart.
//
// AGENTS.md documents these fakes as the ones to use for MentorService and
// planner tests, so each fake must mirror the repository/service contract it
// stands in for: a fake that ignores its date filter, ordering, window or
// student argument lets a broken production behaviour pass green (#2846).

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/question_mastery_state_model.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/features/planner/data/models/engagement_nudge_model.dart';

import 'fakes.dart';

EngagementNudgeModel _nudge(String id, String studentId, DateTime sentAt) {
  return EngagementNudgeModel(
    id: id,
    studentId: studentId,
    nudgeType: 'wellbeing',
    message: 'message $id',
    sentAt: sentAt,
  );
}

MasteryState _mastery(String studentId, String topicId, {String subjectId = ''}) {
  return MasteryState.initial(
    studentId: studentId,
    topicId: topicId,
    subjectId: subjectId,
  );
}

QuestionMasteryState _atRisk(String studentId, String questionId) {
  return QuestionMasteryState.initial(
    studentId: studentId,
    questionId: questionId,
    now: DateTime(2026, 12, 16),
  );
}

void main() {
  group('FakeEngagementNudgeRepository mirrors EngagementNudgeRepository', () {
    test('getTodayCount counts only nudges sent today', () async {
      // Acceptance from #2846: one nudge from yesterday and one from today
      // must count as one, not two.
      final now = DateTime(2026, 12, 16, 12);
      final repo = FakeEngagementNudgeRepository(now: () => now);
      await repo.create(
        _nudge('yesterday', 'student-1', now.subtract(const Duration(days: 1))),
      );
      await repo.create(_nudge('today', 'student-1', now));
      await repo.create(_nudge('other-student', 'student-2', now));

      final result = await repo.getTodayCount('student-1');

      expect(result.data, 1);
    });

    test('getRecentByStudent returns the newest nudge first and honours limit',
        () async {
      final repo = FakeEngagementNudgeRepository();
      final base = DateTime(2026, 12, 16, 8);
      await repo.create(_nudge('oldest', 'student-1', base));
      await repo.create(_nudge('newest', 'student-1', base.add(const Duration(hours: 2))));
      await repo.create(_nudge('middle', 'student-1', base.add(const Duration(hours: 1))));
      await repo.create(_nudge('other-student', 'student-2', base.add(const Duration(hours: 3))));

      final all = await repo.getRecentByStudent('student-1');
      final limited = await repo.getRecentByStudent('student-1', limit: 2);

      expect(all.data!.map((n) => n.id), ['newest', 'middle', 'oldest']);
      expect(limited.data!.map((n) => n.id), ['newest', 'middle']);
    });

    test('getByStudent, getUnactedByStudent and getByType keep the newest-first ordering',
        () async {
      final repo = FakeEngagementNudgeRepository();
      final base = DateTime(2026, 12, 16, 8);
      await repo.create(_nudge('older', 'student-1', base));
      await repo.create(_nudge('newer', 'student-1', base.add(const Duration(minutes: 5))));

      expect((await repo.getByStudent('student-1')).data!.map((n) => n.id),
          ['newer', 'older']);
      expect((await repo.getUnactedByStudent('student-1')).data!.map((n) => n.id),
          ['newer', 'older']);
      expect((await repo.getByType('student-1', 'wellbeing')).data!.map((n) => n.id),
          ['newer', 'older']);
    });
  });

  group('FakePlannerService mirrors PlannerService', () {
    test('hasSchedulingConflict uses the requested window and student', () async {
      final planner = FakePlannerService();
      planner.existingLessons.add(
        Session(
          id: 'lesson-1',
          studentId: 'student-1',
          startTime: DateTime(2026, 1, 1, 10),
          endTime: DateTime(2026, 1, 1, 11),
        ),
      );

      final overlapping = await planner.hasSchedulingConflict(
        'student-1',
        DateTime(2026, 1, 1, 10, 30),
        DateTime(2026, 1, 1, 11, 30),
      );
      expect(planner.lastConflictWindowStart, DateTime(2026, 1, 1, 10, 30));
      expect(planner.lastConflictWindowEnd, DateTime(2026, 1, 1, 11, 30));
      final disjoint = await planner.hasSchedulingConflict(
        'student-1',
        DateTime(2026, 1, 1, 12),
        DateTime(2026, 1, 1, 13),
      );
      expect(planner.lastConflictWindowStart, DateTime(2026, 1, 1, 12));
      expect(planner.lastConflictWindowEnd, DateTime(2026, 1, 1, 13));
      final otherStudent = await planner.hasSchedulingConflict(
        'student-2',
        DateTime(2026, 1, 1, 10, 30),
        DateTime(2026, 1, 1, 11, 30),
      );
      expect(planner.lastConflictStudentId, 'student-2');

      expect(overlapping.data, isTrue);
      expect(disjoint.data, isFalse);
      expect(otherStudent.data, isFalse);
    });

    test('scheduleLesson records the student and payload', () async {
      final planner = FakePlannerService();
      final payload = {'topicId': 't1', 'scheduledTime': DateTime(2026, 1, 2, 9)};

      final result = await planner.scheduleLesson('student-1', payload);

      expect(result.isSuccess, isTrue);
      expect(planner.lastScheduledStudentId, 'student-1');
      expect(planner.scheduledLessons.single, same(payload));
    });
  });

  group('FakeMasteryGraphService mirrors MasteryGraphService', () {
    test('getWeakTopics scopes by student and subject', () async {
      final service = FakeMasteryGraphService();
      service.masteryStates.addAll([
        _mastery('student-1', 't1', subjectId: 'math'),
        _mastery('student-1', 't2', subjectId: 'physics'),
        _mastery('student-2', 't3', subjectId: 'math'),
      ]);

      final byStudent = await service.getWeakTopics('student-1');
      final bySubject = await service.getWeakTopics('student-1', subjectId: 'math');

      expect(byStudent.data!.map((s) => s.topicId), ['t1', 't2']);
      expect(bySubject.data!.map((s) => s.topicId), ['t1']);
      expect(service.lastWeakTopicsStudentId, 'student-1');
      expect(service.lastWeakTopicsSubjectId, 'math');
    });

    test('getAtRiskQuestions scopes by student', () async {
      final service = FakeMasteryGraphService();
      service.atRiskStates.addAll([
        _atRisk('student-1', 'q1'),
        _atRisk('student-2', 'q2'),
      ]);

      final result = await service.getAtRiskQuestions('student-1');

      expect(result.data!.map((s) => s.questionId), ['q1']);
      expect(service.lastAtRiskQuestionsStudentId, 'student-1');
    });
  });
}
