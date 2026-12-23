import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';

void main() {
  group('PersonalLearningPlan', () {
    final now = DateTime(2026, 5, 16);
    const studentId = 'student-1';

    final defaultSummary = PlanSummary(
      totalQuestions: 100, totalMinutes: 300,
      newTopics: 5, reviewTopics: 3,
      estimatedCoverage: 0.8, focusAreas: ['Kinematics'],
    );

    final defaultDailyPlan = DailyPlan(
      date: now, dayNumber: 1,
      priorityTopics: [], reviewQuestionIds: [],
      stretchGoalQuestionIds: [], targetQuestions: 15, targetMinutes: 30,
    );

    group('constructor', () {
      test('creates instance with required fields', () {
        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
        );
        expect(plan.studentId, studentId);
        expect(plan.generatedAt, now);
        expect(plan.dailyPlans.length, 1);
        expect(plan.planDurationDays, 7);
        expect(plan.targetMinutesPerDay, 30.0);
        expect(plan.targetQuestionsPerDay, 15);
        expect(plan.metadata, isNull);
      });

      test('accepts all optional fields', () {
        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
          planDurationDays: 30, targetMinutesPerDay: 60.0,
          targetQuestionsPerDay: 20,
          metadata: {'key': 'value'},
        );
        expect(plan.planDurationDays, 30);
        expect(plan.targetMinutesPerDay, 60.0);
        expect(plan.targetQuestionsPerDay, 20);
        expect(plan.metadata, {'key': 'value'});
      });
    });

    group('toJson', () {
      test('serializes all fields', () {
        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
        );
        final json = plan.toJson();
        expect(json['studentId'], studentId);
        expect(json['generatedAt'], now.toIso8601String());
        expect(json['dailyPlans'], isA<List>());
        expect(json['summary'], isA<Map>());
        expect(json['recommendations'], []);
        expect(json['planDurationDays'], 7);
        expect(json['targetMinutesPerDay'], 30.0);
        expect(json['targetQuestionsPerDay'], 15);
      });
    });

    group('fromJson', () {
      test('deserializes all fields', () {
        final json = {
          'studentId': studentId,
          'generatedAt': now.toIso8601String(),
          'dailyPlans': [
            {
              'date': now.toIso8601String(),
              'dayNumber': 1,
              'priorityTopics': [],
              'reviewQuestionIds': [],
              'stretchGoalQuestionIds': [],
              'targetQuestions': 15,
              'targetMinutes': 30,
              'focus': null,
              'isRestDay': false,
            }
          ],
          'summary': {
            'totalQuestions': 100, 'totalMinutes': 300,
            'newTopics': 5, 'reviewTopics': 3,
            'estimatedCoverage': 0.8, 'focusAreas': ['Kinematics'],
          },
          'recommendations': [],
          'planDurationDays': 14,
          'targetMinutesPerDay': 45.0,
          'targetQuestionsPerDay': 20,
        };
        final plan = PersonalLearningPlan.fromJson(json);
        expect(plan.studentId, studentId);
        expect(plan.dailyPlans.length, 1);
        expect(plan.planDurationDays, 14);
        expect(plan.targetMinutesPerDay, 45.0);
        expect(plan.targetQuestionsPerDay, 20);
      });

      test('handles missing optional fields', () {
        final json = {
          'studentId': studentId,
          'generatedAt': now.toIso8601String(),
          'dailyPlans': [
            {
              'date': now.toIso8601String(),
              'dayNumber': 1,
              'priorityTopics': [],
              'reviewQuestionIds': [],
              'stretchGoalQuestionIds': [],
              'targetQuestions': 10,
              'targetMinutes': 30,
            }
          ],
          'summary': {
            'totalQuestions': 50, 'totalMinutes': 150,
            'newTopics': 2, 'reviewTopics': 1,
            'estimatedCoverage': 0.5, 'focusAreas': [],
          },
          'recommendations': [],
        };
        final plan = PersonalLearningPlan.fromJson(json);
        expect(plan.planDurationDays, 7);
        expect(plan.targetMinutesPerDay, 30.0);
        expect(plan.targetQuestionsPerDay, 15);
        expect(plan.metadata, isNull);
      });

      test('degrades a corrupt summary instead of throwing (#2576)', () {
        final json = {
          'studentId': studentId,
          'generatedAt': now.toIso8601String(),
          // Non-map entries are skipped, not cast into a TypeError.
          'dailyPlans': ['not-a-map'],
          'summary': 'not-a-map',
          'recommendations': ['not-a-map'],
        };
        final plan = PersonalLearningPlan.fromJson(json);
        expect(plan.dailyPlans, isEmpty);
        expect(plan.recommendations, isEmpty);
        expect(plan.summary.totalQuestions, 0);
        expect(plan.summary.totalMinutes, 0);
        expect(plan.summary.focusAreas, isEmpty);
      });

      test('handles explicit null metadata', () {
        final json = {
          'studentId': studentId,
          'generatedAt': now.toIso8601String(),
          'dailyPlans': [
            {
              'date': now.toIso8601String(),
              'dayNumber': 1,
              'priorityTopics': [],
              'reviewQuestionIds': [],
              'stretchGoalQuestionIds': [],
              'targetQuestions': 10,
              'targetMinutes': 30,
            }
          ],
          'summary': {
            'totalQuestions': 50, 'totalMinutes': 150,
            'newTopics': 2, 'reviewTopics': 1,
            'estimatedCoverage': 0.5, 'focusAreas': [],
          },
          'recommendations': [],
          'metadata': null,
        };
        final plan = PersonalLearningPlan.fromJson(json);
        expect(plan.metadata, isNull);
        expect(plan.syllabusGoals, []);
        expect(plan.subjectPlans, {});
      });

      test('decodes nested subject plans, recommendations and daily-plan lists (#2576)', () {
        final dailyPlanJson = {
          'date': now.toIso8601String(),
          'dayNumber': 2,
          'priorityTopics': [
            {
              'topicId': 't1',
              'topicTitle': 'Algebra',
              'priority': 0.9,
              'reason': 'Weak area',
            }
          ],
          'reviewQuestionIds': ['q1'],
          'stretchGoalQuestionIds': ['q2'],
          'targetQuestions': 12,
          'targetMinutes': 25,
        };
        final json = {
          'studentId': studentId,
          'generatedAt': now.toIso8601String(),
          'dailyPlans': [dailyPlanJson],
          'summary': {
            'totalQuestions': 12, 'totalMinutes': 25,
            'newTopics': 1, 'reviewTopics': 1,
            'estimatedCoverage': 0.5, 'focusAreas': ['Algebra'],
          },
          'recommendations': [
            {
              'topicId': 't1',
              'reason': 'Weak area',
              'recommendationType': 'practice',
              'priority': 0.9,
              'explanations': ['needs work'],
            }
          ],
          'metadata': {
            'subject_plans': {
              'Math': [dailyPlanJson],
            },
          },
        };
        final plan = PersonalLearningPlan.fromJson(json);
        expect(plan.dailyPlans.single.priorityTopics.single.topicId, 't1');
        expect(plan.dailyPlans.single.reviewQuestionIds, ['q1']);
        expect(plan.recommendations.single.topicId, 't1');
        expect(plan.subjectPlans['Math'], hasLength(1));
        expect(plan.subjectPlans['Math']!.single.dayNumber, 2);
      });
    });

    group('serialization roundtrip', () {
      test('preserves all fields', () {
        final original = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
          planDurationDays: 30,
        );
        final restored = PersonalLearningPlan.fromJson(original.toJson());
        expect(restored.studentId, original.studentId);
        expect(restored.planDurationDays, original.planDurationDays);
        expect(restored.dailyPlans.length, original.dailyPlans.length);
      });
    });

    group('copyWith', () {
      test('returns identical copy with no args', () {
        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
        );
        final copy = plan.copyWith();
        expect(copy.studentId, plan.studentId);
        expect(copy.planDurationDays, plan.planDurationDays);
      });

      test('updates specified fields', () {
        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
        );
        final copy = plan.copyWith(planDurationDays: 60, targetMinutesPerDay: 90.0);
        expect(copy.planDurationDays, 60);
        expect(copy.targetMinutesPerDay, 90.0);
        expect(copy.studentId, studentId);
      });
    });

    group('syllabusGoals', () {
      test('returns empty list when metadata is null', () {
        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
        );
        expect(plan.syllabusGoals, []);
      });

      test('returns empty list when metadata lacks syllabus_goals key', () {
        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
          metadata: {'other': 'value'},
        );
        expect(plan.syllabusGoals, []);
      });

      test('returns empty list when syllabus_goals is empty', () {
        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
          metadata: {'syllabus_goals': <Map<String, dynamic>>[]},
        );
        expect(plan.syllabusGoals, []);
      });

      test('parses syllabus goals from metadata', () {
        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
          metadata: {
            'syllabus_goals': [
              {'subjectId': 'sub-1', 'subjectTitle': 'IB Physics'},
              {'subjectId': 'sub-2', 'subjectTitle': 'IB Math', 'targetDays': 60},
            ],
          },
        );
        final goals = plan.syllabusGoals;
        expect(goals.length, 2);
        expect(goals[0].subjectId, 'sub-1');
        expect(goals[0].subjectTitle, 'IB Physics');
        expect(goals[1].subjectId, 'sub-2');
        expect(goals[1].targetDays, 60);
      });

      test('returns empty list when syllabus_goals is a map, not a list', () {
        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
          metadata: {
            'syllabus_goals': {'subjectId': 'sub-1'},
          },
        );
        expect(plan.syllabusGoals, []);
      });

      test('returns empty list when syllabus_goals is a string', () {
        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
          metadata: {'syllabus_goals': 'sub-1'},
        );
        expect(plan.syllabusGoals, []);
      });

      test('skips non-map entries but keeps decodable goals', () {
        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
          metadata: {
            'syllabus_goals': [
              'not-a-map',
              {'subjectId': 'sub-1', 'subjectTitle': 'IB Physics'},
              42,
            ],
          },
        );
        final goals = plan.syllabusGoals;
        expect(goals.length, 1);
        expect(goals.single.subjectId, 'sub-1');
      });

      test('coerces num targetDays/targetHoursPerDay from JSON', () {
        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
          metadata: {
            'syllabus_goals': [
              {
                'subjectId': 'sub-1',
                'subjectTitle': 'IB Physics',
                'targetDays': 60.0,
                'targetHoursPerDay': 2.9,
              },
            ],
          },
        );
        final goals = plan.syllabusGoals;
        expect(goals.single.targetDays, 60);
        expect(goals.single.targetHoursPerDay, 2);
      });
    });

    group('subjectPlans', () {
      test('returns empty map when metadata is null', () {
        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
        );
        expect(plan.subjectPlans, {});
      });

      test('returns empty map when metadata lacks subject_plans key', () {
        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
          metadata: {'other': 'value'},
        );
        expect(plan.subjectPlans, {});
      });

      test('returns empty map when subject_plans is empty', () {
        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
          metadata: {'subject_plans': <String, dynamic>{}},
        );
        expect(plan.subjectPlans, {});
      });

      test('parses subject plans from metadata', () {
        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
          metadata: {
            'subject_plans': {
              'sub-1': [
                {
                  'date': now.toIso8601String(),
                  'dayNumber': 1,
                  'priorityTopics': [],
                  'reviewQuestionIds': [],
                  'stretchGoalQuestionIds': [],
                  'targetQuestions': 10,
                  'targetMinutes': 30,
                },
              ],
              'sub-2': [
                {
                  'date': now.toIso8601String(),
                  'dayNumber': 2,
                  'priorityTopics': [],
                  'reviewQuestionIds': [],
                  'stretchGoalQuestionIds': [],
                  'targetQuestions': 15,
                  'targetMinutes': 45,
                },
              ],
            },
          },
        );
        final plans = plan.subjectPlans;
        expect(plans.length, 2);
        expect(plans.keys, containsAll(['sub-1', 'sub-2']));
        expect(plans['sub-1']!.length, 1);
        expect(plans['sub-1']!.first.dayNumber, 1);
        expect(plans['sub-2']!.first.dayNumber, 2);
        expect(plans['sub-2']!.first.targetQuestions, 15);
      });

      test('returns empty map when subject_plans is a list, not a map', () {
        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
          metadata: {
            'subject_plans': [
              {'date': now.toIso8601String()},
            ],
          },
        );
        expect(plan.subjectPlans, {});
      });

      test('parses Hive-decoded nested maps with non-empty priorityTopics (#2576)', () {
        // Hive's binary reader returns every nested map as
        // Map<dynamic, dynamic>. Reproduce that shape exactly: only the
        // outer metadata map is Map<String, dynamic>.
        dynamic hiveLike(Object? value) {
          if (value is Map) {
            return value.map<dynamic, dynamic>(
              (k, v) => MapEntry<dynamic, dynamic>(k, hiveLike(v)),
            );
          }
          if (value is List) return value.map(hiveLike).toList();
          return value;
        }

        final metadata = Map<String, dynamic>.from(hiveLike({
          'subject_plans': {
            'sub-1': [
              {
                'date': now.toIso8601String(),
                'dayNumber': 1,
                'priorityTopics': [
                  {
                    'topicId': 't1',
                    'topicTitle': 'Algebra',
                    'priority': 0.9,
                    'reason': 'Weak area',
                    'readinessScore': 0.3,
                    'reviewUrgency': 0.8,
                    'estimatedQuestions': 10,
                    'estimatedMinutes': 30,
                    'reasons': ['needs practice'],
                    'subjectId': 'sub-1',
                  },
                ],
                'reviewQuestionIds': ['q1'],
                'stretchGoalQuestionIds': [],
                'targetQuestions': 10,
                'targetMinutes': 30,
              },
            ],
          },
        }) as Map);

        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
          metadata: metadata,
        );

        final plans = plan.subjectPlans;
        expect(plans.length, 1);
        expect(plans['sub-1'], hasLength(1));
        final daily = plans['sub-1']!.first;
        expect(daily.dayNumber, 1);
        expect(daily.priorityTopics, hasLength(1));
        expect(daily.priorityTopics.first.topicId, 't1');
        expect(daily.priorityTopics.first.topicTitle, 'Algebra');
        expect(daily.priorityTopics.first.subjectId, 'sub-1');
      });

      test('drops corrupt metadata shapes instead of throwing (#2576)', () {
        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
          metadata: {
            // Not a map at all: the whole section degrades to empty.
            'subject_plans': 'corrupt',
          },
        );
        expect(plan.subjectPlans, isEmpty);

        final mixed = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
          metadata: {
            'subject_plans': {
              'sub-1': [
                'not-a-map',
                {
                  'date': now.toIso8601String(),
                  'dayNumber': 4,
                  'priorityTopics': [],
                  'reviewQuestionIds': [],
                  'stretchGoalQuestionIds': [],
                  'targetQuestions': 1,
                  'targetMinutes': 5,
                },
              ],
            },
          },
        );
        // The corrupt entry is skipped; the valid one is still returned.
        expect(mixed.subjectPlans['sub-1'], hasLength(1));
        expect(mixed.subjectPlans['sub-1']!.first.dayNumber, 4);
      });

      test('skips subjects whose value is a single map, not a list', () {
        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
          metadata: {
            'subject_plans': {
              'sub-1': {'date': now.toIso8601String()},
              'sub-2': [
                {
                  'date': now.toIso8601String(),
                  'dayNumber': 3,
                  'priorityTopics': [],
                  'reviewQuestionIds': [],
                  'stretchGoalQuestionIds': [],
                  'targetQuestions': 12,
                  'targetMinutes': 40,
                },
              ],
            },
          },
        );
        final plans = plan.subjectPlans;
        // A single-map subject filters to an empty list, it is not decoded.
        expect(plans['sub-1'], isEmpty);
        expect(plans['sub-2']!.first.dayNumber, 3);
      });

      test('skips non-map entries but keeps decodable daily plans', () {
        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
          metadata: {
            'subject_plans': {
              'sub-1': [
                'not-a-map',
                {
                  'date': now.toIso8601String(),
                  'dayNumber': 1,
                  'priorityTopics': [],
                  'reviewQuestionIds': [],
                  'stretchGoalQuestionIds': [],
                  'targetQuestions': 10,
                  'targetMinutes': 30,
                },
              ],
            },
          },
        );
        final plans = plan.subjectPlans;
        expect(plans['sub-1']!.length, 1);
        expect(plans['sub-1']!.first.dayNumber, 1);
      });

      test('returns empty map for non-string subject keys', () {
        final plan = PersonalLearningPlan(
          studentId: studentId, generatedAt: now,
          dailyPlans: [defaultDailyPlan], summary: defaultSummary,
          recommendations: [],
          metadata: {
            'subject_plans': <dynamic, dynamic>{1: []},
          },
        );
        expect(plan.subjectPlans, {});
      });
    });
  });

  group('DailyPlan', () {
    final now = DateTime(2026, 5, 16);

    group('constructor', () {
      test('creates with required fields', () {
        final plan = DailyPlan(
          date: now, dayNumber: 1,
          priorityTopics: [], reviewQuestionIds: [],
          stretchGoalQuestionIds: [], targetQuestions: 10, targetMinutes: 30,
        );
        expect(plan.date, now);
        expect(plan.dayNumber, 1);
        expect(plan.targetQuestions, 10);
        expect(plan.targetMinutes, 30);
        expect(plan.focus, isNull);
        expect(plan.isRestDay, isFalse);
      });

      test('accepts all fields', () {
        final plan = DailyPlan(
          date: now, dayNumber: 2,
          priorityTopics: [], reviewQuestionIds: ['q1'],
          stretchGoalQuestionIds: ['q2'], targetQuestions: 20,
          targetMinutes: 60, focus: 'Algebra', isRestDay: true,
        );
        expect(plan.reviewQuestionIds, ['q1']);
        expect(plan.stretchGoalQuestionIds, ['q2']);
        expect(plan.focus, 'Algebra');
        expect(plan.isRestDay, isTrue);
      });
    });

    group('toJson', () {
      test('serializes all fields', () {
        final plan = DailyPlan(
          date: now, dayNumber: 1, priorityTopics: [],
          reviewQuestionIds: ['r1'], stretchGoalQuestionIds: ['s1'],
          targetQuestions: 15, targetMinutes: 45, focus: 'Review',
        );
        final json = plan.toJson();
        expect(json['date'], now.toIso8601String());
        expect(json['dayNumber'], 1);
        expect(json['targetQuestions'], 15);
        expect(json['targetMinutes'], 45);
        expect(json['focus'], 'Review');
        expect(json['isRestDay'], isFalse);
      });
    });

    group('fromJson', () {
      test('deserializes all fields', () {
        final json = {
          'date': now.toIso8601String(),
          'dayNumber': 1,
          'priorityTopics': [],
          'reviewQuestionIds': ['r1'],
          'stretchGoalQuestionIds': ['s1'],
          'targetQuestions': 15,
          'targetMinutes': 30,
          'focus': 'Algebra',
          'isRestDay': true,
        };
        final plan = DailyPlan.fromJson(json);
        expect(plan.date, now);
        expect(plan.dayNumber, 1);
        expect(plan.reviewQuestionIds, ['r1']);
        expect(plan.focus, 'Algebra');
        expect(plan.isRestDay, isTrue);
      });

      test('accepts Hive-decoded Map<dynamic, dynamic> topics (#2576)', () {
        final json = <dynamic, dynamic>{
          'date': now.toIso8601String(),
          'dayNumber': 3,
          'priorityTopics': [
            <dynamic, dynamic>{
              'topicId': 't9', 'topicTitle': 'Geometry',
              'priority': 0.7, 'reason': 'Due',
              'readinessScore': 0.2, 'reviewUrgency': 0.9,
              'estimatedQuestions': 5, 'estimatedMinutes': 15,
              'reasons': ['spaced repetition'],
            },
          ],
          'reviewQuestionIds': <dynamic>[],
          'stretchGoalQuestionIds': <dynamic>[],
          'targetQuestions': 5,
          'targetMinutes': 15,
        };
        final plan = DailyPlan.fromJson(Map<String, dynamic>.from(json));
        expect(plan.dayNumber, 3);
        expect(plan.priorityTopics.single.topicId, 't9');
        expect(plan.priorityTopics.single.topicTitle, 'Geometry');
      });

      test('skips corrupt topic and list entries instead of throwing (#2576)', () {
        final json = <String, dynamic>{
          'date': now.toIso8601String(),
          'dayNumber': 2,
          'priorityTopics': [
            'not-a-map',
            <String, dynamic>{
              'topicId': 't1', 'topicTitle': 'Algebra',
              'priority': 0.5, 'reason': 'Weak',
              'readinessScore': 0.1, 'reviewUrgency': 0.2,
              'estimatedQuestions': 3, 'estimatedMinutes': 10,
              'reasons': ['ok'],
            },
          ],
          // Wrong-typed elements are dropped, not cast into a TypeError.
          'reviewQuestionIds': ['q1', 42],
          'stretchGoalQuestionIds': 'not-a-list',
          'targetQuestions': 5,
          'targetMinutes': 15,
        };
        final plan = DailyPlan.fromJson(json);
        expect(plan.priorityTopics, hasLength(1));
        expect(plan.priorityTopics.single.topicId, 't1');
        expect(plan.reviewQuestionIds, ['q1']);
        expect(plan.stretchGoalQuestionIds, isEmpty);
      });

      test('handles missing optional fields', () {
        final json = {
          'date': now.toIso8601String(),
          'dayNumber': 1,
          'priorityTopics': [],
          'reviewQuestionIds': null,
          'stretchGoalQuestionIds': null,
          'targetQuestions': 10,
          'targetMinutes': 30,
        };
        final plan = DailyPlan.fromJson(json);
        expect(plan.reviewQuestionIds, []);
        expect(plan.stretchGoalQuestionIds, []);
        expect(plan.focus, isNull);
        expect(plan.isRestDay, isFalse);
      });
    });

    group('serialization roundtrip', () {
      test('preserves all fields', () {
        final original = DailyPlan(
          date: now, dayNumber: 1, priorityTopics: [],
          reviewQuestionIds: ['r1'], stretchGoalQuestionIds: ['s1'],
          targetQuestions: 20, targetMinutes: 60, focus: 'Kinematics',
        );
        final restored = DailyPlan.fromJson(original.toJson());
        expect(restored.date, original.date);
        expect(restored.targetQuestions, original.targetQuestions);
        expect(restored.focus, original.focus);
      });
    });

    group('copyWith', () {
      test('updates specified fields', () {
        final plan = DailyPlan(
          date: now, dayNumber: 1, priorityTopics: [],
          reviewQuestionIds: [], stretchGoalQuestionIds: [],
          targetQuestions: 10, targetMinutes: 30,
        );
        final copy = plan.copyWith(targetQuestions: 25, isRestDay: true);
        expect(copy.targetQuestions, 25);
        expect(copy.isRestDay, isTrue);
        expect(copy.date, now);
      });

    });

    group('JSON round-trip', () {
      test('keeps every persisted field and stores no completion state', () {
        // Completion is derived from adherence records, never stored on the
        // day (#566): the round-trip must preserve the plan the student sees
        // and carry no phantom completion bit that a reload would drop.
        final original = DailyPlan(
          date: DateTime(2026, 3, 4),
          dayNumber: 7,
          priorityTopics: [
            PlannedTopic(
              topicId: 't1',
              topicTitle: 'Kinematics',
              priority: 0.9,
              reason: 'Weak area',
              readinessScore: 0.4,
              reviewUrgency: 0.8,
              estimatedQuestions: 10,
              estimatedMinutes: 30,
              reasons: const ['needs review'],
            ),
          ],
          reviewQuestionIds: const ['q1', 'q2'],
          stretchGoalQuestionIds: const ['q3'],
          targetQuestions: 12,
          targetMinutes: 40,
          focus: 'Kinematics',
          isRestDay: true,
        );

        final json = original.toJson();
        expect(json.containsKey('isCompleted'), isFalse);

        final restored = DailyPlan.fromJson(json);
        expect(restored.date, original.date);
        expect(restored.dayNumber, original.dayNumber);
        expect(restored.priorityTopics.single.topicId, 't1');
        expect(restored.reviewQuestionIds, original.reviewQuestionIds);
        expect(
          restored.stretchGoalQuestionIds,
          original.stretchGoalQuestionIds,
        );
        expect(restored.targetQuestions, original.targetQuestions);
        expect(restored.targetMinutes, original.targetMinutes);
        expect(restored.focus, original.focus);
        expect(restored.isRestDay, original.isRestDay);
      });
    });
  });

  group('PlannedTopic', () {
    group('constructor', () {
      test('creates with required fields', () {
        final topic = PlannedTopic(
          topicId: 't1', topicTitle: 'Kinematics',
          priority: 0.9, reason: 'Weak area',
          readinessScore: 0.4, reviewUrgency: 0.8,
          estimatedQuestions: 10, estimatedMinutes: 30,
          reasons: ['needs review'],
        );
        expect(topic.topicId, 't1');
        expect(topic.topicTitle, 'Kinematics');
        expect(topic.priority, 0.9);
        expect(topic.subjectId, '');
      });

      test('accepts subjectId', () {
        final topic = PlannedTopic(
          topicId: 't1', topicTitle: 'Kinematics',
          priority: 1.0, reason: 'New topic',
          readinessScore: 0.0, reviewUrgency: 0.0,
          estimatedQuestions: 5, estimatedMinutes: 15,
          reasons: [], subjectId: 'sub-1',
        );
        expect(topic.subjectId, 'sub-1');
      });
    });

    group('toJson', () {
      test('serializes all fields', () {
        final topic = PlannedTopic(
          topicId: 't1', topicTitle: 'Kinematics',
          priority: 0.8, reason: 'Review',
          readinessScore: 0.6, reviewUrgency: 0.3,
          estimatedQuestions: 10, estimatedMinutes: 30,
          reasons: ['weak'], subjectId: 'sub-1',
        );
        final json = topic.toJson();
        expect(json['topicId'], 't1');
        expect(json['topicTitle'], 'Kinematics');
        expect(json['priority'], 0.8);
        expect(json['subjectId'], 'sub-1');
      });
    });

    group('fromJson', () {
      test('deserializes all fields', () {
        final json = {
          'topicId': 't1', 'topicTitle': 'Kinematics',
          'priority': 0.9, 'reason': 'Weak',
          'readinessScore': 0.4, 'reviewUrgency': 0.8,
          'estimatedQuestions': 10, 'estimatedMinutes': 30,
          'reasons': ['needs practice'],
        };
        final topic = PlannedTopic.fromJson(json);
        expect(topic.topicId, 't1');
        expect(topic.priority, 0.9);
        expect(topic.reasons, ['needs practice']);
        expect(topic.subjectId, '');
      });

      test('handles missing optional fields', () {
        final json = {
          'topicId': 't1', 'topicTitle': 'Kinematics',
          'priority': null, 'reason': 'Weak area',
          'readinessScore': null, 'reviewUrgency': null,
          'estimatedQuestions': null, 'estimatedMinutes': null,
          'reasons': null,
        };
        final topic = PlannedTopic.fromJson(json);
        expect(topic.priority, 0.0);
        expect(topic.readinessScore, 0.0);
        expect(topic.reviewUrgency, 0.0);
        expect(topic.estimatedQuestions, 0);
        expect(topic.estimatedMinutes, 0);
        expect(topic.reasons, []);
        expect(topic.subjectId, '');
      });
    });

    group('serialization roundtrip', () {
      test('preserves all fields', () {
        final original = PlannedTopic(
          topicId: 't1', topicTitle: 'Kinematics',
          priority: 0.9, reason: 'Review',
          readinessScore: 0.5, reviewUrgency: 0.7,
          estimatedQuestions: 15, estimatedMinutes: 45,
          reasons: ['weak', 'due'], subjectId: 'sub-1',
        );
        final restored = PlannedTopic.fromJson(original.toJson());
        expect(restored.topicId, original.topicId);
        expect(restored.priority, original.priority);
        expect(restored.subjectId, original.subjectId);
      });

      test('round-trip with empty reasons list', () {
        final original = PlannedTopic(
          topicId: 't1', topicTitle: 'Kinematics',
          priority: 0.5, reason: 'Maintenance',
          readinessScore: 0.6, reviewUrgency: 0.4,
          estimatedQuestions: 5, estimatedMinutes: 15,
          reasons: [],
        );
        final restored = PlannedTopic.fromJson(original.toJson());
        expect(restored.reasons, []);
        expect(restored.subjectId, '');
      });
    });
  });

  group('PlanSummary', () {
    group('constructor', () {
      test('creates with required fields', () {
        final summary = PlanSummary(
          totalQuestions: 100, totalMinutes: 300,
          newTopics: 5, reviewTopics: 3,
          estimatedCoverage: 0.8, focusAreas: ['Kinematics', 'Dynamics'],
        );
        expect(summary.totalQuestions, 100);
        expect(summary.totalMinutes, 300);
        expect(summary.newTopics, 5);
        expect(summary.reviewTopics, 3);
        expect(summary.estimatedCoverage, 0.8);
        expect(summary.focusAreas, ['Kinematics', 'Dynamics']);
        expect(summary.workloadDistribution, isNull);
      });

      test('accepts workloadDistribution', () {
        final summary = PlanSummary(
          totalQuestions: 50, totalMinutes: 150,
          newTopics: 2, reviewTopics: 1,
          estimatedCoverage: 0.6, focusAreas: [],
          workloadDistribution: {'monday': 30},
        );
        expect(summary.workloadDistribution, {'monday': 30});
      });
    });

    group('fromDailyPlans', () {
      test('folds the day targets into the totals', () {
        final days = [
          DailyPlan(
            date: DateTime(2026, 1, 1),
            dayNumber: 1,
            priorityTopics: [],
            reviewQuestionIds: [],
            stretchGoalQuestionIds: [],
            targetQuestions: 15,
            targetMinutes: 30,
          ),
          DailyPlan(
            date: DateTime(2026, 1, 2),
            dayNumber: 2,
            priorityTopics: [],
            reviewQuestionIds: [],
            stretchGoalQuestionIds: [],
            targetQuestions: 0,
            targetMinutes: 0,
            isRestDay: true,
          ),
          DailyPlan(
            date: DateTime(2026, 1, 3),
            dayNumber: 3,
            priorityTopics: [],
            reviewQuestionIds: [],
            stretchGoalQuestionIds: [],
            targetQuestions: 10,
            targetMinutes: 20,
          ),
        ];

        final summary = PlanSummary.fromDailyPlans(
          days,
          newTopics: 2,
          reviewTopics: 1,
          estimatedCoverage: 0.5,
          focusAreas: ['Algebra'],
          workloadDistribution: {'mon': 30},
        );

        // Zero-target rest days contribute nothing.
        expect(summary.totalQuestions, 25);
        expect(summary.totalMinutes, 50);
        expect(summary.newTopics, 2);
        expect(summary.reviewTopics, 1);
        expect(summary.estimatedCoverage, 0.5);
        expect(summary.focusAreas, ['Algebra']);
        expect(summary.workloadDistribution, {'mon': 30});
      });

      test('is empty for an empty plan', () {
        final summary = PlanSummary.fromDailyPlans(const []);
        expect(summary.totalQuestions, 0);
        expect(summary.totalMinutes, 0);
      });
    });

    group('toJson / fromJson', () {
      test('serialization roundtrip preserves data', () {
        final original = PlanSummary(
          totalQuestions: 100, totalMinutes: 300,
          newTopics: 5, reviewTopics: 3,
          estimatedCoverage: 0.8, focusAreas: ['Kinematics'],
          workloadDistribution: {'week1': 60.0},
        );
        final json = original.toJson();
        final restored = PlanSummary.fromJson(json);
        expect(restored.totalQuestions, original.totalQuestions);
        expect(restored.focusAreas, original.focusAreas);
        expect(restored.workloadDistribution, original.workloadDistribution);
      });

      test('handles missing optional fields', () {
        final json = {
          'totalQuestions': 50, 'totalMinutes': 150,
          'newTopics': null, 'reviewTopics': null,
          'estimatedCoverage': null, 'focusAreas': null,
        };
        final summary = PlanSummary.fromJson(json);
        expect(summary.newTopics, 0);
        expect(summary.reviewTopics, 0);
        expect(summary.estimatedCoverage, 0.0);
        expect(summary.focusAreas, []);
        expect(summary.workloadDistribution, isNull);
      });
    });
  });

  group('PlanRecommendation', () {
    group('constructor', () {
      test('creates with required fields', () {
        final rec = PlanRecommendation(
          topicId: 't1', reason: 'Weak area',
          recommendationType: 'review', priority: 0.8,
          explanations: ['Needs more practice'],
        );
        expect(rec.topicId, 't1');
        expect(rec.reason, 'Weak area');
        expect(rec.recommendationType, 'review');
        expect(rec.priority, 0.8);
        expect(rec.explanations, ['Needs more practice']);
        expect(rec.prerequisiteReason, isNull);
        expect(rec.weaknessReason, isNull);
        expect(rec.reviewReason, isNull);
      });
    });

    group('toJson / fromJson', () {
      test('serialization roundtrip preserves data', () {
        final original = PlanRecommendation(
          topicId: 't1', reason: 'Review', recommendationType: 'weakness',
          priority: 0.9, explanations: ['Low score'],
          prerequisiteReason: 'prereq', weaknessReason: 'weak',
          reviewReason: 'overdue',
        );
        final json = original.toJson();
        final restored = PlanRecommendation.fromJson(json);
        expect(restored.topicId, original.topicId);
        expect(restored.prerequisiteReason, original.prerequisiteReason);
        expect(restored.weaknessReason, original.weaknessReason);
        expect(restored.reviewReason, original.reviewReason);
      });

      test('handles missing optional fields', () {
        final json = {
          'topicId': 't1', 'reason': 'Reason',
          'recommendationType': 'type', 'priority': null,
          'explanations': null,
        };
        final rec = PlanRecommendation.fromJson(json);
        expect(rec.priority, 0.0);
        expect(rec.explanations, []);
        expect(rec.prerequisiteReason, isNull);
      });
    });
  });

  group('SyllabusGoal', () {
    group('constructor', () {
      test('creates with required fields', () {
        final goal = const SyllabusGoal(
          subjectId: 'sub-1', subjectTitle: 'IB Physics',
        );
        expect(goal.subjectId, 'sub-1');
        expect(goal.subjectTitle, 'IB Physics');
        expect(goal.syllabusCode, '');
        expect(goal.targetDays, 30);
        expect(goal.targetHoursPerDay, 1);
      });

      test('accepts all fields', () {
        final goal = const SyllabusGoal(
          subjectId: 'sub-1', subjectTitle: 'IB Physics',
          syllabusCode: 'IB-PHYS', targetDays: 90, targetHoursPerDay: 2,
        );
        expect(goal.syllabusCode, 'IB-PHYS');
        expect(goal.targetDays, 90);
        expect(goal.targetHoursPerDay, 2);
      });
    });

    group('toJson / fromJson', () {
      test('serialization roundtrip preserves data', () {
        final original = const SyllabusGoal(
          subjectId: 'sub-1', subjectTitle: 'IB Physics',
          syllabusCode: 'IB-PHYS', targetDays: 60, targetHoursPerDay: 2,
        );
        final json = original.toJson();
        final restored = SyllabusGoal.fromJson(json);
        expect(restored.subjectId, original.subjectId);
        expect(restored.syllabusCode, original.syllabusCode);
        expect(restored.targetDays, original.targetDays);
      });

      test('handles missing optional fields', () {
        final json = {
          'subjectId': 'sub-1',
        };
        final goal = SyllabusGoal.fromJson(json);
        expect(goal.subjectTitle, '');
        expect(goal.syllabusCode, '');
        expect(goal.targetDays, 30);
        expect(goal.targetHoursPerDay, 1);
      });
    });
  });
}
