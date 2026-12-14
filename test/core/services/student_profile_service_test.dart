import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/student_profile_model.dart';
import 'package:studyking/core/data/repositories/student_profile_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/student_profile_service.dart';

class _FakeStudentProfileRepository extends StudentProfileRepository {
  final Map<String, StudentProfileModel> _store = {};
  bool failSave = false;
  bool failGet = false;
  bool failClear = false;

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<StudentProfileModel?>> getProfile(String studentId) async {
    if (failGet) return Result.failure('simulated read failure');
    return Result.success(_store[studentId]);
  }

  @override
  Future<Result<void>> saveProfile(StudentProfileModel profile) async {
    if (failSave) return Result.failure('simulated save failure');
    _store[profile.studentId] = profile;
    return Result.success(null);
  }

  @override
  Future<Result<void>> clearProfile(String studentId) async {
    if (failClear) return Result.failure('simulated clear failure');
    _store.remove(studentId);
    return Result.success(null);
  }
}

void main() {
  late _FakeStudentProfileRepository fakeRepo;
  late StudentProfileService service;

  setUp(() {
    fakeRepo = _FakeStudentProfileRepository();
    service = StudentProfileService(repository: fakeRepo);
  });

  group('StudentProfileService.updateFromSummary', () {
    test('extracts goals, methods, limits, commitments and fatigue', () async {
      const summary =
          'My goal is to learn Organic Chemistry in 180 days. '
          'I prefer visual explanations with examples and step-by-step breakdowns. '
          'I can only study 2 hours per day max, prefer 25 min sessions. '
          'I have football training on Tuesday and an exam on 2026-06-01. '
          'Fatigue level is high after late-night study.';

      final result = await service.updateFromSummary(
        studentId: 'stu-1',
        summary: summary,
      );
      expect(result.isSuccess, isTrue);
      final profile = result.data!;
      expect(profile.goals.any((g) => g.contains('Organic Chemistry')),
          isTrue);
      expect(profile.preferredMethods, contains('visual'));
      expect(profile.preferredMethods, contains('examples'));
      expect(profile.preferredMethods, contains('step-by-step'));
      expect(profile.workloadLimitMinutesPerDay, 120);
      expect(profile.maxSessionMinutes, 25);
      expect(profile.commitments.any((c) => c.toLowerCase().contains('football')),
          isTrue);
      expect(profile.fatigueLevel, 'high');
      expect(profile.summaryCount, 1);
    });

    test('merges across summaries without duplicating (behavioral)', () async {
      await service.updateFromSummary(
        studentId: 'stu-1',
        summary: 'My goal is to learn Organic Chemistry in 180 days.',
      );
      final second = await service.updateFromSummary(
        studentId: 'stu-1',
        summary:
            'My goal is to learn Organic Chemistry in 180 days. I prefer visual diagrams.',
      );
      expect(second.isSuccess, isTrue);
      // Goal deduped case-insensitively, method added, count incremented.
      expect(second.data!.goals, hasLength(1));
      expect(second.data!.preferredMethods, contains('visual'));
      expect(second.data!.summaryCount, 2);
    });

    test('empty summary returns existing profile without increment', () async {
      await service.updateFromSummary(
        studentId: 'stu-1',
        summary: 'My goal is to learn Chemistry.',
      );
      final empty = await service.updateFromSummary(
        studentId: 'stu-1',
        summary: '   ',
      );
      expect(empty.isSuccess, isTrue);
      expect(empty.data!.summaryCount, 1);
    });

    test('maps exhausted/tired/energetic to fatigue levels', () async {
      var result = await service.updateFromSummary(
        studentId: 's-high',
        summary: 'The student feels exhausted after overworked evenings.',
      );
      expect(result.data!.fatigueLevel, 'high');

      result = await service.updateFromSummary(
        studentId: 's-med',
        summary: 'The student feels tired today.',
      );
      expect(result.data!.fatigueLevel, 'medium');

      result = await service.updateFromSummary(
        studentId: 's-low',
        summary: 'The student feels rested and energetic.',
      );
      expect(result.data!.fatigueLevel, 'low');
    });

    test('still returns merged profile when persistence fails', () async {
      fakeRepo.failSave = true;
      final result = await service.updateFromSummary(
        studentId: 'stu-1',
        summary: 'My goal is to learn Chemistry. Fatigue level is low.',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.goals, isNotEmpty);
      expect(result.data!.fatigueLevel, 'low');
    });

    test('truncates goals longer than 120 chars (behavioral)', () async {
      final longTopic = 'x' * 150;
      final result = await service.updateFromSummary(
        studentId: 'stu-long',
        summary: 'Student will learn $longTopic in 30 days.',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.goals, isNotEmpty);
      expect(result.data!.goals.every((g) => g.length <= 120), isTrue);
    });

    test('falls back to roadmap sentence when no explicit goal matches (behavioral)',
        () async {
      final longRoadmapSentence = 'roadmap ${'y' * 140} for revision';
      final result = await service.updateFromSummary(
        studentId: 'stu-roadmap',
        // Leading '.' exercises the empty-sentence skip; the roadmap
        // sentence itself is >120 chars so it is stored truncated.
        summary: '. The student follows a $longRoadmapSentence plan.',
      );
      expect(result.isSuccess, isTrue);
      expect(result.data!.goals, isNotEmpty);
      expect(result.data!.goals.single.length, lessThanOrEqualTo(120));
      expect(result.data!.goals.single, contains('roadmap'));
    });

    test('extracts analogies and text preferences (behavioral)', () async {
      final result = await service.updateFromSummary(
        studentId: 'stu-methods',
        summary:
            'The student loves analogies and prefers text explanations over diagrams.',
      );
      expect(result.data!.preferredMethods, contains('analogies'));
      expect(result.data!.preferredMethods, contains('text'));
    });

    test('maps reversed high fatigue phrasing to high (behavioral)', () async {
      final result = await service.updateFromSummary(
        studentId: 'stu-fatigue',
        summary: 'The student reports high fatigue after evening study.',
      );
      expect(result.data!.fatigueLevel, 'high');
    });
  });

  group('StudentProfileService.getProfile / buildPromptBlock / clear', () {
    test('getProfile returns stored profile', () async {
      await service.updateFromSummary(
        studentId: 'stu-1',
        summary: 'My goal is to learn Physics. I prefer practice exercises.',
      );
      final loaded = await service.getProfile('stu-1');
      expect(loaded.isSuccess, isTrue);
      expect(loaded.data, isNotNull);
      expect(loaded.data!.goals, isNotEmpty);
    });

    test('buildPromptBlock returns null for empty profile', () {
      final block = service.buildPromptBlock(StudentProfileModel.empty('s'));
      expect(block.isSuccess, isTrue);
      expect(block.data, isNull);
    });

    test('buildPromptBlock renders non-empty profile', () async {
      final updated = await service.updateFromSummary(
        studentId: 'stu-1',
        summary: 'My goal is to learn Chemistry in 60 days.',
      );
      final block = service.buildPromptBlock(updated.data);
      expect(block.isSuccess, isTrue);
      expect(block.data, contains('Student profile'));
      expect(block.data, contains('Chemistry'));
    });

    test('default-constructed service degrades to null when read fails (behavioral)',
        () async {
      // No repository injected: the real repository's box is not open in
      // this test isolate, so getProfile fails and the service must log
      // and return success with null instead of throwing.
      final defaultService = StudentProfileService();
      final loaded = await defaultService.getProfile('stu-unknown');
      expect(loaded.isSuccess, isTrue);
      expect(loaded.data, isNull);
    });

    test('getProfile returns success null when the repository read fails',
        () async {
      fakeRepo.failGet = true;
      final loaded = await service.getProfile('stu-1');
      expect(loaded.isSuccess, isTrue);
      expect(loaded.data, isNull);
    });

    test('clearProfile logs but does not throw when the repository clear fails',
        () async {
      await service.updateFromSummary(
        studentId: 'stu-1',
        summary: 'My goal is to learn Chemistry.',
      );
      fakeRepo.failClear = true;
      final cleared = await service.clearProfile('stu-1');
      // Best-effort clear: failure is logged, the Result still succeeds so
      // callers (e.g. LongTermMemory.clearStudentMemory) never break.
      expect(cleared.isSuccess, isTrue);
    });

    test('clearProfile removes stored signals', () async {
      await service.updateFromSummary(
        studentId: 'stu-1',
        summary: 'My goal is to learn Chemistry.',
      );
      final cleared = await service.clearProfile('stu-1');
      expect(cleared.isSuccess, isTrue);
      final loaded = await service.getProfile('stu-1');
      expect(loaded.isSuccess, isTrue);
      expect(loaded.data, isNull);
    });
  });
}
