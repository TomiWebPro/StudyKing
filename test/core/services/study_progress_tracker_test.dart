import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:studyking/core/data/models/session_model.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/badge_service.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/study_progress_tracker.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/dashboard/data/models/badge_model.dart';
import 'package:studyking/core/data/repositories/attempt_repository.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/student_attempt_model.dart';
import 'package:studyking/core/data/repositories/session_repository.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

class FakeAttemptRepository extends AttemptRepository {
  final List<StudentAttempt> _attempts = [];
  bool shouldThrow = false;

  void setAttempts(List<StudentAttempt> attempts) {
    _attempts.clear();
    _attempts.addAll(attempts);
  }

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<StudentAttempt>>> getByStudent(String studentId) async {
    if (shouldThrow) return Result.failure('repo_error');
    return Result.success(_attempts.where((a) => a.studentId == studentId).toList());
  }

  @override
  Future<Result<void>> create(StudentAttempt attempt) async {
    if (shouldThrow) return Result.failure('repo_error');
    _attempts.add(attempt);
    return Result.success(null);
  }

  @override
  Future<Result<StudentAttempt?>> get(String id) async {
    if (shouldThrow) return Result.failure('repo_error');
    return Result.success(_attempts.where((a) => a.id == id).firstOrNull);
  }

  @override
  Future<Result<List<StudentAttempt>>> getAll() async {
    if (shouldThrow) return Result.failure('repo_error');
    return Result.success(_attempts);
  }

  @override
  Future<Result<List<StudentAttempt>>> getByStudentAndSubject(String studentId, String subjectId) async {
    if (shouldThrow) return Result.failure('repo_error');
    return Result.success(_attempts.where((a) => a.studentId == studentId && a.subjectId == subjectId).toList());
  }

  @override
  Future<Result<List<StudentAttempt>>> getByQuestion(String questionId) async {
    if (shouldThrow) return Result.failure('repo_error');
    return Result.success(_attempts.where((a) => a.questionId == questionId).toList());
  }

  @override
  Future<Result<List<StudentAttempt>>> getBySubject(String subjectId) async {
    if (shouldThrow) return Result.failure('repo_error');
    return Result.success(_attempts.where((a) => a.subjectId == subjectId).toList());
  }

  @override
  Future<Result<Map<String, dynamic>>> getSubjectStats(String subjectId) async {
    if (shouldThrow) return Result.failure('repo_error');
    return Result.success({});
  }

  @override
  Future<Result<void>> delete(String id) async {
    if (shouldThrow) return Result.failure('repo_error');
    _attempts.removeWhere((a) => a.id == id);
    return Result.success(null);
  }
}

class _FixedClock implements Clock {
  final DateTime fixed;

  _FixedClock(this.fixed);

  @override
  DateTime now() => fixed;
}

class FakeSessionRepository extends SessionRepository {
  final List<Session> _sessions = [];
  bool shouldThrow = false;

  void setSessions(List<Session> sessions) {
    _sessions.clear();
    _sessions.addAll(sessions);
  }

  @override
  Future<Result<List<Session>>> getByStudent(String studentId) async {
    if (shouldThrow) {
      return Result.failure('repo_error', errorKind: ResultErrorKind.unreadableFile);
    }
    return Result.success(
        _sessions.where((s) => s.studentId == studentId).toList());
  }
}

class FakeQuestionRepository extends QuestionRepository {
  final Map<String, Question> _questions = {};

  void addQuestion(Question question) {
    _questions[question.id] = question;
  }

  @override
  Future<Result<Question?>> get(String key) async {
    return Result.success(_questions[key]);
  }
}

Question _productionQuestion(String id, String topicId) {
  final now = DateTime.now();
  return Question(
    id: id,
    text: 'Question $id',
    type: QuestionType.singleChoice,
    subjectId: 'subject1',
    topicId: topicId,
    createdAt: now,
    updatedAt: now,
  );
}

class _BadgeModelAdapter extends TypeAdapter<BadgeModel> {
  @override
  final int typeId = 31;

  @override
  BadgeModel read(BinaryReader reader) {
    final id = reader.readString();
    final studentId = reader.readString();
    final name = reader.readString();
    final description = reader.readString();
    final iconName = reader.readString();
    final category = reader.readString();
    final unlockedAt = DateTime.fromMillisecondsSinceEpoch(reader.readInt());
    Map<String, dynamic>? criteria;
    if (reader.readBool()) {
      criteria = Map<String, dynamic>.from(jsonDecode(reader.readString()) as Map);
    }
    return BadgeModel(
      id: id,
      studentId: studentId,
      name: name,
      description: description,
      iconName: iconName,
      category: category,
      unlockedAt: unlockedAt,
      criteria: criteria,
    );
  }

  @override
  void write(BinaryWriter writer, BadgeModel obj) {
    writer.writeString(obj.id);
    writer.writeString(obj.studentId);
    writer.writeString(obj.name);
    writer.writeString(obj.description);
    writer.writeString(obj.iconName);
    writer.writeString(obj.category);
    writer.writeInt(obj.unlockedAt.millisecondsSinceEpoch);
    writer.writeBool(obj.criteria != null);
    if (obj.criteria != null) {
      writer.writeString(jsonEncode(obj.criteria));
    }
  }
}

class FakeMasteryGraphService extends MasteryGraphService {
  List<MasteryState> _weakTopics = [];
  MasteryState? _topicMastery;
  List<MasteryState> _allMastery = [];

  void setWeakTopics(List<MasteryState> topics) {
    _weakTopics = topics;
  }

  void setTopicMastery(MasteryState state) {
    _topicMastery = state;
  }

  void setAllMastery(List<MasteryState> states) {
    _allMastery = states;
  }

  @override
  Future<Result<List<MasteryState>>> getWeakTopics(String studentId, {String? subjectId}) async {
    return Result.success(_weakTopics);
  }

  @override
  Future<Result<MasteryState>> getTopicMastery(String studentId, String topicId) async {
    if (_topicMastery != null) {
      return Result.success(_topicMastery!);
    }
    return Result.failure('No topic mastery set');
  }

  @override
  Future<Result<List<MasteryState>>> getAllTopicMastery(String studentId) async {
    return Result.success(_allMastery);
  }

  @override
  Future<Result<void>> init() async => Result.success(null);
}

/// Minimal RFC 4180-style row parser: quoted fields keep their content
/// verbatim, and anything between a closing quote and the next comma is
/// appended to the field (which is exactly how the stray-space bug
/// surfaced as `3 ` instead of `3`).
List<String> _parseCsvRow(String line) {
  final fields = <String>[];
  final buffer = StringBuffer();
  var inQuotes = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (inQuotes) {
      if (ch == '"') {
        inQuotes = false;
      } else {
        buffer.write(ch);
      }
    } else if (ch == '"') {
      inQuotes = true;
    } else if (ch == ',') {
      fields.add(buffer.toString());
      buffer.clear();
    } else {
      buffer.write(ch);
    }
  }
  fields.add(buffer.toString());
  return fields;
}

List<String> _capturedLogs = [];
void _installLogCapture() {
  _capturedLogs = [];
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message != null) _capturedLogs.add(message);
  };
}

void _uninstallLogCapture() {
  debugPrint = debugPrintThrottled;
}

void main() {
  late String hivePath;

  setUpAll(() {
    hivePath = Directory.systemTemp.createTempSync('tracker_test_').path;
    Hive.init(hivePath);
    Hive.registerAdapter(_BadgeModelAdapter());
  });

  tearDownAll(() async {
    await Hive.close();
    if (hivePath.isNotEmpty) {
      await Directory(hivePath).delete(recursive: true);
    }
  });

  group('StudyProgressTracker', () {
    late StudyProgressTracker tracker;
    late FakeAttemptRepository mockRepo;
    late FakeSessionRepository mockSessionRepo;

    late FakeMasteryGraphService mockMasteryService;

    setUp(() {
      mockRepo = FakeAttemptRepository();
      mockSessionRepo = FakeSessionRepository();
      mockMasteryService = FakeMasteryGraphService();
      tracker = StudyProgressTracker(
        attemptRepo: mockRepo,
        sessionRepo: mockSessionRepo,
        masteryService: mockMasteryService,
        l10n: lookupAppLocalizations(const Locale('en')),
      );
    });

    group('getOverallStats', () {
      test('returns stats with zero values for no attempts', () async {
        mockRepo.setAttempts([]);

        final stats = await tracker.getOverallStats('student1');

        expect(stats.data!['totalAttempts'], equals(0));
        expect(stats.data!['correctAttempts'], equals(0));
        expect(stats.data!['accuracy'], equals(0));
        expect(stats.data!['avgTimePerQuestion'], equals(0));
        expect(stats.data!['weeklyActivity'], equals(0));
        expect(stats.data!['dailyActivity'], equals(0));
        expect(stats.data!['topicsStudied'], equals(0));
      });

      test('calculates correct accuracy', () async {
        final now = DateTime.now();
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q1', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a2', studentId: 'student1', questionId: 'q2', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a3', studentId: 'student1', questionId: 'q3', isCorrect: false, timeSpentMs: 3000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a4', studentId: 'student1', questionId: 'q4', isCorrect: false, timeSpentMs: 3000, timestamp: now, subjectId: 'math'),
        ]);

        final stats = await tracker.getOverallStats('student1');

        expect(stats.data!['accuracy'], equals(50));
      });

      test('exposes unrounded accuracy for threshold checks (#1264)', () async {
        final now = DateTime.now();
        // 179/200 = 89.5%: rounds to 90 for display but is below the 90%
        // badge threshold.
        mockRepo.setAttempts([
          for (var i = 0; i < 200; i++)
            StudentAttempt(
              id: 'a$i',
              studentId: 'student1',
              questionId: 'q$i',
              isCorrect: i < 179,
              timeSpentMs: 1000,
              timestamp: now,
              subjectId: 'math',
            ),
        ]);

        final stats = await tracker.getOverallStats('student1');

        expect(stats.data!['accuracy'], equals(90));
        expect(stats.data!['accuracyExact'], closeTo(89.5, 0.0001));
        expect(stats.data!['accuracyExact'], lessThan(90));
      });

      test('calculates average time per question', () async {
        final now = DateTime.now();
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q1', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a2', studentId: 'student1', questionId: 'q2', isCorrect: true, timeSpentMs: 10000, timestamp: now, subjectId: 'math'),
        ]);

        final stats = await tracker.getOverallStats('student1');

        expect(stats.data!['avgTimePerQuestion'], equals(8));
      });

      test('calculates total study time in hours', () async {
        final now = DateTime.now();
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q1', isCorrect: true, timeSpentMs: 1800000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a2', studentId: 'student1', questionId: 'q2', isCorrect: true, timeSpentMs: 1800000, timestamp: now, subjectId: 'math'),
        ]);

        final stats = await tracker.getOverallStats('student1');

        expect(stats.data!['totalStudyTimeHours'], equals(1.0));
      });

      test('counts weekly activity', () async {
        final now = DateTime.now();
        final weekAgo = now.subtract(const Duration(days: 3));
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q1', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a2', studentId: 'student1', questionId: 'q2', isCorrect: true, timeSpentMs: 5000, timestamp: weekAgo, subjectId: 'math'),
        ]);

        final stats = await tracker.getOverallStats('student1');

        expect(stats.data!['weeklyActivity'], greaterThanOrEqualTo(1));
      });

      test('counts daily activity', () async {
        final now = DateTime.now();
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q1', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a2', studentId: 'student1', questionId: 'q2', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
        ]);

        final stats = await tracker.getOverallStats('student1');

        expect(stats.data!['dailyActivity'], equals(2));
      });

      test('week-scoped stats use the calendar week from the injected clock (#1148)',
          () async {
        // Wednesday 2026-06-03: the calendar week runs Mon 2026-06-01 to
        // Mon 2026-06-08.
        tracker = StudyProgressTracker(
          attemptRepo: mockRepo,
          sessionRepo: mockSessionRepo,
          masteryService: mockMasteryService,
          clock: _FixedClock(DateTime(2026, 6, 3, 12)),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
        mockRepo.setAttempts([
          StudentAttempt(
            id: 'in',
            studentId: 'student1',
            questionId: 'q1',
            isCorrect: true,
            timeSpentMs: 3600000,
            timestamp: DateTime(2026, 6, 2, 9),
            subjectId: 'math',
          ),
          // Previous Sunday: inside a rolling 7 days, outside the calendar
          // week that started on Monday.
          StudentAttempt(
            id: 'out',
            studentId: 'student1',
            questionId: 'q2',
            isCorrect: false,
            timeSpentMs: 7200000,
            timestamp: DateTime(2026, 5, 31, 23),
            subjectId: 'math',
          ),
        ]);
        mockSessionRepo.setSessions([
          Session(
            id: 's-in',
            studentId: 'student1',
            type: SessionType.focus,
            startTime: DateTime(2026, 6, 3, 8),
            actualDurationMs: 1800000,
          ),
          Session(
            id: 's-out',
            studentId: 'student1',
            type: SessionType.focus,
            startTime: DateTime(2026, 5, 31, 8),
            actualDurationMs: 3600000,
          ),
        ]);

        final stats = await tracker.getOverallStats('student1');

        expect(stats.data!['weeklyActivity'], 1);
        expect(stats.data!['weeklyAccuracy'], 100);
        expect(stats.data!['weeklyStudyTimeHours'], closeTo(1.5, 1e-9));
        // Lifetime fields still cover the whole history.
        expect(stats.data!['accuracy'], 50);
        expect(
          stats.data!['totalStudyTimeHours'],
          closeTo((3600000 + 7200000 + 1800000 + 3600000) / 3600000, 1e-9),
        );
      });

      test('weekStart scopes the weekly figures to an explicit completed week (#4087)',
          () async {
        // Monday 2026-06-08: the completed week is Mon 2026-06-01 to
        // Mon 2026-06-08, the running week starts today.
        tracker = StudyProgressTracker(
          attemptRepo: mockRepo,
          sessionRepo: mockSessionRepo,
          masteryService: mockMasteryService,
          clock: _FixedClock(DateTime(2026, 6, 8, 9)),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
        mockRepo.setAttempts([
          StudentAttempt(
            id: 'completed-wed',
            studentId: 'student1',
            questionId: 'q1',
            isCorrect: true,
            timeSpentMs: 1000,
            timestamp: DateTime(2026, 6, 3, 9),
            subjectId: 'math',
          ),
          StudentAttempt(
            id: 'completed-sun',
            studentId: 'student1',
            questionId: 'q2',
            isCorrect: false,
            timeSpentMs: 1000,
            timestamp: DateTime(2026, 6, 7, 20),
            subjectId: 'math',
          ),
          // Running week: outside the requested completed week.
          StudentAttempt(
            id: 'running-mon',
            studentId: 'student1',
            questionId: 'q3',
            isCorrect: true,
            timeSpentMs: 1000,
            timestamp: DateTime(2026, 6, 8, 8),
            subjectId: 'math',
          ),
          // Week before: also outside.
          StudentAttempt(
            id: 'before',
            studentId: 'student1',
            questionId: 'q4',
            isCorrect: true,
            timeSpentMs: 1000,
            timestamp: DateTime(2026, 5, 31, 23),
            subjectId: 'math',
          ),
        ]);

        final stats = await tracker.getOverallStats(
          'student1',
          weekStart: DateTime(2026, 6, 1),
        );

        expect(stats.data!['weeklyActivity'], 2);
        expect(stats.data!['weeklyAccuracy'], 50);
        // Without the override the running week would report one attempt.
        final running = await tracker.getOverallStats('student1');
        expect(running.data!['weeklyActivity'], 1);
      });

      test('includes session study time in total study time', () async {
        mockRepo.setAttempts([]);
        final now = DateTime.now();
        mockSessionRepo.setSessions([
          Session(
            id: 's1',
            studentId: 'student1',
            type: SessionType.focus,
            startTime: now,
            actualDurationMs: 3600000,
          ),
          Session(
            id: 's2',
            studentId: 'student1',
            type: SessionType.tutoring,
            startTime: now,
            actualDurationMs: 1800000,
          ),
        ]);

        final stats = await tracker.getOverallStats('student1');

        expect(stats.data!['totalStudyTimeHours'], equals(1.5));
        expect(stats.data!['sessionCount'], equals(2));
        expect(stats.data!['focusSessionCount'], equals(1));
        expect(stats.data!['tutorSessionCount'], equals(1));
      });

      test('a failed session read is logged and propagated (#1495)',
          () async {
        _installLogCapture();
        addTearDown(_uninstallLogCapture);
        mockRepo.setAttempts([]);
        mockSessionRepo.shouldThrow = true;

        final stats = await tracker.getOverallStats('student1');

        expect(stats.isFailure, isTrue);
        expect(stats.error, 'repo_error');
        expect(stats.errorKind, ResultErrorKind.unreadableFile);
        expect(
          _capturedLogs.any((l) =>
              l.contains('[W]') &&
              l.contains('getByStudent sessions failed') &&
              l.contains('repo_error')),
          isTrue,
        );
      });

      test('counts a practice session and its attempts once (#530)', () async {
        // The #530 parity fixture: 1 practice session (10 min) + 3 attempts
        // inside it (6 min) + 1 booked lesson (planned 60 min, actual 0) +
        // 1 focus session (30 min) -> 40 min. The old arithmetic (raw
        // session durations + every attempt) reported 46 min.
        tracker = StudyProgressTracker(
          attemptRepo: mockRepo,
          sessionRepo: mockSessionRepo,
          masteryService: mockMasteryService,
          clock: _FixedClock(DateTime(2026, 6, 3, 12)),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
        final day = DateTime(2026, 6, 3);
        mockSessionRepo.setSessions([
          Session(
            id: 'practice',
            studentId: 'student1',
            type: SessionType.practice,
            startTime: day.add(const Duration(hours: 9)),
            endTime: day.add(const Duration(hours: 9, minutes: 10)),
            actualDurationMs: const Duration(minutes: 10).inMilliseconds,
            status: SessionStatus.completed,
            completed: true,
          ),
          Session(
            id: 'booked',
            studentId: 'student1',
            type: SessionType.tutoring,
            startTime: day.add(const Duration(hours: 10)),
            plannedDurationMinutes: 60,
            status: SessionStatus.planned,
          ),
          Session(
            id: 'focus',
            studentId: 'student1',
            type: SessionType.focus,
            startTime: day.add(const Duration(hours: 8)),
            endTime: day.add(const Duration(hours: 8, minutes: 30)),
            actualDurationMs: const Duration(minutes: 30).inMilliseconds,
            status: SessionStatus.completed,
            completed: true,
          ),
        ]);
        mockRepo.setAttempts([
          for (var i = 0; i < 3; i++)
            StudentAttempt(
              id: 'a$i',
              studentId: 'student1',
              questionId: 'q$i',
              isCorrect: true,
              subjectId: 'math',
              timeSpentMs: const Duration(minutes: 2).inMilliseconds,
              timestamp: day.add(Duration(hours: 9, minutes: 2 + i * 3)),
            ),
        ]);

        final stats = await tracker.getOverallStats('student1');

        expect(
          stats.data!['totalStudyTimeHours'],
          closeTo(40 / 60, 1e-9),
        );
        expect(
          stats.data!['weeklyStudyTimeHours'],
          closeTo(40 / 60, 1e-9),
        );
        expect(stats.data!['sessionCount'], equals(3));
        expect(stats.data!['focusSessionCount'], equals(1));
        expect(stats.data!['tutorSessionCount'], equals(1));
      });

      test('counts unique topics studied', () async {
        final now = DateTime.now();
        final questionRepo = FakeQuestionRepository();
        questionRepo.addQuestion(_productionQuestion('q_1700000000000_0', 'topic_math'));
        questionRepo.addQuestion(_productionQuestion('q_1700000000001_0', 'topic_math'));
        questionRepo.addQuestion(_productionQuestion('q_1700000000002_0', 'topic_science'));
        tracker = StudyProgressTracker(
          attemptRepo: mockRepo,
          sessionRepo: mockSessionRepo,
          masteryService: mockMasteryService,
          questionRepo: questionRepo,
          l10n: lookupAppLocalizations(const Locale('en')),
        );
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q_1700000000000_0', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a2', studentId: 'student1', questionId: 'q_1700000000001_0', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a3', studentId: 'student1', questionId: 'q_1700000000002_0', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'science'),
        ]);

        final stats = await tracker.getOverallStats('student1');

        expect(stats.data!['topicsStudied'], equals(2));
      });

      test('does not collapse production question IDs into a single topic (regression)', () async {
        // Production question IDs (IdGenerator.generate('q')) embed no topic
        // information, so the distinct-topic count must come from the joined
        // questions — not from the shared "q" ID prefix.
        final now = DateTime.now();
        final questionRepo = FakeQuestionRepository();
        questionRepo.addQuestion(_productionQuestion('q_1700000000000_0', 'topic_algebra'));
        questionRepo.addQuestion(_productionQuestion('q_1700000000001_0', 'topic_algebra'));
        questionRepo.addQuestion(_productionQuestion('q_1700000000002_0', 'topic_geometry'));
        questionRepo.addQuestion(_productionQuestion('q_1700000000003_0', 'topic_statistics'));
        tracker = StudyProgressTracker(
          attemptRepo: mockRepo,
          sessionRepo: mockSessionRepo,
          masteryService: mockMasteryService,
          questionRepo: questionRepo,
          l10n: lookupAppLocalizations(const Locale('en')),
        );
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q_1700000000000_0', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a2', studentId: 'student1', questionId: 'q_1700000000001_0', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a3', studentId: 'student1', questionId: 'q_1700000000002_0', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a4', studentId: 'student1', questionId: 'q_1700000000003_0', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
        ]);

        final stats = await tracker.getOverallStats('student1');

        expect(stats.data!['topicsStudied'], equals(3));
      });

      test('counts the same topic once across multiple attempts', () async {
        final now = DateTime.now();
        final questionRepo = FakeQuestionRepository();
        questionRepo.addQuestion(_productionQuestion('q_1700000000000_0', 'topic_algebra'));
        questionRepo.addQuestion(_productionQuestion('q_1700000000001_0', 'topic_algebra'));
        tracker = StudyProgressTracker(
          attemptRepo: mockRepo,
          sessionRepo: mockSessionRepo,
          masteryService: mockMasteryService,
          questionRepo: questionRepo,
          l10n: lookupAppLocalizations(const Locale('en')),
        );
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q_1700000000000_0', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a2', studentId: 'student1', questionId: 'q_1700000000001_0', isCorrect: false, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
        ]);

        final stats = await tracker.getOverallStats('student1');

        expect(stats.data!['topicsStudied'], equals(1));
      });

      test('falls back to question ID prefix when no question repository is wired', () async {
        final now = DateTime.now();
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'math_q1', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a2', studentId: 'student1', questionId: 'science_q1', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'science'),
        ]);

        final stats = await tracker.getOverallStats('student1');

        expect(stats.data!['topicsStudied'], equals(2));
      });

      test('falls back to question ID prefix when questions cannot be resolved', () async {
        final now = DateTime.now();
        // Repository is wired but holds none of the attempted questions.
        tracker = StudyProgressTracker(
          attemptRepo: mockRepo,
          sessionRepo: mockSessionRepo,
          masteryService: mockMasteryService,
          questionRepo: FakeQuestionRepository(),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'math_q1', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a2', studentId: 'student1', questionId: 'science_q1', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'science'),
        ]);

        final stats = await tracker.getOverallStats('student1');

        expect(stats.data!['topicsStudied'], equals(2));
      });
    });

    group('getTopicProgress', () {
      test('returns empty progress for no attempts', () async {
        mockRepo.setAttempts([]);

        final progress = await tracker.getTopicProgress('student1', 'topic1');

        expect(progress.data!['topicId'], equals('topic1'));
        expect(progress.data!['attempts'], equals(0));
        expect(progress.data!['accuracy'], equals(0.0));
        expect(progress.data!['timeSpentMinutes'], equals(0));
      });

      test('calculates topic progress correctly', () async {
        final now = DateTime.now();
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'topic1_q1', isCorrect: true, timeSpentMs: 60000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a2', studentId: 'student1', questionId: 'topic1_q2', isCorrect: true, timeSpentMs: 60000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a3', studentId: 'student1', questionId: 'topic1_q3', isCorrect: false, timeSpentMs: 60000, timestamp: now, subjectId: 'math'),
        ]);

        final progress = await tracker.getTopicProgress('student1', 'topic1');

        expect(progress.data!['attempts'], equals(3));
        expect(progress.data!['accuracy'], equals(67));
        expect(progress.data!['timeSpentMinutes'], equals(3));
      });

      test('includes last attempted timestamp', () async {
        final now = DateTime.now();
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'topic1_q1', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
        ]);

        final progress = await tracker.getTopicProgress('student1', 'topic1');

        expect(progress.data!['lastAttempted'], isNotNull);
      });

      test('reports the chronologically latest attempt as lastAttempted', () async {
        // Attempts are stored under keys '<questionId>_<timestamp>', so the
        // repository returns them grouped by question ID, not by time. The
        // chronologically latest attempt (10:00) belongs to the
        // lexicographically smaller question ID, so a `.last` would wrongly
        // report 09:00.
        final t10 = DateTime(2024, 1, 1, 10, 0);
        final t9 = DateTime(2024, 1, 1, 9, 0);
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'topic1_q_a', isCorrect: true, timeSpentMs: 5000, timestamp: t10, subjectId: 'math'),
          StudentAttempt(id: 'a2', studentId: 'student1', questionId: 'topic1_q_b', isCorrect: false, timeSpentMs: 5000, timestamp: t9, subjectId: 'math'),
        ]);

        final progress = await tracker.getTopicProgress('student1', 'topic1');

        expect(progress.data!['lastAttempted'], equals(t10.toIso8601String()));
      });

      test('resolves topic attempts through the question repository (production IDs)', () async {
        // Production question IDs (IdGenerator.generate('q')) embed no topic
        // information, so attempts must be joined to their questions to find
        // the topic's attempts.
        final now = DateTime.now();
        final questionRepo = FakeQuestionRepository();
        questionRepo.addQuestion(_productionQuestion('q_1700000000000_0', 'topic_algebra'));
        questionRepo.addQuestion(_productionQuestion('q_1700000000001_0', 'topic_algebra'));
        questionRepo.addQuestion(_productionQuestion('q_1700000000002_0', 'topic_geometry'));
        tracker = StudyProgressTracker(
          attemptRepo: mockRepo,
          sessionRepo: mockSessionRepo,
          masteryService: mockMasteryService,
          questionRepo: questionRepo,
          l10n: lookupAppLocalizations(const Locale('en')),
        );
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q_1700000000000_0', isCorrect: true, timeSpentMs: 60000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a2', studentId: 'student1', questionId: 'q_1700000000001_0', isCorrect: false, timeSpentMs: 60000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a3', studentId: 'student1', questionId: 'q_1700000000002_0', isCorrect: true, timeSpentMs: 60000, timestamp: now, subjectId: 'math'),
        ]);

        final progress = await tracker.getTopicProgress('student1', 'topic_algebra');

        expect(progress.data!['attempts'], equals(2));
        expect(progress.data!['accuracy'], equals(50));
        expect(progress.data!['timeSpentMinutes'], equals(2));
      });

      test('excludes attempts belonging to other topics', () async {
        final now = DateTime.now();
        final questionRepo = FakeQuestionRepository();
        questionRepo.addQuestion(_productionQuestion('q_1700000000000_0', 'topic_algebra'));
        questionRepo.addQuestion(_productionQuestion('q_1700000000002_0', 'topic_geometry'));
        tracker = StudyProgressTracker(
          attemptRepo: mockRepo,
          sessionRepo: mockSessionRepo,
          masteryService: mockMasteryService,
          questionRepo: questionRepo,
          l10n: lookupAppLocalizations(const Locale('en')),
        );
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q_1700000000000_0', isCorrect: true, timeSpentMs: 60000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a2', studentId: 'student1', questionId: 'q_1700000000002_0', isCorrect: true, timeSpentMs: 60000, timestamp: now, subjectId: 'math'),
        ]);

        final progress = await tracker.getTopicProgress('student1', 'topic_geometry');

        expect(progress.data!['attempts'], equals(1));
        expect(progress.data!['accuracy'], equals(100));
      });

      test('falls back to substring match when questions cannot be resolved', () async {
        final now = DateTime.now();
        // Repository is wired but holds none of the attempted questions.
        tracker = StudyProgressTracker(
          attemptRepo: mockRepo,
          sessionRepo: mockSessionRepo,
          masteryService: mockMasteryService,
          questionRepo: FakeQuestionRepository(),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'topic1_q1', isCorrect: true, timeSpentMs: 60000, timestamp: now, subjectId: 'math'),
        ]);

        final progress = await tracker.getTopicProgress('student1', 'topic1');

        expect(progress.data!['attempts'], equals(1));
      });

      test('getTopicMasteryLevelEnum fallback uses joined topic stats', () async {
        // No mastery-graph entry: the level must come from the joined
        // topic stats — browsing (attempts >= 1), not novice.
        final now = DateTime.now();
        final questionRepo = FakeQuestionRepository();
        questionRepo.addQuestion(_productionQuestion('q_1700000000000_0', 'topic_algebra'));
        questionRepo.addQuestion(_productionQuestion('q_1700000000001_0', 'topic_algebra'));
        tracker = StudyProgressTracker(
          attemptRepo: mockRepo,
          sessionRepo: mockSessionRepo,
          masteryService: mockMasteryService,
          questionRepo: questionRepo,
          l10n: lookupAppLocalizations(const Locale('en')),
        );
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q_1700000000000_0', isCorrect: true, timeSpentMs: 60000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a2', studentId: 'student1', questionId: 'q_1700000000001_0', isCorrect: false, timeSpentMs: 60000, timestamp: now, subjectId: 'math'),
        ]);

        final level = await tracker.getTopicMasteryLevelEnum('topic_algebra', studentId: 'student1');

        expect(level.data, equals(MasteryLevel.browsing));
      });
    });

    group('getWeeklyTrend', () {
      test('returns trend data anchored on Monday calendar weeks', () async {
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q1', isCorrect: true, timeSpentMs: 5000, timestamp: DateTime(2026, 10, 7), subjectId: 'math'),
        ]);

        final trend = await tracker.getWeeklyTrend(4,
            studentId: 'student1', now: DateTime(2026, 10, 7, 12));

        expect(trend.data, hasLength(4));
        for (final entry in trend.data!) {
          expect((entry['weekStart'] as DateTime).weekday, DateTime.monday,
              reason: 'every bucket starts on a Monday');
        }
        expect(trend.data![0]['attempts'], 1);
        expect(trend.data![0]['weekStart'], DateTime(2026, 10, 5));
      });

      test('assigns attempts on week boundaries to exactly one calendar week', () async {
        // now = Wednesday 2026-10-07, ISO 2026-W41.
        final now = DateTime(2026, 10, 7, 12);
        mockRepo.setAttempts([
          // Sunday 2026-10-04 23:59 is the last moment of W40.
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q1', isCorrect: true, timeSpentMs: 5000, timestamp: DateTime(2026, 10, 4, 23, 59), subjectId: 'math'),
          // Monday 2026-09-28 00:00 starts W40.
          StudentAttempt(id: 'a2', studentId: 'student1', questionId: 'q2', isCorrect: false, timeSpentMs: 5000, timestamp: DateTime(2026, 9, 28), subjectId: 'math'),
          // Monday 2026-10-05 00:00 and one minute later start W41.
          StudentAttempt(id: 'a3', studentId: 'student1', questionId: 'q3', isCorrect: true, timeSpentMs: 5000, timestamp: DateTime(2026, 10, 5), subjectId: 'math'),
          StudentAttempt(id: 'a4', studentId: 'student1', questionId: 'q4', isCorrect: true, timeSpentMs: 5000, timestamp: DateTime(2026, 10, 5, 0, 1), subjectId: 'math'),
        ]);

        final trend = await tracker.getWeeklyTrend(3,
            studentId: 'student1', now: now);

        // Half-open windows: no attempt counted twice, none dropped.
        expect(trend.data!.map((w) => w['attempts']).toList(), [2, 2, 0]);
        expect(trend.data![0]['weekStart'], DateTime(2026, 10, 5));
        expect(trend.data![1]['weekStart'], DateTime(2026, 9, 28));
      });

      test('labels each week with its ISO week number, not the calendar month', () async {
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q1', isCorrect: true, timeSpentMs: 5000, timestamp: DateTime(2026, 10, 11), subjectId: 'math'),
        ]);

        // now = Sunday 2026-10-11 → entry 0's week starts Monday
        // 2026-10-05, which is in calendar month 10 but ISO week 41.
        // The expected labels are fixed known ISO dates, not a mirror
        // of the production formula.
        final trend = await tracker.getWeeklyTrend(2,
            studentId: 'student1', now: DateTime(2026, 10, 11));

        final weekStart = trend.data![0]['weekStart'] as DateTime;
        expect((weekStart.year, weekStart.month, weekStart.day), (2026, 10, 5));
        expect(trend.data![0]['month'], 10);
        expect(trend.data![0]['weekNumber'], 41);
        expect(trend.data![0]['week'], 2026);
        expect(trend.data![1]['weekNumber'], 40);
        for (final entry in trend.data!) {
          expect(entry['weekNumber'], inInclusiveRange(1, 53));
        }
      });

      test('computes improvement over the previous week, not the current week',
          () async {
        // now = Wednesday 2026-10-07, ISO 2026-W41; each pair sits
        // inside one calendar week so the bucket is unambiguous.
        final now = DateTime(2026, 10, 7, 12);
        mockRepo.setAttempts([
          // Current week (i = 0): 2/2 correct → 100%.
          StudentAttempt(id: 'c1', studentId: 'student1', questionId: 'q1', isCorrect: true, timeSpentMs: 5000, timestamp: DateTime(2026, 10, 7), subjectId: 'math'),
          StudentAttempt(id: 'c2', studentId: 'student1', questionId: 'q2', isCorrect: true, timeSpentMs: 5000, timestamp: DateTime(2026, 10, 5), subjectId: 'math'),
          // One week ago (i = 1): 1/2 correct → 50%.
          StudentAttempt(id: 'w1', studentId: 'student1', questionId: 'q3', isCorrect: true, timeSpentMs: 5000, timestamp: DateTime(2026, 9, 30), subjectId: 'math'),
          StudentAttempt(id: 'w2', studentId: 'student1', questionId: 'q4', isCorrect: false, timeSpentMs: 5000, timestamp: DateTime(2026, 9, 29), subjectId: 'math'),
          // Two weeks ago (i = 2): 0/2 correct → 0%.
          StudentAttempt(id: 'o1', studentId: 'student1', questionId: 'q5', isCorrect: false, timeSpentMs: 5000, timestamp: DateTime(2026, 9, 23), subjectId: 'math'),
          StudentAttempt(id: 'o2', studentId: 'student1', questionId: 'q6', isCorrect: false, timeSpentMs: 5000, timestamp: DateTime(2026, 9, 22), subjectId: 'math'),
        ]);

        final trend = await tracker.getWeeklyTrend(3,
            studentId: 'student1', now: now);

        final improvements =
            trend.data!.map((w) => w['improvement'] as num).toList();
        // Current week (100%) vs one week ago (50%) → +50.
        expect(improvements[0], 50.0);
        // One week ago (50%) vs two weeks ago (0%) → +50.
        expect(improvements[1], 50.0);
        // Oldest week has no earlier period to compare against.
        expect(improvements[2], 0.0);
      });

      test('does not count future-dated attempts in the current week', () async {
        final now = DateTime(2026, 10, 7, 12);
        // One hour later is still inside the current calendar week, so
        // only the "never in the future" guard can exclude it.
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q1', isCorrect: true, timeSpentMs: 5000, timestamp: now.add(const Duration(hours: 1)), subjectId: 'math'),
        ]);

        final trend = await tracker.getWeeklyTrend(4,
            studentId: 'student1', now: now);

        final counts = trend.data!.map((w) => w['attempts'] as int).toList();
        expect(counts.reduce((a, b) => a + b), 0);
      });

      test('returns one zeroed week per requested week when no attempts', () async {
        mockRepo.setAttempts([]);

        final trend = await tracker.getWeeklyTrend(4);

        expect(trend.isSuccess, isTrue);
        expect(trend.data, hasLength(4));
        for (final week in trend.data!) {
          expect(week['attempts'], 0);
          expect(week['accuracy'], 0);
          expect(week['improvement'], 0.0);
          expect(week['isGap'], isFalse,
              reason: 'no prior data means empty weeks are not gaps');
        }
      });

      test('keeps strict most-recent-first order for large windows (no year-only re-sort)',
          () async {
        mockRepo.setAttempts([]);

        // 104 weeks always spans a >=52-week same-calendar-year
        // partition on every date, which is above the 34-element
        // threshold where Dart's unstable List.sort reorders
        // equal-key (same-year) entries. The loop must emit
        // entries in generation order (i = 0 is the current
        // week) because the CSV exporters emit rows in list order
        // and consumers read entry 0 as the current week.
        final now = DateTime(2026, 1, 4, 12);
        final trend = await tracker.getWeeklyTrend(104,
            studentId: 'student1', now: now);

        expect(trend.data, hasLength(104));
        DateTime? previous;
        for (final entry in trend.data!) {
          final weekStart = entry['weekStart'] as DateTime;
          expect(entry['month'], equals(weekStart.month));
          expect(entry['weekNumber'], inInclusiveRange(1, 53));
          if (previous != null) {
            // Calendar-day gap, not elapsed time: a DST transition
            // between two week starts makes the raw difference 6d23h.
            final gap = DateTime.utc(previous.year, previous.month, previous.day)
                .difference(
                    DateTime.utc(weekStart.year, weekStart.month, weekStart.day))
                .inDays;
            expect(gap, 7, reason: 'entries are strictly newest-first');
          }
          previous = weekStart;
        }

        // Fixed known boundary: entry 0 starts Monday 2025-12-29,
        // which is ISO 2026-W01 even though its Monday is in 2025.
        expect(trend.data![0]['week'], 2026);
        expect(trend.data![0]['weekNumber'], 1);
      });

      test('week numbers match ISO 8601 across a spring-forward '
          'transition in a fixed DST timezone', () async {
        tz_data.initializeTimeZones();
        final berlin = tz.getLocation('Europe/Berlin');
        // Europe/Berlin springs forward on Sunday 2026-03-29
        // (02:00 -> 03:00) and falls back on Sunday 2026-10-25.
        // Each pinned date maps to the calendar week containing it;
        // the expected ISO week numbers are fixed known values, not a
        // mirror of the production formula. Before the calendar-week
        // fix, every week between the two transitions came out one
        // week too few because the Thursday-to-first-Thursday
        // difference is elapsed time, which loses an hour across the
        // spring-forward transition and truncates inDays by one.
        final cases = <(DateTime, int)>[
          // Before spring-forward: unaffected.
          (tz.TZDateTime(berlin, 2026, 3, 25), 13),
          // The week containing the transition and every
          // week after it, up to fall-back.
          (tz.TZDateTime(berlin, 2026, 3, 30), 14),
          (tz.TZDateTime(berlin, 2026, 4, 1), 14),
          (tz.TZDateTime(berlin, 2026, 6, 15), 25),
          (tz.TZDateTime(berlin, 2026, 10, 20), 43),
          // After fall-back the elapsed-time error cancels
          // out and the value is correct again.
          (tz.TZDateTime(berlin, 2026, 11, 5), 45),
        ];
        for (final (date, week) in cases) {
          final trend = await tracker.getWeeklyTrend(
            1,
            studentId: 'student1',
            now: date,
          );

          expect(
            trend.data!.single['weekNumber'],
            equals(week),
            reason: 'ISO week of ${date.toIso8601String()}',
          );
        }
      });

      test('matches fixed known ISO week labels across the DST window '
          'at a pinned date', () async {
        tz_data.initializeTimeZones();
        final berlin = tz.getLocation('Europe/Berlin');
        // A fixed "now" inside the DST window (after the
        // 2026-03-29 spring-forward): every entry of the
        // 8-week window must match its precomputed ISO 8601 label.
        // Fixed expected values (not a mirror of the production
        // formula) make the test fail when the formula drifts.
        // Midnight pins the week starts to exact midnights,
        // where the elapsed-time truncation bites.
        final now = tz.TZDateTime(berlin, 2026, 4, 8);
        final trend = await tracker.getWeeklyTrend(8,
            studentId: 'student1', now: now);

        // Calendar weeks start Monday 2026-04-06: 2026-04-06, -03-30,
        // -03-23, -03-16, -03-09, -03-02, -02-23, -02-16.
        const expected = <(int, int)>[
          (2026, 15), (2026, 14), (2026, 13), (2026, 12),
          (2026, 11), (2026, 10), (2026, 9), (2026, 8),
        ];
        expect(trend.data, hasLength(8));
        for (var i = 0; i < trend.data!.length; i++) {
          final entry = trend.data![i];
          expect(entry['week'], expected[i].$1, reason: 'entry $i year');
          expect(entry['weekNumber'], expected[i].$2,
              reason: 'entry $i week');
          expect(entry['weekNumber'], inInclusiveRange(1, 53));
        }
      });

      test('anchors the current bucket on startOfWeek via the injected Clock',
          () async {
        final pinned = DateTime(2026, 6, 3, 12); // Wednesday
        final clocked = StudyProgressTracker(
          attemptRepo: mockRepo,
          clock: _FixedClock(pinned),
          l10n: lookupAppLocalizations(const Locale('en')),
        );
        mockRepo.setAttempts([]);

        // No `now` argument: the bucket anchor must come from the Clock
        // (SystemClock in production), not DateTime.now().
        final trend = await clocked.getWeeklyTrend(2);

        expect(trend.data![0]['weekStart'], DateTime(2026, 6, 1));
        expect(trend.data![1]['weekStart'], DateTime(2026, 5, 25));
      });
    });

    group('getRecommendations', () {
      test('returns review recommendation for low accuracy', () async {
        final now = DateTime.now();
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q1', isCorrect: false, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a2', studentId: 'student1', questionId: 'q2', isCorrect: false, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a3', studentId: 'student1', questionId: 'q3', isCorrect: false, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a4', studentId: 'student1', questionId: 'q4', isCorrect: false, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a5', studentId: 'student1', questionId: 'q5', isCorrect: false, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
        ]);

        final recommendations = await tracker.getRecommendations('student1');

        expect(recommendations.data!.any((r) => r['type'] == 'review'), isTrue);
      });

      test('returns advanced recommendation for high accuracy', () async {
        final now = DateTime.now();
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q1', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a2', studentId: 'student1', questionId: 'q2', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a3', studentId: 'student1', questionId: 'q3', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a4', studentId: 'student1', questionId: 'q4', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a5', studentId: 'student1', questionId: 'q5', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
          StudentAttempt(id: 'a6', studentId: 'student1', questionId: 'q6', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
        ]);

        final recommendations = await tracker.getRecommendations('student1');

        expect(recommendations.data!.any((r) => r['type'] == 'advanced'), isTrue);
      });

      test('returns engagement recommendation for low study time', () async {
        final now = DateTime.now();
        final yesterday = now.subtract(const Duration(days: 2));
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q1', isCorrect: true, timeSpentMs: 500000, timestamp: yesterday, subjectId: 'math'),
        ]);

        final recommendations = await tracker.getRecommendations('student1');

        expect(recommendations.data!.any((r) => r['type'] == 'engagement'), isTrue);
      });

      test('returns reminder for no weekly activity', () async {
        final now = DateTime.now();
        final lastWeek = now.subtract(const Duration(days: 10));
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q1', isCorrect: true, timeSpentMs: 5000, timestamp: lastWeek, subjectId: 'math'),
        ]);

        final recommendations = await tracker.getRecommendations('student1');

        expect(recommendations.data!.any((r) => r['type'] == 'reminder'), isTrue);
      });
    });

    group('getBadges', () {
      test('returns empty list when no badges have been unlocked', () async {
        final badges = await tracker.getBadges('no_badges_student');
        expect(badges.data!, isEmpty);
      });

      test('returns badges after they are persisted', () async {
        const testStudent = 'badge_persist_student';
        final now = DateTime.now();
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: testStudent, questionId: 'q1', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
        ]);

        final badgeService = BadgeService(
          getStats: tracker.getOverallStats,
          notificationService: null,
        );
        await badgeService.checkAndUnlockBadges(testStudent);

        final badges = await tracker.getBadges(testStudent);

        expect(badges.isSuccess, isTrue);
        expect(badges.data!.isNotEmpty, isTrue);
      });

      test('returns multiple badges when conditions are met', () async {
        const testStudent = 'badge_multiple_student';
        final now = DateTime.now();
        final attempts = List.generate(100, (i) => StudentAttempt(
          id: 'a$i', studentId: testStudent, questionId: 'q$i', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math',
        ));
        mockRepo.setAttempts(attempts);

        final badgeService = BadgeService(
          getStats: tracker.getOverallStats,
          notificationService: null,
        );
        await badgeService.checkAndUnlockBadges(testStudent);

        final badges = await tracker.getBadges(testStudent);

        expect(badges.isSuccess, isTrue);
        expect(badges.data!.length, greaterThanOrEqualTo(2));
      });

      test('returns empty list for student without attempts', () async {
        final badges = await tracker.getBadges('no_attempts_student');
        expect(badges.data!, isEmpty);
      });
    });

    group('getTopicMasteryLevel', () {
      test('returns Novice for no attempts', () async {
        final level = await tracker.getTopicMasteryLevel('topic1', studentId: 'student1');
        expect(level.data!, equals('Novice'));
      });

      test('returns Browsing for some attempts with low accuracy', () async {
        final now = DateTime.now();
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'topic1_q1', isCorrect: false, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
        ]);
        final level = await tracker.getTopicMasteryLevel('topic1', studentId: 'student1');
        expect(level.data!, equals('Browsing'));
      });
    });

    group('exportProgressCSV', () {
      test('exports CSV with stats', () async {
        final now = DateTime.now();
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q1', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
        ]);

        final csv = await tracker.exportProgressCSV('student1');

        expect(csv.data!, contains('"Student ID","Metric","Value"'));
        expect(csv.data!, contains('student1'));
      });

      // #2207: the stats header said "Date" over the student id column,
      // and the trend/badge headers named section labels while their rows
      // carried the student id - every section mismatched its rows.
      test('every section header matches its rows in count and semantics',
          () async {
        const student = 'csv_sections_student';
        final now = DateTime.now();
        mockRepo.setAttempts(List.generate(
          100,
          (i) => StudentAttempt(
            id: 'sec$i',
            studentId: student,
            questionId: 'q$i',
            isCorrect: true,
            timeSpentMs: 5000,
            timestamp: now,
            subjectId: 'math',
          ),
        ));
        final badgeService = BadgeService(
          getStats: tracker.getOverallStats,
          notificationService: null,
        );
        await badgeService.checkAndUnlockBadges(student);

        final csv = await tracker.exportProgressCSV(student);
        expect(csv.isSuccess, isTrue);

        // Master pads stats/badge sections to the same 4-field width as
        // the trend section so the file is one rectangular CSV.
        const expectedHeaders = [
          ['Student ID', 'Metric', 'Value', ''],
          ['Student ID', 'Week', 'Attempts', 'Accuracy'],
          ['Student ID', 'Badge Name', 'Date Unlocked', ''],
        ];
        final seenHeaders = <List<String>>[];
        final rowsPerSection = <int, int>{};
        List<String>? currentHeader;
        for (final line in csv.data!.split('\n')) {
          final fields = _parseCsvRow(line);
          if (fields.first != student) {
            currentHeader = fields;
            seenHeaders.add(fields);
            continue;
          }
          expect(currentHeader, isNotNull);
          expect(fields.length, currentHeader!.length,
              reason: 'row "$line" does not match header $currentHeader');
          final section = seenHeaders.length - 1;
          rowsPerSection[section] = (rowsPerSection[section] ?? 0) + 1;
          if (section == 1) {
            // Weekly trend: week label, numeric attempts and accuracy.
            expect(fields[1], matches(RegExp(r'^\d{4}-W\d{1,2}$')));
            expect(int.tryParse(fields[2]), isNotNull);
            expect(num.tryParse(fields[3]), isNotNull);
          } else if (section == 2) {
            // Badges: the third column really is the unlock date.
            expect(DateTime.tryParse(fields[2]), isNotNull);
          }
        }
        expect(seenHeaders, expectedHeaders);
        expect(rowsPerSection[0], 7);
        expect(rowsPerSection[1], greaterThanOrEqualTo(1));
        expect(rowsPerSection[2], greaterThanOrEqualTo(1));
      });

      test('weekly trend rows use the ISO week number in the Week column', () async {
        final now = DateTime.now();
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q1', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
        ]);

        final csv = await tracker.exportProgressCSV('student1');

        final weekStart = startOfWeek(now);
        final iso = isoWeekYearAndNumber(weekStart);
        final weekLabel = '${iso.year}-W${iso.week.toString().padLeft(2, '0')}';
        final trendLine = csv.data!
            .split('\n')
            .firstWhere((line) => line.contains(',$weekLabel,'));
        final fields = _parseCsvRow(trendLine);
        expect(fields[1], weekLabel);
        // Regression (#2542): the row used to be built as `"1" ,"80%"`,
        // so a parser read attempts as `1 ` and accuracy as a string.
        expect(fields[2], '1');
        expect(int.tryParse(fields[2]), isNotNull);
        expect(int.tryParse(fields[3]), isNotNull);
      });

      test('accuracy cells are numeric, not percent strings', () async {
        final now = DateTime.now();
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q1', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
        ]);

        final csv = await tracker.exportProgressCSV('student1');

        final accuracyLine = csv.data!
            .split('\n')
            .firstWhere((line) => line.startsWith('"student1","accuracy",'));
        final fields = _parseCsvRow(accuracyLine);
        expect(fields[2], '100');
        expect(fields[2], isNot(contains('%')));
      });

      test('section headers are exact and every row matches its section width', () async {
        final now = DateTime.now();
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q1', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
        ]);

        final csv = (await tracker.exportProgressCSV('student1')).data!;

        // No stray whitespace around separators (all values are quoted).
        expect(csv, isNot(contains('" ,')));
        expect(csv, isNot(contains(' ,"')));

        final rows = csv
            .split('\n')
            .where((line) => line.isNotEmpty)
            .map(_parseCsvRow)
            .toList();

        // A section header is the row whose second field names the section.
        final headerIndices = <int>[
          for (var i = 0; i < rows.length; i++)
            if (rows[i].length >= 2 && const {'Metric', 'Week', 'Badge Name'}.contains(rows[i][1])) i,
        ];
        expect(headerIndices, hasLength(3), reason: 'stats, trend and badges sections expected');

        // Regression (#832): the first column is the student id, and the
        // header must name it like its rows do. On merge-base b8d7b2a1 these
        // were "Date", "Weekly Trend" and "Badges".
        // Rectangular CSV (#1123): every section is padded to 4 fields.
        expect(rows[headerIndices[0]], <String>['Student ID', 'Metric', 'Value', '']);
        expect(rows[headerIndices[1]], <String>['Student ID', 'Week', 'Attempts', 'Accuracy']);
        expect(rows[headerIndices[2]], <String>['Student ID', 'Badge Name', 'Date Unlocked', '']);

        for (var s = 0; s < headerIndices.length; s++) {
          final start = headerIndices[s];
          final end = s + 1 < headerIndices.length ? headerIndices[s + 1] : rows.length;
          final width = rows[start].length;
          for (var i = start + 1; i < end; i++) {
            expect(rows[i], hasLength(width),
                reason: 'row $i ${rows[i]} must have its section header\'s $width columns');
          }
        }

        // The whole file is one rectangular CSV: constant 4-field width.
        expect(rows.map((row) => row.length).toSet(), equals({4}));
      });
    });

    group('exportQuestionsAndAttemptsCSV', () {
      test('returns CSV with attempt data', () async {
        final now = DateTime.now();
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q1', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
        ]);
        final csv = await tracker.exportQuestionsAndAttemptsCSV('student1');
        expect(csv.data!, contains('Question ID'));
        expect(csv.data!, contains('q1'));
      });
    });

    group('error handling', () {
      test('getOverallStats propagates failure when repo throws', () async {
        mockRepo.shouldThrow = true;
        final stats = await tracker.getOverallStats('student1');
        expect(stats.isFailure, isTrue);
      });

      test('getTopicProgress propagates failure when repo throws', () async {
        mockRepo.shouldThrow = true;
        final progress = await tracker.getTopicProgress('student1', 'topic1');
        expect(progress.isFailure, isTrue);
      });

      test('getRecommendations propagates failure when repo throws', () async {
        mockRepo.shouldThrow = true;
        final recommendations = await tracker.getRecommendations('student1');
        expect(recommendations.isFailure, isTrue);
      });

      test('getWeeklyTrend propagates failure when repo throws', () async {
        mockRepo.shouldThrow = true;
        final trend = await tracker.getWeeklyTrend(4);
        expect(trend.isFailure, isTrue);
      });

      test('getWeeklyTrend returns empty but success when repo succeeds with no data', () async {
        mockRepo.setAttempts([]);
        final trend = await tracker.getWeeklyTrend(4);
        expect(trend.isSuccess, isTrue);
      });

      test('getBadges still succeeds when attempt repo fails (badgeService independent)', () async {
        mockRepo.shouldThrow = true;
        final badges = await tracker.getBadges('student1');
        expect(badges.isSuccess, isTrue);
      });

      test('exportProgressCSV propagates failure when repo throws', () async {
        mockRepo.shouldThrow = true;
        final csv = await tracker.exportProgressCSV('student1');
        expect(csv.isFailure, isTrue);
      });

      test('exportQuestionsAndAttemptsCSV propagates failure when repo throws', () async {
        mockRepo.shouldThrow = true;
        final csv = await tracker.exportQuestionsAndAttemptsCSV('student1');
        expect(csv.isFailure, isTrue);
      });

      test('exportSessionHistoryCSV propagates failure when repo throws', () async {
        mockSessionRepo.shouldThrow = true;
        final csv = await tracker.exportSessionHistoryCSV('student1');
        expect(csv.isFailure, isTrue);
      });

      test('getTopicMasteryLevelEnum propagates failure when repo throws', () async {
        mockRepo.shouldThrow = true;
        final level = await tracker.getTopicMasteryLevelEnum('topic1', studentId: 'student1');
        expect(level.isFailure, isTrue);
      });
    });

    group('getDailyTrend', () {
      test('returns daily trend entries for given period', () async {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final yesterday = today.subtract(const Duration(days: 1));

        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q1', isCorrect: true, timeSpentMs: 5000, timestamp: yesterday.add(const Duration(hours: 10)), subjectId: 'math'),
          StudentAttempt(id: 'a2', studentId: 'student1', questionId: 'q2', isCorrect: false, timeSpentMs: 3000, timestamp: yesterday.add(const Duration(hours: 14)), subjectId: 'math'),
          StudentAttempt(id: 'a3', studentId: 'student1', questionId: 'q3', isCorrect: true, timeSpentMs: 4000, timestamp: today.add(const Duration(hours: 8)), subjectId: 'math'),
        ]);

        final result = await tracker.getDailyTrend(7, studentId: 'student1');

        expect(result.isSuccess, isTrue);
        final trend = result.data!;
        expect(trend.length, equals(7));

        final yesterdayEntry = trend.firstWhere(
          (e) => (e['date'] as String).startsWith(yesterday.toIso8601String().substring(0, 10)),
          orElse: () => {},
        );
        expect(yesterdayEntry['attempts'], equals(2));
        expect(yesterdayEntry['accuracy'], equals(50));

        final todayEntry = trend.firstWhere(
          (e) => (e['date'] as String).startsWith(today.toIso8601String().substring(0, 10)),
          orElse: () => {},
        );
        expect(todayEntry['attempts'], equals(1));
        expect(todayEntry['accuracy'], equals(100));
      });

      test('returns zero attempts for days with no activity', () async {
        final result = await tracker.getDailyTrend(3, studentId: 'student1');

        expect(result.isSuccess, isTrue);
        final trend = result.data!;
        expect(trend.length, equals(3));
        for (final entry in trend) {
          expect(entry['attempts'], equals(0));
          expect(entry['compositeScore'], equals(0.0));
        }
      });

      test('computes composite score based on multiple factors', () async {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);

        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q1', isCorrect: true, timeSpentMs: 5000, timestamp: today.add(const Duration(hours: 10)), subjectId: 'math'),
          StudentAttempt(id: 'a2', studentId: 'student1', questionId: 'q2', isCorrect: true, timeSpentMs: 3000, timestamp: today.add(const Duration(hours: 11)), subjectId: 'math'),
        ]);

        final result = await tracker.getDailyTrend(1, studentId: 'student1');

        expect(result.isSuccess, isTrue);
        final entry = result.data!.first;
        expect(entry['attempts'], equals(2));
        expect(entry['accuracy'], equals(100));
        final composite = entry['compositeScore'] as double;
        expect(composite, greaterThan(0.0));
        expect(composite, lessThanOrEqualTo(1.0));
      });

      test('counts attempts and sessions on every calendar day across a DST window',
          () async {
        tz_data.initializeTimeZones();
        final berlin = tz.getLocation('Europe/Berlin');
        // Pin "today" to 2026-06-15, inside the DST window. The
        // 365-day window crosses the 2025-10-26 fall-back and the
        // 2026-03-29 spring-forward, so every day between them is
        // 23h/25h long. Day keys must be calendar midnights or
        // attempts and sessions in that band are silently dropped:
        // elapsed-time keys (cutoff ± 24h×i) land on 23:00/01:00
        // and never equal the `dateOnly` midnights of real
        // attempts.
        final now = tz.TZDateTime(berlin, 2026, 6, 15);
        mockRepo.setAttempts([
          // After fall-back, before spring-forward: inside the band.
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q1', isCorrect: true, timeSpentMs: 5000, timestamp: tz.TZDateTime(berlin, 2025, 11, 3, 10, 0), subjectId: 'math'),
          StudentAttempt(id: 'a2', studentId: 'student1', questionId: 'q2', isCorrect: false, timeSpentMs: 5000, timestamp: tz.TZDateTime(berlin, 2026, 3, 10, 10, 0), subjectId: 'math'),
          // After spring-forward: outside the band (control day).
          StudentAttempt(id: 'a3', studentId: 'student1', questionId: 'q3', isCorrect: true, timeSpentMs: 5000, timestamp: tz.TZDateTime(berlin, 2026, 4, 15, 10, 0), subjectId: 'math'),
        ]);
        mockSessionRepo.setSessions([
          Session(id: 's1', studentId: 'student1', type: SessionType.focus, startTime: tz.TZDateTime(berlin, 2025, 11, 3, 12, 0), actualDurationMs: 3600000),
        ]);

        final result = await tracker.getDailyTrend(365,
            studentId: 'student1', now: now);

        expect(result.isSuccess, isTrue);
        expect(result.data, hasLength(365));
        Map<String, dynamic> entryFor(String ymd) {
          for (final e in result.data!) {
            if ((e['date'] as String).startsWith(ymd)) return e;
          }
          return {
            'attempts': -1,
            'correct': -1,
            'focusSeconds': -1,
            'sessions': -1,
          };
        }

        // Days inside the DST band must still count their activity.
        expect(entryFor('2025-11-03')['attempts'], equals(1));
        expect(entryFor('2025-11-03')['sessions'], equals(1));
        expect(entryFor('2025-11-03')['focusSeconds'], equals(3600));
        expect(entryFor('2026-03-10')['attempts'], equals(1));
        // Control day outside the band.
        expect(entryFor('2026-04-15')['attempts'], equals(1));
      });

      test('propagates failure when repo fails', () async {
        mockRepo.shouldThrow = true;
        final result = await tracker.getDailyTrend(7, studentId: 'student1');
        expect(result.isFailure, isTrue);
      });
    });

    group('exportSessionHistoryCSV', () {
      test('exports real session rows from the session repository', () async {
        final now = DateTime.now();
        mockSessionRepo.setSessions([
          Session(
            id: 'sess-1', studentId: 'student1', subjectId: 'math',
            type: SessionType.focus, startTime: now,
            endTime: now.add(const Duration(minutes: 25)),
            actualDurationMs: 1500000, questionsAnswered: 10,
            correctAnswers: 8, completed: true,
          ),
          Session(
            id: 'sess-other', studentId: 'other-student', subjectId: 'science',
            startTime: now, actualDurationMs: 600000,
            questionsAnswered: 5, correctAnswers: 5,
          ),
        ]);
        // Attempts/mastery alone must not masquerade as session history.
        mockRepo.setAttempts([
          StudentAttempt(id: 'a1', studentId: 'student1', questionId: 'q1', isCorrect: true, timeSpentMs: 5000, timestamp: now, subjectId: 'math'),
        ]);

        final csv = await tracker.exportSessionHistoryCSV('student1');

        expect(csv.isSuccess, isTrue);
        expect(csv.data, contains('Session ID'));
        expect(csv.data, contains('sess-1'));
        expect(csv.data, contains('math'));
        expect(csv.data, contains('focus'));
        expect(csv.data, contains('1500000'));
        // Timestamps leave the device: they must carry an explicit UTC
        // offset instead of the device-local offsetless form.
        expect(csv.data, contains(formatExportTimestamp(now)));
        expect(csv.data, isNot(contains('"${now.toIso8601String()}"')));
        expect(csv.data, isNot(contains('sess-other')));
        expect(csv.data, isNot(contains('Topic ID')));
      });

      test('exports only the header when the student has no sessions', () async {
        mockSessionRepo.setSessions([]);

        final csv = await tracker.exportSessionHistoryCSV('student1');

        expect(csv.isSuccess, isTrue);
        expect(csv.data, contains('Session ID'));
        expect(csv.data!.split('\n'), hasLength(1));
      });

      test('fails when no session repository is configured', () async {
        final noRepoTracker = StudyProgressTracker(
          attemptRepo: mockRepo,
          masteryService: mockMasteryService,
          l10n: lookupAppLocalizations(const Locale('en')),
        );

        final csv = await noRepoTracker.exportSessionHistoryCSV('student1');

        expect(csv.isFailure, isTrue);
      });
    });
  });
}