import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/features/mentor/services/tools/get_adherence_trends_tool.dart';
import 'test_helpers.dart';

class _FixedClock implements Clock {
  final DateTime fixed;

  _FixedClock(this.fixed);

  @override
  DateTime now() => fixed;
}

PlanAdherenceModel _record(int dayOffset, double adherence) {
  final now = DateTime.now();
  return PlanAdherenceModel(
    id: 'rec-$dayOffset',
    studentId: 'student-1',
    date: now.subtract(Duration(days: dayOffset + 1)),
    plannedQuestions: 10,
    actualQuestions: (adherence * 10).round(),
    plannedMinutes: 60,
    actualMinutes: (adherence * 60).round(),
    adherenceScore: adherence,
  );
}

PlanAdherenceModel _recordAt(String id, DateTime date, double adherence) {
  return PlanAdherenceModel(
    id: id,
    studentId: 'student-1',
    date: date,
    plannedQuestions: 10,
    actualQuestions: (adherence * 10).round(),
    plannedMinutes: 60,
    actualMinutes: (adherence * 60).round(),
    adherenceScore: adherence,
  );
}

void main() {
  group('GetAdherenceTrendsTool', () {
    late FakeStudentIdService studentIdService;
    late FakePlanAdherenceOrchestrator orchestrator;
    late FakePlanAdherenceRepository repo;

    setUp(() {
      studentIdService = FakeStudentIdService('student-1');
    });

    test(
        'returns an error, not empty adherence data, when the student id '
        'read fails', () async {
      repo = FakePlanAdherenceRepository();
      orchestrator = FakePlanAdherenceOrchestrator(repo);
      final tool = GetAdherenceTrendsTool(
        orchestrator: orchestrator,
        studentIdService:
            FakeStudentIdService('student-1', 'student box unavailable'),
      );

      final result = await tool.execute({});

      expect(result['success'], isFalse);
      expect(result['error'], contains('student box unavailable'));
      expect(result.containsKey('recommendation'), isFalse);
      expect(result.containsKey('averageAdherence'), isFalse);
    });

    group('architecture boundary', () {
      test('tool does not import other features', () {
        // Regression guard for the feature→feature import rule enforced by
        // test/architecture/architectural_constraints_test.dart:
        // the adherence-trends tool may only depend on core and its own
        // feature. Records are read through the core
        // PlanAdherenceOrchestrator and projected into a private snapshot.
        final source = File(
          'lib/features/mentor/services/tools/get_adherence_trends_tool.dart',
        ).readAsStringSync();
        final featureImports = RegExp(
          r"""import ['"]package:studyking/features/(\w+)/""",
        ).allMatches(source);
        expect(featureImports, isEmpty);
      });
    });

    test('a failed student id read is an error, not "no data" (#3967)',
        () async {
      final tool = GetAdherenceTrendsTool(
        orchestrator: FakePlanAdherenceOrchestrator(
          FakePlanAdherenceRepository(),
        ),
        studentIdService: FakeStudentIdService('', 'storage unavailable'),
      );

      final result = await tool.execute({});

      expect(result['success'], isFalse);
      expect(result.toString(), isNot(contains('No adherence data')));
    });

    test('returns structured output with correct fields for real data',
        () async {
      final records = <PlanAdherenceModel>[
        _record(7, 0.1),
        _record(6, 0.2),
        _record(5, 0.3),
        _record(4, 0.4),
        _record(3, 0.6),
        _record(2, 0.7),
        _record(1, 0.8),
        _record(0, 0.9),
      ];
      repo = FakePlanAdherenceRepository(records);
      orchestrator = FakePlanAdherenceOrchestrator(repo);

      final tool = GetAdherenceTrendsTool(
        orchestrator: orchestrator,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({});

      expect(result['averageAdherence'], isA<double>());
      expect(result['trend'], equals('improving'));
      expect(result['totalDays'], equals(14),
          reason: 'the whole window is reported, studied or not');
      expect(result['activeDays'], equals(8));
      expect(result['missedDays'], equals(6),
          reason: 'days with no session are missed days, not absent ones');
      expect(result['lowAdherenceDays'], isA<List>());
      expect(result['perDayBreakdown'], isA<List>());
      expect(result['weeklyAdherence'], isA<List>());
      expect(result['recommendation'], isA<String>());
      // perDayBreakdown is ordered most-recent first.
      final breakdown = result['perDayBreakdown'] as List;
      expect(breakdown.length, equals(8));
      expect(breakdown.first['adherence'], equals(0.9));
    });

    test('counts unstudied days in the window as missed', () async {
      // Two studied days inside a 14-day window: the twelve days without
      // sessions are missed days, and the average covers all fourteen.
      final records = <PlanAdherenceModel>[
        _recordAt(
          'a',
          DateTime.now().subtract(const Duration(days: 1)),
          0.9,
        ),
        _recordAt(
          'b',
          DateTime.now().subtract(const Duration(days: 3)),
          0.9,
        ),
      ];
      repo = FakePlanAdherenceRepository(records);
      orchestrator = FakePlanAdherenceOrchestrator(repo);

      final tool = GetAdherenceTrendsTool(
        orchestrator: orchestrator,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({'days': 14});

      expect(result['totalDays'], equals(14));
      expect(result['activeDays'], equals(2));
      expect(result['missedDays'], equals(12));
      final dayScore = calculateAdherenceScore(
        plannedQuestions: 10,
        actualQuestions: 9,
        plannedMinutes: 60,
        actualMinutes: 54,
      );
      expect(
        result['averageAdherence'],
        equals(double.parse(((dayScore! * 2) / 14).toStringAsFixed(2))),
        reason: 'the average is over the full window, not the two studied days',
      );
    });

    test('includes a record exactly on the window start boundary', () async {
      // The repository query is half-open [start, end): a record exactly at
      // the first window midnight belongs to the window.
      final windowStart = addCalendarDays(DateTime.now().dateOnly, -13);
      final records = <PlanAdherenceModel>[
        _recordAt('boundary', windowStart, 0.9),
      ];
      repo = FakePlanAdherenceRepository(records);
      orchestrator = FakePlanAdherenceOrchestrator(repo);

      final tool = GetAdherenceTrendsTool(
        orchestrator: orchestrator,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({'days': 14});

      expect(result['activeDays'], equals(1));
      expect(result['missedDays'], equals(13));
    });

    test('trend sees a stopped streak as declining', () async {
      // Four good days 8-11 days ago and nothing since: the recent half of
      // the window is empty, so the trend must decline - with only studied
      // days it looked steady.
      final records = <PlanAdherenceModel>[
        _recordAt(
          'p1',
          DateTime.now().subtract(const Duration(days: 8)),
          0.9,
        ),
        _recordAt(
          'p2',
          DateTime.now().subtract(const Duration(days: 9)),
          0.9,
        ),
        _recordAt(
          'p3',
          DateTime.now().subtract(const Duration(days: 10)),
          0.9,
        ),
        _recordAt(
          'p4',
          DateTime.now().subtract(const Duration(days: 11)),
          0.9,
        ),
      ];
      repo = FakePlanAdherenceRepository(records);
      orchestrator = FakePlanAdherenceOrchestrator(repo);

      final tool = GetAdherenceTrendsTool(
        orchestrator: orchestrator,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({'days': 14});

      expect(result['trend'], equals('declining'));
    });

    test('locks the 2-decimal rounding behavior for averageAdherence',
        () async {
      final records = <PlanAdherenceModel>[
        _record(2, 0.111),
        _record(1, 0.222),
        _record(0, 0.333),
      ];
      repo = FakePlanAdherenceRepository(records);
      orchestrator = FakePlanAdherenceOrchestrator(repo);

      final tool = GetAdherenceTrendsTool(
        orchestrator: orchestrator,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({'days': 14});

      // Each calendar day counts once with its stored score, the canonical
      // day mean (#4187).
      final dayScores = records.map((m) => m.adherenceScore);
      final trueAvg = dayScores.reduce((a, b) => a + b) / dayScores.length;
      // The average covers the whole 14-day window: studied days are
      // diluted by the unstudied days instead of being averaged alone.
      final windowAvg = dayScores.reduce((a, b) => a + b) / 14;
      final expectedRounded = double.parse(windowAvg.toStringAsFixed(2));
      expect(result['averageAdherence'], equals(expectedRounded));
      expect(result['averageAdherence'], isNot(equals(trueAvg)));
    });

    test('locks the 2-decimal rounding for weekly buckets', () async {
      // Records pinned to explicit calendar weeks so the expected
      // bucketing is deterministic: two days in the week two weeks
      // back and two days last week -> two buckets (oldest first).
      final thisMonday = startOfWeek(DateTime.now());
      final lastWeekMonday = thisMonday.subtract(const Duration(days: 7));
      final twoWeeksAgoMonday =
          thisMonday.subtract(const Duration(days: 14));
      final records = <PlanAdherenceModel>[
        _recordAt('w1a', twoWeeksAgoMonday, 0.111),
        _recordAt(
          'w1b',
          twoWeeksAgoMonday.add(const Duration(days: 2)),
          0.222,
        ),
        _recordAt('w2a', lastWeekMonday, 0.333),
        _recordAt(
          'w2b',
          lastWeekMonday.add(const Duration(days: 1)),
          0.444,
        ),
      ];
      repo = FakePlanAdherenceRepository(records);
      orchestrator = FakePlanAdherenceOrchestrator(repo);

      final tool = GetAdherenceTrendsTool(
        orchestrator: orchestrator,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({'days': 30});
      final buckets = result['weeklyAdherence'] as List<double>;
      expect(buckets.length, equals(2));

      double dayScore(PlanAdherenceModel m) => m.adherenceScore;

      final expectedFirst = double.parse(
        ((dayScore(records[0]) + dayScore(records[1])) / 2)
            .toStringAsFixed(2),
      );
      final expectedSecond = double.parse(
        ((dayScore(records[2]) + dayScore(records[3])) / 2)
            .toStringAsFixed(2),
      );
      expect(buckets[0], equals(expectedFirst));
      expect(buckets[1], equals(expectedSecond));
    });

    test('sums same-day sessions into one day weighted once',
        () async {
      final day = DateTime.now().subtract(const Duration(days: 1)).dateOnly;
      // Two half-sessions on the same day: each is 5/10 questions
      // and 30/60 minutes (stored score 0.5 each).
      final records = <PlanAdherenceModel>[
        _recordAt('s1', day, 0.5),
        _recordAt('s2', day.add(const Duration(hours: 2)), 0.5),
      ];
      repo = FakePlanAdherenceRepository(records);
      orchestrator = FakePlanAdherenceOrchestrator(repo);

      final tool = GetAdherenceTrendsTool(
        orchestrator: orchestrator,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({});

      // One active day, not two records, inside the default 14-day window.
      expect(result['activeDays'], equals(1));
      expect(result['totalDays'], equals(14));
      // The day scores the mean of its sessions, as on the dashboard
      // (#4187), and the window average dilutes it (0.5 / 14 -> 0.04).
      expect(result['averageAdherence'], equals(0.04));
      final breakdown = result['perDayBreakdown'] as List;
      expect(breakdown.length, equals(1));
      expect(breakdown.first['actualQuestions'], equals(10));
      expect(breakdown.first['actualMinutes'], equals(60));
      expect(breakdown.first['adherence'], equals(0.5));
    });

    test('a multi-session day has the repository day mean (#4187)', () async {
      final now = DateTime(2026, 5, 13, 12);
      final records = <PlanAdherenceModel>[
        _recordAt('s1', DateTime(2026, 5, 13, 9), 0),
        _recordAt('s2', DateTime(2026, 5, 13, 11), 1),
      ];
      repo = FakePlanAdherenceRepository(records);

      final result = await GetAdherenceTrendsTool(
        orchestrator: FakePlanAdherenceOrchestrator(repo),
        studentIdService: studentIdService,
        clock: _FixedClock(now),
      ).execute({'days': 2});

      final canonical = PlanAdherenceRepository.meanAdherenceByDay(records);
      expect(canonical.values.single, 0.5);
      expect((result['perDayBreakdown'] as List).single['adherence'], 0.5);
      expect(result['weeklyAdherence'], [0.5]);
      expect(result['averageAdherence'], 0.25);
      expect(result['activeDays'], 1);
      expect(result['missedDays'], 1);
    });

    test('a day whose plan target changed mid-day uses the latest target',
        () async {
      final day = DateTime.now().subtract(const Duration(days: 1)).dateOnly;
      final morning = PlanAdherenceModel(
        id: 'morning',
        studentId: 'student-1',
        date: day.add(const Duration(hours: 9)),
        plannedQuestions: 10,
        actualQuestions: 5,
        plannedMinutes: 60,
        actualMinutes: 30,
        adherenceScore: 0.5,
      );
      final evening = PlanAdherenceModel(
        id: 'evening',
        studentId: 'student-1',
        date: day.add(const Duration(hours: 15)),
        plannedQuestions: 20,
        actualQuestions: 5,
        plannedMinutes: 120,
        actualMinutes: 30,
        adherenceScore: 0.25,
      );
      // The repository returns newest first; the order must not matter.
      for (final records in [
        [evening, morning],
        [morning, evening],
      ]) {
        repo = FakePlanAdherenceRepository(records);
        orchestrator = FakePlanAdherenceOrchestrator(repo);

        final tool = GetAdherenceTrendsTool(
          orchestrator: orchestrator,
          studentIdService: studentIdService,
        );

        final result = await tool.execute({});
        final breakdown = result['perDayBreakdown'] as List;
        expect(breakdown.length, equals(1));
        // The regenerated plan target (evening) wins over the morning
        // snapshot, while actuals are summed across both sessions.
        expect(breakdown.single['plannedQuestions'], equals(20));
        expect(breakdown.single['plannedMinutes'], equals(120));
        expect(breakdown.single['actualQuestions'], equals(10));
        expect(breakdown.single['actualMinutes'], equals(60));
        // The mean of the stored scores 0.5 and 0.25 (#4187).
        expect(breakdown.single['adherence'], equals(0.38));
      }
    });

    test('lists each low-adherence date only once', () async {
      final day = DateTime.now().subtract(const Duration(days: 1)).dateOnly;
      // Two same-day records that aggregate to a low day (4/10
      // questions, 24/60 minutes -> adherence 0.4).
      final records = <PlanAdherenceModel>[
        _recordAt('l1', day, 0.2),
        _recordAt('l2', day.add(const Duration(hours: 1)), 0.2),
      ];
      repo = FakePlanAdherenceRepository(records);
      orchestrator = FakePlanAdherenceOrchestrator(repo);

      final tool = GetAdherenceTrendsTool(
        orchestrator: orchestrator,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({});

      final lowDays = result['lowAdherenceDays'] as List<String>;
      expect(lowDays.length, equals(1));
      expect(lowDays.toSet().length, equals(1));
      expect(lowDays.single, equals(
        '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}',
      ));
    });

    test('missedDays counts distinct zero-score days', () async {
      final day1 = DateTime.now().subtract(const Duration(days: 2)).dateOnly;
      final day2 = DateTime.now().subtract(const Duration(days: 1)).dateOnly;
      final day3 = DateTime.now().subtract(const Duration(days: 3)).dateOnly;
      // Two zero-score records on day1, one on day2, and a healthy
      // day3: only two distinct days were missed.
      final records = <PlanAdherenceModel>[
        _recordAt('z1', day1, 0.0),
        _recordAt('z2', day1.add(const Duration(hours: 1)), 0.0),
        _recordAt('z3', day2, 0.0),
        _recordAt('ok', day3, 0.9),
      ];
      repo = FakePlanAdherenceRepository(records);
      orchestrator = FakePlanAdherenceOrchestrator(repo);

      final tool = GetAdherenceTrendsTool(
        orchestrator: orchestrator,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({});

      // Two zero-score studied days plus the eleven days without any
      // session inside the 14-day window.
      expect(result['missedDays'], equals(13));
      expect(result['totalDays'], equals(14));
      expect(result['activeDays'], equals(1),
          reason: 'only the 0.9 day scored above zero');
    });

    test('weekly buckets never straddle a calendar-week boundary',
        () async {
      // Four days at the start of one week and four days at the
      // start of the following week (both weeks fully in the past
      // so the repository's date-range filter keeps them regardless
      // of the current weekday): buckets must split exactly at the
      // week boundary, not chunk every 7 records.
      final thisMonday = startOfWeek(DateTime.now());
      final earlyMonday = thisMonday.subtract(const Duration(days: 14));
      final lateMonday = thisMonday.subtract(const Duration(days: 7));
      final records = <PlanAdherenceModel>[
        // Start of the earlier week (Mon-Thu).
        _recordAt('e1', earlyMonday, 0.1),
        _recordAt('e2', earlyMonday.add(const Duration(days: 1)), 0.2),
        _recordAt('e3', earlyMonday.add(const Duration(days: 2)), 0.3),
        _recordAt('e4', earlyMonday.add(const Duration(days: 3)), 0.4),
        // Start of the following week (Mon-Thu).
        _recordAt('l1', lateMonday, 0.5),
        _recordAt('l2', lateMonday.add(const Duration(days: 1)), 0.6),
        _recordAt('l3', lateMonday.add(const Duration(days: 2)), 0.7),
        _recordAt('l4', lateMonday.add(const Duration(days: 3)), 0.8),
      ];
      repo = FakePlanAdherenceRepository(records);
      orchestrator = FakePlanAdherenceOrchestrator(repo);

      final tool = GetAdherenceTrendsTool(
        orchestrator: orchestrator,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({'days': 30});
      final buckets = result['weeklyAdherence'] as List<double>;

      // Earlier week: (0.1 + 0.2 + 0.3 + 0.4) / 4 = 0.25. Following
      // week: (0.5 + 0.6 + 0.7 + 0.8) / 4 = 0.65. A 7-record chunk
      // would instead merge the earlier week with the first three
      // records of the following week (avg 0.4) and isolate the
      // last record (0.8).
      expect(buckets.length, equals(2));
      expect(buckets[0], equals(0.25));
      expect(buckets[1], equals(0.65));
    });

    test('window spans whole calendar days across the DST transition (#366)',
        () async {
      // Europe/Berlin springs forward on Sunday 2026-03-29 (a 23-hour day).
      // A rolling `now - 7*24h` start is 2026-03-22 11:00/12:00 wall time, so
      // the window's first midnight was silently dropped; the calendar-day
      // window [today-6, tomorrow) keeps it inside.
      final now = DateTime(2026, 3, 29, 12);
      final records = <PlanAdherenceModel>[
        _recordAt('first-midnight', DateTime(2026, 3, 23), 0.8),
        _recordAt('just-before', DateTime(2026, 3, 22, 23, 59), 0.1),
      ];
      repo = FakePlanAdherenceRepository(records);
      orchestrator = FakePlanAdherenceOrchestrator(repo);

      final tool = GetAdherenceTrendsTool(
        orchestrator: orchestrator,
        studentIdService: studentIdService,
        clock: _FixedClock(now),
      );

      final result = await tool.execute({'days': 7});

      expect(repo.lastStart, equals(DateTime(2026, 3, 23)));
      expect(repo.lastEnd, equals(DateTime(2026, 3, 30)));
      // Exactly 7 calendar days in the window despite the 23-hour day.
      expect(calendarDaysBetween(repo.lastEnd!, repo.lastStart!), equals(7));
      expect(result['totalDays'], equals(7));
      expect(result['activeDays'], equals(1),
          reason: 'the first-midnight record is inside, the 23:59 one is not');
      expect(result['missedDays'], equals(6));
    });

    test('weekly buckets group by calendar week across the DST transition '
        '(#366)', () async {
      // Fixed "now" after the Europe/Berlin spring-forward (2026-03-29).
      // Three Monday-anchored weeks of records around the transition must
      // yield exactly one bucket per calendar week: a week start derived by
      // subtracting elapsed durations can land on 23:00/01:00 and split one
      // calendar week into two buckets, which changes both the count and the
      // per-bucket averages asserted here.
      final now = DateTime(2026, 4, 8, 12);
      final week1 = DateTime(2026, 3, 16);
      final week2 = DateTime(2026, 3, 23);
      final week3 = DateTime(2026, 3, 30);
      // Fixture invariant: Monday starts, consecutive weeks 7 calendar days
      // apart (the bucket boundaries the tool must reproduce).
      expect(week1.weekday, equals(DateTime.monday));
      expect(calendarDaysBetween(week2, week1), equals(7));
      expect(calendarDaysBetween(week3, week2), equals(7));

      final records = <PlanAdherenceModel>[
        _recordAt('w1a', week1, 0.1),
        _recordAt('w1b', week1.add(const Duration(days: 1)), 0.2),
        _recordAt('w2a', week2, 0.3),
        _recordAt('w2b', week2.add(const Duration(days: 3)), 0.4),
        // The DST Sunday itself belongs to week2.
        _recordAt('w2c', week2.add(const Duration(days: 6)), 0.5),
        _recordAt('w3a', week3, 0.6),
        _recordAt('w3b', week3.add(const Duration(days: 2)), 0.7),
      ];
      repo = FakePlanAdherenceRepository(records);
      orchestrator = FakePlanAdherenceOrchestrator(repo);

      final tool = GetAdherenceTrendsTool(
        orchestrator: orchestrator,
        studentIdService: studentIdService,
        clock: _FixedClock(now),
      );

      final result = await tool.execute({'days': 30});
      final buckets = result['weeklyAdherence'] as List<double>;

      double dayScore(PlanAdherenceModel m) => calculateAdherenceScore(
            plannedQuestions: m.plannedQuestions,
            actualQuestions: m.actualQuestions,
            plannedMinutes: m.plannedMinutes,
            actualMinutes: m.actualMinutes,
          )!;
      double weekAverage(List<PlanAdherenceModel> week) => double.parse(
            (week.map(dayScore).reduce((a, b) => a + b) / week.length)
                .toStringAsFixed(2),
          );

      expect(
        buckets,
        equals([
          weekAverage(records.sublist(0, 2)),
          weekAverage(records.sublist(2, 5)),
          weekAverage(records.sublist(5, 7)),
        ]),
      );
    });

    test('degrades gracefully with no data (no throw)', () async {
      repo = FakePlanAdherenceRepository(const []);
      orchestrator = FakePlanAdherenceOrchestrator(repo);

      final tool = GetAdherenceTrendsTool(
        orchestrator: orchestrator,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({});

      expect(result['averageAdherence'], equals(0.0));
      expect(result['trend'], equals('insufficient_data'));
      expect(result['totalDays'], equals(14));
      expect(result['missedDays'], equals(14),
          reason: 'an empty window is fourteen missed days, not zero days');
      expect(result['activeDays'], equals(0));
      expect(result['perDayBreakdown'], equals([]));
      expect(result['recommendation'], contains('No adherence data'));
    });

    test('a legacy zero-planned record is not scored as a day', () async {
      final day = DateTime.now().subtract(const Duration(days: 1)).dateOnly;
      repo = FakePlanAdherenceRepository([
        // Off-plan row: filtered before aggregation.
        PlanAdherenceModel(
          id: 'off-1',
          studentId: 'student-1',
          date: day,
          plannedQuestions: 0,
          actualQuestions: 3,
          plannedMinutes: 0,
          actualMinutes: 5,
          adherenceScore: 0.0,
          isOffPlan: true,
        ),
        // Legacy row written before isOffPlan existed: no planned workload,
        // so it has no adherence to report even though it is not flagged.
        PlanAdherenceModel(
          id: 'legacy-1',
          studentId: 'student-1',
          date: day.add(const Duration(hours: 1)),
          plannedQuestions: 0,
          actualQuestions: 1,
          plannedMinutes: 0,
          actualMinutes: 2,
          adherenceScore: 1.0,
        ),
      ]);
      orchestrator = FakePlanAdherenceOrchestrator(repo);

      final tool = GetAdherenceTrendsTool(
        orchestrator: orchestrator,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({});

      expect(result['averageAdherence'], equals(0.0));
      expect(result['trend'], equals('insufficient_data'));
      expect(result['totalDays'], equals(0));
      expect(result['missedDays'], equals(0));
      expect(result['perDayBreakdown'], equals([]));
      expect(result['recommendation'], contains('No adherence data'));
    });

    test('parses a stringified days argument without throwing',
        () async {
      final recent = _recordAt(
        'recent',
        DateTime.now(),
        0.9,
      );
      final older = _recordAt(
        'older',
        DateTime.now().subtract(const Duration(days: 5)),
        0.5,
      );
      repo = FakePlanAdherenceRepository([recent, older]);
      orchestrator = FakePlanAdherenceOrchestrator(repo);

      final tool = GetAdherenceTrendsTool(
        orchestrator: orchestrator,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({'days': '1'});

      // Only the record inside the parsed 1-day window is counted:
      // the string "1" must be honored, not crash the tool.
      expect(result['totalDays'], equals(1));
      expect(result['averageAdherence'], equals(0.9));
    });

    test('falls back to the default days when the argument is unparseable',
        () async {
      final recent = _recordAt(
        'recent',
        DateTime.now().subtract(const Duration(hours: 3)),
        0.9,
      );
      final older = _recordAt(
        'older',
        DateTime.now().subtract(const Duration(days: 5)),
        0.5,
      );
      repo = FakePlanAdherenceRepository([recent, older]);
      orchestrator = FakePlanAdherenceOrchestrator(repo);

      final tool = GetAdherenceTrendsTool(
        orchestrator: orchestrator,
        studentIdService: studentIdService,
      );

      // 'not-a-number' falls back to the documented default (14 days),
      // so both records are in range instead of the tool throwing.
      final result = await tool.execute({'days': 'not-a-number'});

      expect(result['totalDays'], equals(14));
      expect(result['activeDays'], equals(2));
    });

    test('propagates a failed adherence read as an error, not "no data"',
        () async {
      repo = FakePlanAdherenceRepository()..failOnGetByDateRange = true;
      orchestrator = FakePlanAdherenceOrchestrator(repo);

      final tool = GetAdherenceTrendsTool(
        orchestrator: orchestrator,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({});

      expect(result['success'], isFalse);
      expect(result['error'], contains('adherence box unavailable'));
      expect(result['trend'], isNull,
          reason: 'a failed read must not look like insufficient data');
      expect(result['recommendation'], isNot(contains('No adherence data')),
          reason: 'the model must not tell the student they had no activity');
    });

    for (final badDays in [-30, 0]) {
      test('clamps days=$badDays to a one-day window', () async {
        final recent = _recordAt(
          'recent',
          DateTime.now(),
          0.9,
        );
        final older = _recordAt(
          'older',
          DateTime.now().subtract(const Duration(days: 5)),
          0.5,
        );
        repo = FakePlanAdherenceRepository([recent, older]);
        orchestrator = FakePlanAdherenceOrchestrator(repo);

        final tool = GetAdherenceTrendsTool(
          orchestrator: orchestrator,
          studentIdService: studentIdService,
        );

        final result = await tool.execute({'days': badDays});

        // Clamped to 1: the 5-day-old record is outside the window
        // instead of the window extending into the future.
        expect(result['totalDays'], equals(1));
        expect(result['averageAdherence'], equals(0.9));
      });
    }

    test('clamps days above 365 and echoes the clamped value', () async {
      final veryOld = _recordAt(
        'very-old',
        DateTime.now().subtract(const Duration(days: 400)),
        0.2,
      );
      final inRange = _recordAt(
        'in-range',
        DateTime.now().subtract(const Duration(days: 300)),
        0.8,
      );
      repo = FakePlanAdherenceRepository([veryOld, inRange]);
      orchestrator = FakePlanAdherenceOrchestrator(repo);

      final tool = GetAdherenceTrendsTool(
        orchestrator: orchestrator,
        studentIdService: studentIdService,
      );

      final result = await tool.execute({'days': 100000});

      expect(result['totalDays'], equals(365),
          reason: 'the window is the clamped 365 days');
      expect(result['activeDays'], equals(1),
          reason: 'the 400-day-old record is outside the 365-day cap');

      // The empty branch must echo the clamped window, never the raw value.
      final emptyRepo = FakePlanAdherenceRepository();
      final emptyTool = GetAdherenceTrendsTool(
        orchestrator: FakePlanAdherenceOrchestrator(emptyRepo),
        studentIdService: studentIdService,
      );
      final empty = await emptyTool.execute({'days': 100000});
      expect(empty['recommendation'], contains('past 365 days'));
    });
  });
}
