import 'package:studyking/core/utils/answer_comparator.dart';
import 'package:studyking/core/utils/string_extensions.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/utils/plan_text.dart';
import 'package:studyking/core/utils/clock.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/serialized_write_queue.dart';
import 'package:studyking/core/utils/study_utils.dart';
import 'package:studyking/core/utils/time_utils.dart';
import 'package:studyking/features/practice/data/repositories/mastery_graph_repository.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/planner/data/repositories/plan_repository.dart';
import 'package:studyking/features/planner/data/repositories/plan_context_repository.dart';
import 'package:studyking/core/data/repositories/plan_adherence_repository.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';
import 'package:studyking/features/planner/services/syllabus_resolver.dart';
import 'package:studyking/features/planner/data/repositories/roadmap_repository.dart';
import 'package:studyking/features/subjects/data/curriculum_seed_data.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/models/topic_model.dart';
import 'package:studyking/features/planner/data/models/personal_learning_plan_model.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/data/models/plan_adherence_model.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/mastery_thresholds.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/core/utils/secret_redaction.dart';
import 'package:studyking/features/planner/services/planner_advisor_strategy.dart';
import 'package:studyking/features/planner/services/redistribution_window.dart';

class PlanGenerationConfig {
  /// Upper bound on plan length. One `DailyPlan` is built and persisted per
  /// day, so an unbounded value (a typo like 100000) freezes the UI and
  /// writes a huge plan record (#2128).
  static const int maxPlanDurationDays = 365;

  final int planDurationDays;
  final int targetQuestionsPerDay;
  final double targetMinutesPerDay;
  final double masteryThreshold;
  final int maxQuestionsPerTopic;
  final bool includeRestDays;
  final int restDayFrequency;

  /// Whether generation writes the plan itself. A caller that stores the
  /// result under its own plan id passes false, so one generation leaves
  /// exactly one record (#660).
  final bool persist;

  PlanGenerationConfig({
    this.persist = true,
    int planDurationDays = defaultPlanDurationDays,
    this.targetQuestionsPerDay = defaultQuestionsPerDay,
    this.targetMinutesPerDay = defaultMinutesPerDay,
    this.masteryThreshold = MasteryThresholds.defaultThreshold,
    this.maxQuestionsPerTopic = defaultMaxQuestionsPerTopic,
    this.includeRestDays = false,
    this.restDayFrequency = defaultPlanDurationDays,
  }) : planDurationDays = planDurationDays.clamp(1, maxPlanDurationDays);
}

class PersonalLearningPlanService {
  static final Logger _logger = const Logger('PersonalLearningPlanService');
  final MasteryGraphService _masteryService;
  final MasteryGraphRepository _repository;
  final TopicRepository _topicRepository;
  final PlanRepository _planRepository;
  final PlanContextRepository _planContextRepository;
  final PlanAdherenceRepository _adherenceRepository;
  final QuestionRepository _questionRepository;
  final SubjectRepository _subjectRepository;
  final RoadmapRepository _roadmapRepository;
  final SyllabusResolver? _syllabusResolver;
  final PlannerAdvisorStrategy? _advisor;
  final StudentIdService? _studentIdService;
  final Clock _clock;
  PlanGenerationConfig config;
  AppLocalizations? _l10n;

  PersonalLearningPlanService({
    MasteryGraphService? masteryService,
    MasteryGraphRepository? repository,
    TopicRepository? topicRepository,
    PlanRepository? planRepository,
    PlanContextRepository? planContextRepository,
    PlanAdherenceRepository? adherenceRepository,
    RoadmapRepository? roadmapRepository,
    QuestionRepository? questionRepository,
    SubjectRepository? subjectRepository,
    SyllabusResolver? syllabusResolver,
    PlannerAdvisorStrategy? advisor,
    StudentIdService? studentIdService,
    PlanGenerationConfig? config,
    AppLocalizations? l10n,
    Clock? clock,
  })  : _masteryService = masteryService ?? MasteryGraphService(),
        _repository = repository ?? MasteryGraphRepository(),
        _topicRepository = topicRepository ?? TopicRepository(),
        _planRepository = planRepository ?? PlanRepository(),
        _planContextRepository =
            planContextRepository ?? PlanContextRepository(),
        _adherenceRepository = adherenceRepository ?? PlanAdherenceRepository(),
        _roadmapRepository = roadmapRepository ?? RoadmapRepository(),
        _questionRepository = questionRepository ?? QuestionRepository(),
        _subjectRepository = subjectRepository ?? SubjectRepository(),
        _syllabusResolver = syllabusResolver,
        _advisor = advisor,
        _studentIdService = studentIdService,
        config = config ?? PlanGenerationConfig(),
        _l10n = l10n,
        _clock = clock ?? SystemClock();

  /// Updates the [AppLocalizations] used for generated plan strings.
  /// Called when the app locale changes (see `l10nProvider`), mirroring
  /// `PlanAdherenceOrchestrator.updateLocalization`, so regenerated plans
  /// use the new locale without re-creating the service.
  void updateLocalization(AppLocalizations l10n) {
    _l10n = l10n;
  }

  Future<Result<PersonalLearningPlan>> generatePlan(
    String studentId, {
    String courseName = '',
    String? subjectId,
  }) async {
    return _buildPlan(
      studentId: studentId,
      courseName: courseName,
      subjectId: subjectId,
    );
  }

  Future<Result<PersonalLearningPlan>> generatePlanFromSyllabus({
    required String studentId,
    required List<SyllabusGoal> syllabusGoals,
  }) async {
    return _buildPlan(
      studentId: studentId,
      syllabusGoals: syllabusGoals,
    );
  }

  Future<Result<PersonalLearningPlan>> _buildPlan({
    required String studentId,
    List<SyllabusGoal>? syllabusGoals,
    String courseName = '',
    String? subjectId,
  }) async {
    try {
      await _repository.init();
    } catch (e) {
      _logger.w('Failed to initialize repository for plan build', e);
      return Result.failure(e.toString());
    }
    if (syllabusGoals != null) {
      try {
        await _adherenceRepository.init();
      } catch (e) {
        _logger.w('Failed to initialize adherence repository', e);
      }
    }

    final masteryStatesResult = await _repository.getAllMasteryStates(studentId);
    if (masteryStatesResult.isFailure) {
      return Result.failure(masteryStatesResult.error);
    }

    final allDependenciesResult = await _repository.getAllDependencies();
    if (allDependenciesResult.isFailure) {
      return Result.failure(allDependenciesResult.error);
    }

    var topicMastery = masteryStatesResult.data!;
    final dependencies = allDependenciesResult.data!;
    final dependencyMap = {for (var d in dependencies) d.topicId: d};

    var completedTopicIds = topicMastery
        .where((s) => MasteryThresholds.isStateMastered(
              s,
              threshold: config.masteryThreshold,
            ))
        .map((s) => s.topicId)
        .toSet();

    if (topicMastery.isEmpty && courseName.isNotEmpty && syllabusGoals == null) {
      return _buildEmptyMasteryPlan(
        studentId: studentId,
        courseName: courseName,
      );
    }

    if (topicMastery.isEmpty && syllabusGoals == null) {
      return Result.failure(
        'You need to add a subject and its topics before generating a plan.',
      );
    }

    var emptyCoursePlan = false;
    // With no mastery at all there is nothing to leak from another subject;
    // the course gets its empty-mastery plan below.
    if (courseName.isNotEmpty && topicMastery.isNotEmpty) {
      // Every failure here ends the generation: falling through would plan
      // all subjects under this course's name (#4225).
      try {
        final subjectInitResult = await _subjectRepository.init();
        if (subjectInitResult.isFailure) {
          _logger.w('Failed to open subjects for plan scope',
              subjectInitResult.error);
          return Result.failure(subjectInitResult.error);
        }
        final subjectsResult = await _subjectRepository.getAll();
        if (subjectsResult.isFailure) {
          _logger.w(
              'Failed to read subjects for plan scope', subjectsResult.error);
          return Result.failure(subjectsResult.error);
        }
        final matches = (subjectsResult.data ?? [])
            .where((s) => subjectId != null
                ? s.id == subjectId
                : AnswerComparator.areEquivalent(s.name, courseName))
            .toList();
        if (matches.length != 1) {
          final refusal = matches.isEmpty
              ? 'No subject is called "$courseName". Use the exact subject name.'
              : 'Several subjects are called "$courseName". Rename one first.';
          _logger.w('Plan scope unresolved: $refusal');
          return Result.failure(refusal);
        }
        final topicInitResult = await _topicRepository.init();
        if (topicInitResult.isFailure) {
          _logger.w(
              'Failed to open topics for plan scope', topicInitResult.error);
          return Result.failure(topicInitResult.error);
        }
        final topicsResult =
            await _topicRepository.getBySubject(matches.single.id);
        if (topicsResult.isFailure) {
          _logger.w('Failed to read topics for plan scope', topicsResult.error);
          return Result.failure(topicsResult.error);
        }
        final subjectTopicIds =
            (topicsResult.data ?? []).map((t) => t.id).toSet();
        final filteredMastery = topicMastery
            .where((s) => subjectTopicIds.contains(s.topicId))
            .toList();
        // A course-scoped plan must only use that subject's mastery.
        // Keeping another subject's states when the filter matches
        // nothing would schedule Physics topics under a Chemistry
        // plan and skew the summary denominator (#519), so an empty
        // filter falls back to the course's empty-mastery plan.
        if (filteredMastery.isEmpty) {
          emptyCoursePlan = true;
        } else {
          topicMastery = filteredMastery;
          completedTopicIds = topicMastery
              .where((s) => MasteryThresholds.isStateMastered(
                    s,
                    threshold: config.masteryThreshold,
                  ))
              .map((s) => s.topicId)
              .toSet();
        }
      } catch (e) {
        _logger.w('Failed to resolve subject for mastery filtering', e);
        return Result.failure(e.toString());
      }
    }
    if (emptyCoursePlan) {
      return _buildEmptyMasteryPlan(
        studentId: studentId,
        courseName: courseName,
      );
    }

    final allTopics = <String, Topic>{};
    if (syllabusGoals != null) {
      for (final goal in syllabusGoals) {
        final topicsResult = await _topicRepository.getBySubject(goal.subjectId);
        if (topicsResult.isFailure) {
          _logger.w(
            'Failed to load syllabus topics for subject ${goal.subjectId}',
            topicsResult.error,
          );
          return Result.failure(
            topicsResult.error ?? 'Failed to load syllabus topics',
          );
        }
        final topics = topicsResult.data ?? [];
        for (final topic in topics) {
          allTopics[topic.id] = topic;
        }
      }
      // A syllabus-scoped plan must only schedule topics of the selected
      // syllabi. Mastery states carry no subject, so the selected subjects'
      // topic ids are the filter: without it, mastery from an unselected
      // subject leaks into the daily plans while the subject tabs and
      // subject_plans metadata only expose the selected goals.
      if (allTopics.isNotEmpty) {
        final selectedTopicIds = allTopics.keys.toSet();
        topicMastery = topicMastery
            .where((s) => selectedTopicIds.contains(s.topicId))
            .toList();
        completedTopicIds = topicMastery
            .where((s) => MasteryThresholds.isStateMastered(
                  s,
                  threshold: config.masteryThreshold,
                ))
            .map((s) => s.topicId)
            .toSet();
      }
    }

    final recommendations = _buildRecommendations(
      topicMastery: topicMastery,
      dependencyMap: dependencyMap,
      completedTopicIds: completedTopicIds,
    );

    if (syllabusGoals != null) {
      _addSyllabusRecommendations(
        recommendations: recommendations,
        syllabusTopicIds: allTopics.keys.toSet(),
      );
    }

    // A non-empty syllabus goal that resolves to no topics and has no
    // mastery recommendations must not yield a successful all-empty plan.
    if (syllabusGoals != null &&
        syllabusGoals.isNotEmpty &&
        allTopics.isEmpty &&
        recommendations.isEmpty) {
      _logger.w(
        'Syllabus plan requested for ${syllabusGoals.length} subject(s) '
        'but no topics resolved and no mastery recommendations exist',
      );
      return Result.failure(
        'No topics could be loaded for the syllabus subjects; '
        'cannot generate a plan with no topics.',
      );
    }

    recommendations.sort((a, b) => b.priority.compareTo(a.priority));

    List<List<String>>? learningLevels;
    final resolver = _syllabusResolver;
    if (resolver != null) {
      try {
        // Resolve levels per distinct subject id present in this plan:
        // the syllabus goals' subjects, the syllabus topics fetched
        // above, and the subjects backing the recommendations. The
        // student id is never a subject id — passing it queried
        // `getBySubject(studentId)`, matched nothing, and silently
        // dropped learning-level ordering on the primary path.
        final subjectIds = <String>{};
        if (syllabusGoals != null) {
          for (final goal in syllabusGoals) {
            if (goal.subjectId.isNotEmpty) subjectIds.add(goal.subjectId);
          }
        }
        for (final topic in allTopics.values) {
          if (topic.subjectId.isNotEmpty) subjectIds.add(topic.subjectId);
        }
        try {
          await _topicRepository.init();
          final topicsResult = await _topicRepository.getAll();
          if (topicsResult.isSuccess) {
            final recommendationTopicIds =
                recommendations.map((r) => r.topicId).toSet();
            for (final topic in topicsResult.data ?? const <Topic>[]) {
              if (recommendationTopicIds.contains(topic.id) &&
                  topic.subjectId.isNotEmpty) {
                subjectIds.add(topic.subjectId);
              }
            }
          } else {
            _logger.w(
              'Failed to load topics for syllabus resolution: '
              '${topicsResult.error ?? 'unknown error'}',
            );
          }
        } catch (e) {
          _logger.w('Failed to read topics for syllabus resolution', e);
        }

        if (subjectIds.isNotEmpty) {
          final allNodes = <SyllabusTopicNode>[];
          for (final subjectId in subjectIds) {
            final resolved = await resolver.resolveSyllabus(
              subjectId: subjectId,
              studentId: studentId,
              l10n: _l10n,
            );
            if (resolved.isSuccess && resolved.data!.isNotEmpty) {
              allNodes.addAll(resolved.data!);
            } else if (resolved.isFailure) {
              _logger.w(
                'Failed to resolve syllabus for subject $subjectId: '
                '${resolved.error ?? 'unknown error'}',
              );
            }
          }
          if (allNodes.isNotEmpty) {
            learningLevels = resolver.buildLearningLevels(allNodes);
          }
        }
      } catch (e) {
        _logger.w('Failed to resolve syllabus', e);
      }
    }

    final advisor = _advisor;
    Map<String, dynamic> advisorMetadata;
    if (advisor != null) {
      final weakResult = await _masteryService.getWeakTopics(studentId);
      final weakTopicIds = weakResult.isSuccess
          ? weakResult.data!.map((s) => s.topicId).toList()
          : <String>[];
      final atRiskResult = await getAtRiskTopicIds(studentId);
      final atRiskIds = atRiskResult.data ?? [];
      final adherenceResult = await getCurrentAdherence(studentId);
      final lowDaysResult = await getConsecutiveLowAdherenceDays(studentId);
      final adherence = adherenceResult.data ?? 0.0;
      final lowDays = lowDaysResult.data ?? 0;

      final analysisResult = await advisor.analyzeForPlanGeneration(
        studentId: studentId,
        courseName: courseName,
        planDurationDays: config.planDurationDays,
        targetMinutesPerDay: config.targetMinutesPerDay,
        weakTopicIds: weakTopicIds,
        atRiskTopicIds: atRiskIds,
        currentAdherence: adherence,
        consecutiveLowAdherenceDays: lowDays,
      );
      advisorMetadata = analysisResult.isSuccess
          ? analysisResult.data!.toJson()
          : <String, dynamic>{};
    } else {
      advisorMetadata = <String, dynamic>{};
    }

    final dailyPlans = await _generateDailyPlans(
      studentId: studentId,
      recommendations: recommendations,
      dependencyMap: dependencyMap,
      completedTopicIds: completedTopicIds,
      learningLevels: learningLevels,
      courseName: courseName,
    );

    final linkedPlans = await _linkQuestionsToDailyPlans(dailyPlans);

    // Never report a syllabus plan that schedules nothing as generated.
    if (syllabusGoals != null &&
        syllabusGoals.isNotEmpty &&
        linkedPlans.every((d) => d.priorityTopics.isEmpty)) {
      _logger.w(
        'Syllabus plan generation produced no scheduled topics '
        'for ${syllabusGoals.length} subject(s)',
      );
      return Result.failure(
        'No topics could be scheduled for the syllabus subjects; '
        'cannot generate a plan with no topics.',
      );
    }

    final totalSyllabusTopics = allTopics.isNotEmpty
        ? allTopics.length
        : topicMastery.length;
    final summary = _generateSummary(linkedPlans, recommendations,
        totalSyllabusTopics: totalSyllabusTopics, courseName: courseName);

    final Map<String, List<DailyPlan>> subjectPlansMap = {};
    if (syllabusGoals != null) {
      for (final goal in syllabusGoals) {
        final plansForSubject = linkedPlans.where((plan) =>
            plan.priorityTopics.any((t) => t.subjectId == goal.subjectId)).toList();
        if (plansForSubject.isNotEmpty) {
          subjectPlansMap[goal.subjectId] = plansForSubject;
        }
      }
    }

    final baseMetadata = <String, dynamic>{
      // Persist the rest-day configuration so a later regeneration can reuse
      // the student's actual settings instead of forcing weekly rest days
      // (#2548).
      'include_rest_days': config.includeRestDays,
      'rest_day_frequency': config.restDayFrequency,
      if (syllabusGoals != null)
        'syllabus_goals': syllabusGoals.map((g) => g.toJson()).toList(),
      if (syllabusGoals != null && subjectPlansMap.isNotEmpty)
        'subject_plans': subjectPlansMap.map(
          (k, v) => MapEntry(k, v.map((e) => e.toJson()).toList()),
        ),
    };
    if (advisorMetadata.isNotEmpty) {
      baseMetadata['advisor_analysis'] = advisorMetadata;
    }
    final metadata = baseMetadata;

    final plan = PersonalLearningPlan(
      studentId: studentId,
      generatedAt: _clock.now(),
      dailyPlans: linkedPlans,
      summary: summary,
      recommendations: recommendations,
      planDurationDays: config.planDurationDays,
      targetMinutesPerDay: config.targetMinutesPerDay,
      targetQuestionsPerDay: config.targetQuestionsPerDay,
      metadata: metadata,
    );

    if (!config.persist) return Result.success(plan);
    try {
      await _planRepository.init();
      final saveResult = await _planRepository.savePlan(plan);
      if (saveResult.isFailure) {
        // A failed write must not be reported as a generated plan (#517,
        // #1944): the caller would show success while nothing was persisted.
        _logger.w('Failed to save generated plan', saveResult.error);
        return Result.failure(saveResult.error);
      }
    } catch (e) {
      _logger.w('Failed to save generated plan', e);
      return Result.failure(
          'PersonalLearningPlanService._buildPlan: $e');
    }

    return Result.success(plan);
  }

  Future<Result<PersonalLearningPlan>> _buildEmptyMasteryPlan({
    required String studentId,
    required String courseName,
  }) async {
    final now = _clock.now();
    final dailyPlans = <DailyPlan>[];
    final totalDays = config.planDurationDays;

    String? resolvedSubjectId;
    final realTopics = <Topic>[];
    try {
      final subjectRepo = _subjectRepository;
      final subjectInitResult = await subjectRepo.init();
      if (subjectInitResult.isFailure) {
        _logger.w(
          'Failed to initialize subject repository for empty mastery plan',
          subjectInitResult.error,
        );
      }
      final subjectsResult = await subjectRepo.getAll();
      if (subjectsResult.isSuccess) {
        final matchingSubject = (subjectsResult.data ?? []).where(
          (s) => AnswerComparator.areEquivalent(s.name, courseName),
        ).firstOrNull;
        if (matchingSubject != null) {
          resolvedSubjectId = matchingSubject.id;
          await _topicRepository.init();
          final topicsResult = await _topicRepository.getBySubject(matchingSubject.id);
          if (topicsResult.isSuccess) {
            realTopics.addAll(topicsResult.data ?? []);
          }
        }
      }
    } catch (e) {
      _logger.w('Failed to resolve subject/topics for empty mastery plan', e);
    }

    // When no real subject exists, resolve a seed curriculum only by an
    // exact curriculum name (e.g. "IB Chemistry"). Free text is never
    // keyword-guessed into a curriculum (#1694): on no match the plan
    // keeps placeholder topics and the student can pick explicitly.
    // Per vision_next_term.md §4.3, auto-created artefacts are marked
    // with validation status until reviewed.
    final bool useRealTopics = resolvedSubjectId != null && realTopics.isNotEmpty;

    CurriculumSeedEntry? seedEntry;
    if (!useRealTopics) {
      seedEntry = findSeedEntry(courseName);
    }
    final useSeedTopics = seedEntry != null;

    final defaultTopicCount = useRealTopics
        ? realTopics.length
        : (totalDays / 7).ceil().clamp(3, 20);

    final topicNames = <String>[];
    final topicIds = <String>[];
    if (useRealTopics) {
      for (final topic in realTopics) {
        topicNames.add(topic.title);
        topicIds.add(topic.id);
      }
    } else if (useSeedTopics) {
      for (final topic in seedEntry.topics) {
        topicNames.add(topic.title);
        topicIds.add('seed_${courseName.normalized}_${topic.sortOrder}');
      }
      // If the course is longer than the seed topics, cycle through them.
    } else {
      // Placeholder ids are derived from the topic index, not the day:
      // the titles cycle, so a repeated title must keep one id or
      // mastery/questions/progress keyed by topicId never accumulate.
      for (var i = 1; i <= defaultTopicCount; i++) {
        topicNames.add('$courseName - Topic $i');
        topicIds.add('generated_${i}_$studentId');
      }
    }

    // Rotation advances only on teaching days (#3308): indexing by
    // calendar day let each rest day consume a topic slot, so with
    // enough rest days some topics were never taught.
    var teachingDayIndex = 0;
    for (var day = 1; day <= totalDays; day++) {
      final isRestDay = config.includeRestDays && day % config.restDayFrequency == 0;

      if (isRestDay) {
        dailyPlans.add(DailyPlan(
          date: addCalendarDays(now, day - 1),
          dayNumber: day,
          priorityTopics: [],
          reviewQuestionIds: [],
          stretchGoalQuestionIds: [],
          targetQuestions: 0,
          targetMinutes: 0,
          focus: PlanText.planRestAndReview(),
          isRestDay: true,
        ));
        continue;
      }

      final topicIndex = teachingDayIndex % topicNames.length;
      teachingDayIndex++;
      // Every branch pre-fills topicIds in the same order as topicNames,
      // so a cycled topic keeps its id across repetitions.
      final topicId = topicIds[topicIndex];
      final effectiveSubjectId = resolvedSubjectId ?? '';
      final topicReason = useSeedTopics
          ? 'Seed curriculum topic for $courseName'
          : 'New topic from $courseName';
      dailyPlans.add(DailyPlan(
        date: addCalendarDays(now, day - 1),
        dayNumber: day,
        priorityTopics: [
          PlannedTopic(
            topicId: topicId,
            topicTitle: topicNames[topicIndex],
            priority: 1.0,
            reason: topicReason,
            readinessScore: 0.5,
            reviewUrgency: 0.0,
            estimatedQuestions: config.targetQuestionsPerDay,
            estimatedMinutes: config.targetMinutesPerDay.toInt(),
            reasons: ['Part of $courseName curriculum'],
            subjectId: effectiveSubjectId,
          ),
        ],
        reviewQuestionIds: [],
        stretchGoalQuestionIds: [],
        targetQuestions: config.targetQuestionsPerDay,
        targetMinutes: config.targetMinutesPerDay.round(),
        focus: 'Study: ${topicNames[topicIndex]}',
      ));
    }

    final linkedPlans = await _linkQuestionsToDailyPlans(dailyPlans);

    // Fold the day targets rather than multiplying the daily config by the
    // plan length: rest days carry zero targets, so a multiplication counts
    // them as full workload and breaks the summary == dailyPlans invariant.
    final summary = PlanSummary.fromDailyPlans(
      linkedPlans,
      newTopics: topicNames.length,
      estimatedCoverage: useRealTopics ? 0.5 : (useSeedTopics ? 0.5 : 0.3),
      focusAreas: topicNames.take(3).toList(),
    );

    final metadata = <String, dynamic>{
      'course_name': courseName,
      'empty_mastery_fallback': true,
    };
    if (useSeedTopics) {
      metadata['ai-generated'] = true;
      metadata['validation_status'] = 'seed_curriculum';
      metadata['seed_curriculum_name'] = seedEntry.curriculumName;
    }

    final plan = PersonalLearningPlan(
      studentId: studentId,
      generatedAt: now,
      dailyPlans: linkedPlans,
      summary: summary,
      recommendations: [],
      planDurationDays: config.planDurationDays,
      targetMinutesPerDay: config.targetMinutesPerDay,
      targetQuestionsPerDay: config.targetQuestionsPerDay,
      metadata: metadata,
    );

    if (!config.persist) return Result.success(plan);
    try {
      await _planRepository.init();
      final saveResult = await _planRepository.savePlan(plan);
      if (saveResult.isFailure) {
        // Same failure-as-success class as _buildPlan (#517/#546).
        _logger.w('Failed to save empty mastery plan', saveResult.error);
        return Result.failure(saveResult.error);
      }
    } catch (e) {
      _logger.w('Failed to save empty mastery plan', e);
      return Result.failure(
          'PersonalLearningPlanService._buildEmptyMasteryPlan: $e');
    }

    return Result.success(plan);
  }

  List<PlanRecommendation> _buildRecommendations({
    required List<MasteryState> topicMastery,
    required Map<String, TopicDependency> dependencyMap,
    required Set<String> completedTopicIds,
  }) {
    return topicMastery.map((state) {
      final dependency = dependencyMap[state.topicId];
      final isPrereq = dependency?.prerequisites.any((p) => !completedTopicIds.contains(p)) ?? false;
      final downstreamCount = dependency?.downstreamTopics.length ?? 0;
      final priority = dependency?.calculatePriority(
            masteryState: state.accuracy,
            isPrerequisite: isPrereq,
            downstreamCount: downstreamCount,
          ) ??
          (1 - state.accuracy);

      final explanations = <String>[];
      if (state.accuracy < 0.6) {
        explanations.add(PlanText.planAccuracyLow());
      }
      if (state.reviewUrgency > 0.7) {
        explanations.add(PlanText.planReviewOverdue());
      }
      if (state.currentStreak < 3) {
        explanations.add(PlanText.planStreakLow());
      }
      if (isPrereq) {
        explanations.add(PlanText.planPrerequisite());
      }
      if (downstreamCount > 0) {
        explanations.add(PlanText.planBlocksDownstream(downstreamCount));
      }

      return PlanRecommendation(
        topicId: state.topicId,
        reason: _generateRecommendationReason(state),
        recommendationType: _classifyRecommendation(state),
        priority: priority,
        explanations: explanations,
        prerequisiteReason: isPrereq ? PlanText.planRequiredForDependent() : null,
        weaknessReason: state.accuracy < 0.6 ? PlanText.planWeakPerformance() : null,
        reviewReason: state.reviewUrgency > 0.7 ? PlanText.planHighForgettingRisk() : null,
      );
    }).toList();
  }

  void _addSyllabusRecommendations({
    required List<PlanRecommendation> recommendations,
    required Set<String> syllabusTopicIds,
  }) {
    for (final topicId in syllabusTopicIds) {
      if (!recommendations.any((r) => r.topicId == topicId)) {
        recommendations.add(PlanRecommendation(
          topicId: topicId,
          reason: PlanText.planNewSyllabusTopic(),
          recommendationType: 'syllabus',
          priority: 1.0,
          explanations: [PlanText.planPartOfSyllabusGoal()],
        ));
      }
    }
  }

  Future<List<DailyPlan>> _linkQuestionsToDailyPlans(
    List<DailyPlan> dailyPlans,
  ) async {
    try {
      final initResult = await _questionRepository.init();
      if (initResult.isFailure) {
        _logger.w(
          'Failed to initialize question repository for linking questions',
          initResult.error,
        );
        return dailyPlans;
      }
      final allQuestions = await _questionRepository.getAll();
      final allQuestionsList = allQuestions.data ?? [];
      final now = _clock.now();
      // Each due question belongs to at most one day: the first study day
      // whose window end passes its due date. Due dates in the future land
      // on their own day instead of no day, a question due today no longer
      // repeats on every later day, and already-overdue questions land on
      // the first study day that schedules their topic.
      final attachedQuestionIds = <String>{};

      return dailyPlans.map((plan) {
        if (plan.isRestDay) return plan;

        final dayStart = plan.date.dateOnly;
        final dayEnd = addCalendarDays(dayStart, 1);

        final reviewIds = <String>[];
        final stretchIds = <String>[];

        for (final topic in plan.priorityTopics) {
          final topicQuestions = allQuestionsList
              .where((q) => q.topicId == topic.topicId)
              .toList();

          if (topic.reviewUrgency > 0.6) {
            final dueQuestions = topicQuestions
                .where((q) {
                  final due = q.nextReview;
                  if (due == null) return false;
                  if (attachedQuestionIds.contains(q.id)) return false;
                  final inDayWindow =
                      !due.isBefore(dayStart) && due.isBefore(dayEnd);
                  final overdue = due.isBefore(now);
                  return inDayWindow || overdue;
                })
                .take(3)
                .map((q) => q.id)
                .toList();
            attachedQuestionIds.addAll(dueQuestions);
            reviewIds.addAll(dueQuestions);
          }

          if (topic.readinessScore > 0.7) {
            final stretchFromTopic = topicQuestions
                .where((q) => q.difficulty >= 3)
                .take(2)
                .map((q) => q.id)
                .toList();
            stretchIds.addAll(stretchFromTopic);
          }
        }

        return plan.copyWith(
          reviewQuestionIds: reviewIds,
          stretchGoalQuestionIds: stretchIds,
        );
      }).toList();
    } catch (e) {
      _logger.w('Failed to link questions to daily plans', e);
      return dailyPlans;
    }
  }

  /// Serializes adherence read-modify-write per student: the focus timer,
  /// tutor and practice screen all record sessions concurrently, and each
  /// call merges today's rows before writing them back, so interleaved calls
  /// would otherwise overwrite each other's actuals (lost update). Shared
  /// across instances because the Hive box is global.
  static final SerializedWriteQueue _adherenceWrites = SerializedWriteQueue();

  Future<Result<void>> recordDailyAdherence({
    required String studentId,
    required int actualQuestions,
    required int actualMinutes,
    String? planId,
    Set<AdherenceDimension>? reportedDimensions,
  }) {
    return _adherenceWrites.run(
      studentId,
      () => _recordDailyAdherence(
        studentId: studentId,
        actualQuestions: actualQuestions,
        actualMinutes: actualMinutes,
        planId: planId,
        reportedDimensions: reportedDimensions,
      ),
    );
  }

  Future<Result<void>> _recordDailyAdherence({
    required String studentId,
    required int actualQuestions,
    required int actualMinutes,
    String? planId,
    Set<AdherenceDimension>? reportedDimensions,
  }) async {
    try {
      await _adherenceRepository.init();
      final planInitResult = await _planRepository.init();
      if (planInitResult.isFailure) {
        _logger.w(
            'Failed to init plan repository for adherence record for '
            '${redactIdentifier(studentId)}',
            planInitResult.error);
        return Result.failure(
            planInitResult.error ?? 'Failed to init plan repository');
      }
      final planResult = await _planRepository.loadPlan(studentId);
      if (planResult.isFailure) {
        _logger.w('Failed to load plan for adherence record for $studentId',
            planResult.error);
        return Result.failure(planResult.error);
      }
      final plan = planResult.data;
      if (plan == null) return Result.success(null);

      final today = _clock.now();
      final dayNumber = _getPlanDayNumber(plan, today);
      DailyPlan? todayPlan;
      if (dayNumber != null && dayNumber >= 1 && dayNumber <= plan.dailyPlans.length) {
        todayPlan = plan.dailyPlans[dayNumber - 1];
      }

      final plannedQuestions = todayPlan?.targetQuestions ?? 0;
      final plannedMinutes = todayPlan?.targetMinutes ?? 0;

      // Rest days and days outside the plan have no planned workload.
      // Recording a session against 0/0 would score it as perfect
      // adherence and inflate the average, completed days and streaks
      // (#520); there is nothing to adhere to, so nothing is recorded.
      if (plannedQuestions == 0 && plannedMinutes == 0) {
        _logger.d(
            'No planned workload for $studentId today (rest day or outside the plan); skipping adherence record');
        return Result.success(null);
      }

      // One record per calendar day: several sessions finish per day, so
      // sum the new actuals onto today's existing rows and keep a single
      // planned target. Scoring each session against the whole-day target
      // under-reports multi-session days and can trigger redistribution
      // while the day is still on track.
      // One row per day AND per plan: another plan's row for today keeps its
      // own actuals after a mid-day plan switch (#4200).
      final rowPlanId =
          planId == null || planId.isEmpty ? plan.planId : planId;
      final existingResult =
          await _adherenceRepository.getByPlan(studentId, rowPlanId);
      // A failed read is not "no records today": the earlier sessions'
      // actuals are unknown, so the day row cannot be computed safely.
      // Return failure before writing or redistributing on partial data.
      if (existingResult.isFailure) {
        _logger.w(
            'Failed to read adherence records for $studentId',
            existingResult.error);
        return Result.failure(existingResult.error);
      }
      final existingToday = (existingResult.data ?? [])
          .where((r) => r.date.dateOnly == today.dateOnly)
          .toList()
        ..sort((a, b) => a.date.compareTo(b.date));

      var totalActualQuestions = actualQuestions;
      var totalActualMinutes = actualMinutes;
      String? recordId;
      DateTime recordDate = today;
      // What the day's row actually observed: the new session's dimensions
      // plus every dimension an earlier same-day row already reported. A
      // legacy row (no stored set) reports both, so the union never loses
      // evidence. Missingness stays explicit - a reported zero is never
      // reinterpreted as "not observed" (#1938).
      final reportedToday = <AdherenceDimension>{
        ...(reportedDimensions ?? AdherenceDimension.values),
        for (final r in existingToday) ...r.effectiveReportedDimensions,
      };
      if (existingToday.isNotEmpty) {
        recordId = existingToday.first.id;
        recordDate = existingToday.first.date;
        for (final r in existingToday) {
          totalActualQuestions += r.actualQuestions;
          totalActualMinutes += r.actualMinutes;
        }
      }

      final adherenceScore = calculateAdherenceScore(
        plannedQuestions: plannedQuestions,
        actualQuestions: totalActualQuestions,
        plannedMinutes: plannedMinutes,
        actualMinutes: totalActualMinutes,
        questionsReported: reportedToday.contains(AdherenceDimension.questions),
        minutesReported: reportedToday.contains(AdherenceDimension.minutes),
      );
      // Targets above are positive, so the score is never null here: new
      // rows are never off-plan. Legacy off-plan rows (written before rest
      // days were skipped) are still excluded by consumers through
      // countsTowardAdherence.
      final isOffPlan = adherenceScore == null;

      final model = PlanAdherenceModel(
        id: recordId ??
            'adh_${today.millisecondsSinceEpoch}_${studentId}_$rowPlanId',
        studentId: studentId,
        date: recordDate,
        plannedQuestions: plannedQuestions,
        actualQuestions: totalActualQuestions,
        plannedMinutes: plannedMinutes,
        actualMinutes: totalActualMinutes,
        adherenceScore: adherenceScore ?? 0.0,
        planId: rowPlanId,
        reportedDimensions: reportedToday,
        isOffPlan: isOffPlan,
      );

      // Collapse legacy same-day duplicates BEFORE writing the merged row:
      // `create` is a put by id, so writing first and then failing to delete
      // a superseded row would leave the merged totals next to the raw rows,
      // and the next session would sum them again (double-count, #1336).
      // Superseded rows already deleted are restored when a later delete (or
      // the merged write) fails, so the raw rows stay intact and the next
      // call re-merges correctly.
      final superseded = existingToday.skip(1).toList();
      final deleted = <PlanAdherenceModel>[];
      Future<void> restoreDeleted() async {
        for (final r in deleted) {
          final restore = await _adherenceRepository.create(r);
          if (restore.isFailure) {
            _logger.w(
              'Failed to restore superseded adherence record ${r.id}',
              restore.error,
            );
          }
        }
      }

      for (final r in superseded) {
        final deleteResult = await _adherenceRepository.delete(r.id);
        if (deleteResult.isFailure) {
          _logger.w(
            'Failed to delete superseded adherence record ${r.id}',
            deleteResult.error,
          );
          await restoreDeleted();
          return Result.failure(
            deleteResult.error ??
                'Failed to delete superseded adherence record ${r.id}',
          );
        }
        deleted.add(r);
      }

      final createResult = await _adherenceRepository.create(model);
      if (createResult.isFailure) {
        _logger.w(
            'Failed to persist daily adherence for $studentId',
            createResult.error);
        await restoreDeleted();
        return Result.failure(createResult.error);
      }

      // A day still in progress must never trigger redistribution: an
      // early session looks like a missed day (e.g. 25 of 60 minutes
      // with no questions yet scores 0.6*0 + 0.4*(25/60) < 0.3), but
      // the student may finish the day later, and nothing would undo
      // the inflation of future targets. Redistribution is therefore
      // deferred to finalized days only (strictly before today): the
      // first session recorded on a later day picks up the missed
      // minutes of every finalized low-adherence day that has not
      // been redistributed yet (i.e. on/after the last redistribution
      // date, which the previous redistribution stamped with the day
      // it ran -- finalized days before it were already handled, and
      // the day it ran became finalized the day after).
      final todayStart = today.dateOnly;
      final lastRedistributionRaw =
          plan.metadata?['lastRedistributionDate']?.toString();
      final lastRedistributionDate = lastRedistributionRaw == null
          ? null
          : DateTime.tryParse(lastRedistributionRaw)?.dateOnly;
      final finalizedByDate = <DateTime, List<PlanAdherenceModel>>{};
      for (final record in (existingResult.data ?? const <PlanAdherenceModel>[])
          .where((m) => m.countsTowardAdherence)) {
        final recordDate = record.date.dateOnly;
        if (!recordDate.isBefore(todayStart)) continue;
        if (lastRedistributionDate != null &&
            recordDate.isBefore(lastRedistributionDate)) {
          continue;
        }
        finalizedByDate.putIfAbsent(recordDate, () => []).add(record);
      }
      var finalizedMissedMinutes = 0;
      for (final dayRecords in finalizedByDate.values) {
        // Legacy same-day duplicates each carry the whole-day planned
        // target, so planned is the max and actuals sum, mirroring the
        // today aggregation above.
        var dayPlannedMinutes = 0;
        var dayPlannedQuestions = 0;
        var dayActualMinutes = 0;
        var dayActualQuestions = 0;
        final dayReportedDimensions = <AdherenceDimension>{};
        for (final record in dayRecords) {
          if (record.plannedMinutes > dayPlannedMinutes) {
            dayPlannedMinutes = record.plannedMinutes;
          }
          if (record.plannedQuestions > dayPlannedQuestions) {
            dayPlannedQuestions = record.plannedQuestions;
          }
          dayActualMinutes += record.actualMinutes;
          dayActualQuestions += record.actualQuestions;
          dayReportedDimensions.addAll(record.effectiveReportedDimensions);
        }
        final dayScore = calculateAdherenceScore(
          plannedQuestions: dayPlannedQuestions,
          actualQuestions: dayActualQuestions,
          plannedMinutes: dayPlannedMinutes,
          actualMinutes: dayActualMinutes,
          questionsReported:
              dayReportedDimensions.contains(AdherenceDimension.questions),
          minutesReported:
              dayReportedDimensions.contains(AdherenceDimension.minutes),
        );
        final missed = dayPlannedMinutes - dayActualMinutes;
        if (dayScore != null && dayScore < criticalAdherenceThreshold && missed > 0) {
          finalizedMissedMinutes += missed;
        }
      }
      if (finalizedMissedMinutes > 0) {
        // The plan snapshot read at entry may be stale by now: the adherence
        // writes above yield, and markRestDay / adjustPace / acceptPendingAction
        // can run in between. Redistribution saves the whole plan, so it must
        // patch a fresh load or it would silently revert those mutations.
        final freshPlanResult = await _planRepository.loadPlan(studentId);
        if (freshPlanResult.isFailure) {
          _logger.w(
            'Failed to reload plan before redistribution for $studentId',
            freshPlanResult.error,
          );
        } else if (freshPlanResult.data == null) {
          _logger.w(
            'Plan for $studentId disappeared before redistribution; skipping',
          );
        } else {
          final result = await redistributeMissedWorkload(
              studentId, finalizedMissedMinutes, freshPlanResult.data!);
          if (result.isFailure) {
            _logger.w('Failed to redistribute missed workload: ${result.error}');
          }
        }
      }

      // Milestones only complete for topics with actual study evidence:
      // a day-level score cannot tell which priority topic the questions
      // belonged to, so a half-done day used to complete every milestone
      // touched by the plan without any of those topics being studied
      // (#518). The mastery state's attempt log is the per-topic evidence.
      if (adherenceScore != null &&
          adherenceScore >= lowAdherenceThreshold &&
          todayPlan != null &&
          !todayPlan.isRestDay &&
          todayPlan.priorityTopics.isNotEmpty) {
        final masteryResult = await _repository.getAllMasteryStates(studentId);
        if (masteryResult.isFailure) {
          _logger.w('Failed to read mastery states for roadmap linking',
              masteryResult.error);
        } else {
          final attemptedToday = (masteryResult.data ?? [])
              .where((s) =>
                  s.totalAttempts > 0 && s.lastAttempt.dateOnly == todayStart)
              .map((s) => s.topicId)
              .toSet();
          final completedTopicIds = todayPlan.priorityTopics
              .map((t) => t.topicId)
              .where(attemptedToday.contains)
              .toList();
          if (completedTopicIds.isNotEmpty) {
            final roadmapResult = await linkDailyPlanToRoadmap(studentId, completedTopicIds);
            if (roadmapResult.isFailure) {
              _logger.w('Failed to update roadmap milestones during adherence record: ${roadmapResult.error}');
            }
          }
        }
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to record daily adherence', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> linkDailyPlanToRoadmap(
    String studentId,
    List<String> completedTopicIds,
  ) async {
    try {
      await _roadmapRepository.init();
      final roadmapsResult = await _roadmapRepository.getRoadmapsByStudent(studentId);
      final roadmaps = roadmapsResult.data ?? [];
      for (final roadmap in roadmaps) {
        if (roadmap.status == 'completed') continue;
        // Progress here only grows, so this never demotes a roadmap.
        bool changed = false;
        final updatedMilestones = roadmap.milestones.map((m) {
          if (m.isCompleted) return m;
          if (m.topicsCovered.isEmpty) return m;
          // A milestone usually spans many study days, but each call only
          // knows the topics studied today. Keep the evidence on the
          // milestone and grow it, otherwise progress can never pass one
          // day's share and the milestone never completes (#1251).
          final done = <String>{...m.completedTopicIds, ...completedTopicIds};
          final coveredTopics = m.topicsCovered.where(done.contains).toList();
          final covered = coveredTopics.length;
          if (covered == 0) return m;
          final progress = covered / m.topicsCovered.length;
          final isCompleted = covered == m.topicsCovered.length;
          // Legacy records store progress without the topic set; never
          // regress what they already show, but still record new evidence.
          final nextProgress =
              m.completedTopicIds.isEmpty && m.progress > progress
                  ? m.progress
                  : progress;
          final stored = m.completedTopicIds.toSet();
          final idsChanged = coveredTopics.any((t) => !stored.contains(t));
          // One covered topic used to complete the whole milestone; only
          // record forward progress, and complete it when every covered
          // topic is done. The set is persisted even when progress does not
          // move, or the next day would start from zero again.
          if (!isCompleted && nextProgress <= m.progress && !idsChanged) {
            return m;
          }
          changed = true;
          return m.copyWith(
            progress: nextProgress,
            isCompleted: isCompleted,
            completedTopicIds: coveredTopics,
          );
        }).toList();
        if (changed) {
          final completedCount = updatedMilestones.where((m) => m.isCompleted).length;
          final newPercentage = (completedCount / updatedMilestones.length * 100);
          final saveResult = await _roadmapRepository.saveRoadmap(roadmap.copyWith(
            milestones: updatedMilestones,
            completionPercentage: newPercentage,
            status: RoadmapModel.statusFor(newPercentage, roadmap.status),
          ));
          // A discarded save Result would report success while the
          // milestone completion was never persisted (#518).
          if (saveResult.isFailure) {
            _logger.w(
                'Failed to save roadmap ${roadmap.id} after completing milestones',
                saveResult.error);
            return Result.failure(saveResult.error);
          }
        }
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to link daily plan milestones to roadmaps', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<void>> redistributeMissedWorkloadForStudent(
    String studentId,
    int missedMinutes, {
    String strategy = 'days:3',
  }) async {
    try {
      await _planRepository.init();
      final planResult = await _planRepository.loadPlan(studentId);
      if (planResult.isFailure) {
        _logger.w(
            'Failed to load plan for redistribution for $studentId',
            planResult.error);
        return Result.failure(planResult.error);
      }
      final plan = planResult.data;
      if (plan == null) return Result.success(null);
      return await redistributeMissedWorkload(studentId, missedMinutes, plan, strategy: strategy);
    } catch (e) {
      _logger.w('Failed to redistribute missed workload for student: $e');
      return Result.failure('PersonalLearningPlanService.redistributeMissedWorkloadForStudent: $e');
    }
  }

  Future<Result<void>> redistributeMissedWorkload(
    String studentId,
    int missedMinutes,
    PersonalLearningPlan plan, {
    String strategy = 'days:3',
    DateTime? now,
  }) async {
    try {
      final todayStart = (now ?? _clock.now()).dateOnly;

      final metadata = plan.metadata ?? {};
      // Calendar-day comparison (DST-safe): skip when a redistribution
      // already ran today or yesterday. See RedistributionWindow.ranRecently
      // (#2855).
      if (RedistributionWindow.ranRecently(plan, todayStart)) {
        return Result.success(null);
      }

      // Days that can still receive redistributed minutes: future,
      // non-rest days. When there are none (the plan has ended, or every
      // remaining day is a rest day) there is nothing to redistribute
      // onto, so no-op gracefully. The shared window is the SAME predicate
      // the mentor context builder reports from -- one helper, one truth.
      final daysSinceLastActivity =
          (_studentIdService ?? StudentIdService.shared).getDaysSinceLastActivity();
      final window = RedistributionWindow.compute(
        plan,
        today: todayStart,
        strategy: strategy,
        absenceDays: daysSinceLastActivity,
      );
      if (window.remainingDays == 0) {
        return Result.success(null);
      }
      final windowIndexes = window.dayIndexes;
      final caps = window.caps;
      final totalCapacity = window.capacity;
      // Distribute exactly: floor per receiving day plus the
      // remainder to the first days, respecting each day's cap, and
      // stop when the budget is exhausted. Minutes a capped day
      // cannot take spill to later receiving days with spare
      // capacity, so the added total is the missed minutes or the
      // window's remaining capacity, whichever is smaller -- never
      // the ceil-per-day overshoot (10 missed over 3 days is
      // 4+3+3, not 4+4+4).
      final budget = missedMinutes <= 0
          ? 0
          : (missedMinutes < totalCapacity ? missedMinutes : totalCapacity);
      final extras = <int>[];
      if (windowIndexes.isNotEmpty) {
        final baseExtra = budget ~/ windowIndexes.length;
        final remainder = budget % windowIndexes.length;
        for (var j = 0; j < windowIndexes.length; j++) {
          final ideal = baseExtra + (j < remainder ? 1 : 0);
          extras.add(ideal < caps[j] ? ideal : caps[j]);
        }
        var leftover = budget - extras.fold<int>(0, (sum, e) => sum + e);
        for (var j = 0; j < extras.length && leftover > 0; j++) {
          final spare = caps[j] - extras[j];
          if (spare <= 0) continue;
          final add = spare < leftover ? spare : leftover;
          extras[j] += add;
          leftover -= add;
        }
      }
      final extraByIndex = <int, int>{
        for (var j = 0; j < windowIndexes.length; j++)
          windowIndexes[j]: extras[j],
      };
      final applied = extras.fold<int>(0, (sum, e) => sum + e);
      if (applied < missedMinutes) {
        // The rest is cap loss tracked in #516; keep a trace here so a
        // later retry can be reasoned about.
        _logger.w(
          'Redistribution for $studentId placed $applied of $missedMinutes '
          'missed minutes; ${missedMinutes - applied} remain unplaced',
        );
      }
      if (applied == 0) {
        // Nothing was placed (no budget, or every receiving day was full):
        // do not stamp lastRedistributionDate, or ranRecently would block
        // today's catch-up even though no minute was redistributed (#1337).
        return Result.success(null);
      }

      final updatedPlans = [
        for (var i = 0; i < plan.dailyPlans.length; i++)
          if ((extraByIndex[i] ?? 0) > 0)
            plan.dailyPlans[i].copyWith(
              targetMinutes:
                  plan.dailyPlans[i].targetMinutes + extraByIndex[i]!,
            )
          else
            plan.dailyPlans[i],
      ];

      final baseTargets = <String, dynamic>{
        for (final i in windowIndexes)
          plan.dailyPlans[i].date.dateOnly.toIso8601String():
              plan.dailyPlans[i].targetMinutes,
      };
      final updatedMetadata = Map<String, dynamic>.from(metadata)
        ..['lastRedistributionDate'] = todayStart.toIso8601String()
        // Baseline for the mentor prompt: the actual catch-up minutes are
        // derived as dailyPlans target deltas against these values, never
        // from targetMinutesPerDay arithmetic (#2837).
        ..['lastRedistributionBaseTargets'] = baseTargets;
      final updated = plan.copyWith(
        dailyPlans: updatedPlans,
        summary: summaryWithTotalsFrom(plan.summary, updatedPlans),
        metadata: updatedMetadata,
      );
      final saveResult = await _planRepository.savePlan(updated);
      if (saveResult.isFailure) {
        _logger.w('Failed to save redistributed plan', saveResult.error);
        return Result.failure(saveResult.error);
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to save redistributed plan', e);
      return Result.failure('PersonalLearningPlanService.redistributeMissedWorkload: $e');
    }
  }

  Future<Result<void>> extendPlan(String studentId, int extraDays) async {
    // Reject non-positive input before loading or saving (#1346): the loop
    // adds no days for extraDays <= 0 while planDurationDays would still be
    // adjusted, shrinking the duration below the real number of daily plans.
    if (extraDays < 1) {
      _logger.w('extendPlan rejected non-positive extraDays: $extraDays');
      return Result.failure('extraDays must be at least 1');
    }
    try {
      await _planRepository.init();
      final planResult = await _planRepository.loadPlan(studentId);
      if (planResult.isFailure) {
        _logger.w('Failed to load plan for extension for $studentId',
            planResult.error);
        return Result.failure(planResult.error);
      }
      final plan = planResult.data;
      if (plan == null) return Result.success(null);

      if (plan.dailyPlans.isEmpty) {
        return Result.failure(
            'PersonalLearningPlanService.extendPlan: no daily plans to extend');
      }

      final today = _clock.now().dateOnly;
      final lastDay = plan.dailyPlans.last.date.dateOnly;
      // Anchor at the later of today and the plan's last day (#1473): when the
      // plan already ended, extending by the missed-day count must add usable
      // days from today on instead of more days in the past.
      final anchor = lastDay.isAfter(today) ? lastDay : today;

      // Topics on past, unfinished days are still owed. Carrying them into
      // the new days gives the extension something to study instead of only
      // appending empty days that inflate the plan without recovering time.
      final unresolvedTopics = <PlannedTopic>[];
      final seenTopicIds = <String>{};
      for (final day in plan.dailyPlans) {
        if (!day.date.dateOnly.isBefore(today)) continue;
        for (final topic in day.priorityTopics) {
          if (seenTopicIds.add(topic.topicId)) unresolvedTopics.add(topic);
        }
      }

      final newPlans = <DailyPlan>[];
      var nextDayNumber = plan.dailyPlans.length + 1;

      for (var i = 1; i <= extraDays; i++) {
        final date = addCalendarDays(anchor, i);
        // Round-robin so every new day gets a share of the owed topics.
        final carried = <PlannedTopic>[
          for (var j = i - 1; j < unresolvedTopics.length; j += extraDays)
            unresolvedTopics[j],
        ];
        newPlans.add(DailyPlan(
          date: date,
          dayNumber: nextDayNumber++,
          priorityTopics: carried,
          reviewQuestionIds: [],
          stretchGoalQuestionIds: [],
          targetQuestions: plan.targetQuestionsPerDay,
          targetMinutes: plan.targetMinutesPerDay.round(),
          focus: 'Extended study day',
        ));
      }

      final extendedPlans = [...plan.dailyPlans, ...newPlans];
      final updated = plan.copyWith(
        dailyPlans: extendedPlans,
        summary: summaryWithTotalsFrom(plan.summary, extendedPlans),
        planDurationDays: plan.planDurationDays + extraDays,
      );

      final saveResult = await _planRepository.savePlan(updated);
      if (saveResult.isFailure) {
        _logger.w('Failed to save extended plan', saveResult.error);
        return Result.failure(saveResult.error);
      }
      return Result.success(null);
    } catch (e) {
      _logger.w('Failed to save extended plan', e);
      return Result.failure('PersonalLearningPlanService.extendPlan: $e');
    }
  }

  int? _getPlanDayNumber(PersonalLearningPlan plan, DateTime date) {
    for (final day in plan.dailyPlans) {
      if (day.date.year == date.year &&
          day.date.month == date.month &&
          day.date.day == date.day) {
        return day.dayNumber;
      }
    }
    return null;
  }


  /// Pre-fetches readiness, title, review-urgency, and subject ID for every
  /// unique topic in [topicIds] concurrently. Each topic's four lookups are
  /// batched with `Future.wait`, and the whole set is dispatched in a single
  /// `Future.wait` so generation is O(unique_topics) async calls instead of
  /// O(days × topics).
  Future<Map<String, _TopicData>> _prefetchTopicData(
    Set<String> topicIds,
    String studentId,
  ) async {
    if (topicIds.isEmpty) return {};

    final results = await Future.wait(
      topicIds.map((topicId) async {
        final data = await _fetchTopicData(topicId, studentId);
        return MapEntry(topicId, data);
      }),
    );
    return Map.fromEntries(results);
  }

  /// Fetches all four data points for a single topic in one batched call.
  ///
  /// [studentId] is the student the plan is being generated for; readiness
  /// and review urgency must be read for that student, not for whoever the
  /// [StudentIdService] singleton happens to point at (#2043).
  Future<_TopicData> _fetchTopicData(String topicId, String studentId) async {
    final readiness = _getReadinessScore(topicId, studentId);
    final title = _getTopicTitle(topicId);
    final urgency = _getReviewUrgency(topicId, studentId);
    final subject = _getSubjectId(topicId);

    final resolved = await Future.wait<double>([
      readiness,
      urgency,
    ]);
    final titleStr = await title;
    final subjectStr = await subject;
    return _TopicData(
      readinessScore: resolved[0],
      title: titleStr,
      reviewUrgency: resolved[1],
      subjectId: subjectStr,
    );
  }


  Future<List<DailyPlan>> _generateDailyPlans({
    required String studentId,
    required List<PlanRecommendation> recommendations,
    required Map<String, TopicDependency> dependencyMap,
    required Set<String> completedTopicIds,
    List<List<String>>? learningLevels,
    String courseName = '',
  }) async {
    final dailyPlans = <DailyPlan>[];
    final now = _clock.now();

    var recommendationIndex = 0;
    final questionsPerTopic = <String, int>{};

    final topicLevelMap = <String, int>{};
    if (learningLevels != null) {
      for (var level = 0; level < learningLevels.length; level++) {
        for (final topicId in learningLevels[level]) {
          topicLevelMap[topicId] = level;
        }
      }
    }

    final sortedRecs = List<PlanRecommendation>.from(recommendations);
    if (topicLevelMap.isNotEmpty) {
      sortedRecs.sort((a, b) {
        final aLevel = topicLevelMap[a.topicId] ?? 999;
        final bLevel = topicLevelMap[b.topicId] ?? 999;
        final levelCmp = aLevel.compareTo(bLevel);
        if (levelCmp != 0) return levelCmp;
        return b.priority.compareTo(a.priority);
      });
    }

    // Pre-fetch per-topic data (readiness, title, urgency, subjectId) for all
    // unique topics in parallel, so the day loop is O(days×topics) cache
    // lookups rather than O(days×topics) sequential async round-trips.
    final uniqueTopicIds = sortedRecs.map((r) => r.topicId).toSet();
    final topicData = await _prefetchTopicData(uniqueTopicIds, studentId);

    // Topics not yet scheduled stay pending across days instead of being
    // consumed permanently (the day loop cycles `sortedRecs`), and topics
    // scheduled on earlier generated days count as satisfying prerequisites
    // for later days.
    final plannedCompletedTopicIds = <String>{...completedTopicIds};

    for (var day = 1; day <= config.planDurationDays; day++) {
      final isRestDay = config.includeRestDays && day % config.restDayFrequency == 0;

      if (isRestDay) {
        dailyPlans.add(DailyPlan(
          date: addCalendarDays(now, day - 1),
          dayNumber: day,
          priorityTopics: [],
          reviewQuestionIds: [],
          stretchGoalQuestionIds: [],
          targetQuestions: 0,
          targetMinutes: 0,
          focus: PlanText.planRestAndReview(),
          isRestDay: true,
        ));
        continue;
      }

      final priorityTopics = <PlannedTopic>[];
      final reviewQuestionIds = <String>[];
      final stretchGoalQuestionIds = <String>[];

      var questionsToday = 0;
      var minutesToday = 0.0;
      // Consecutive recommendations rejected since the last topic was
      // scheduled. One full pass without scheduling means no topic can take
      // more work today (all capped or not ready), so the loop must stop
      // instead of cycling forever.
      var rejected = 0;
      final scheduledToday = <String>{};

      // Prerequisites satisfied by real completion or by topics scheduled
      // on earlier generated days. Topics scheduled today only unblock
      // dependents from tomorrow, so snapshot at the start of the day.
      final completedForToday = Set<String>.from(plannedCompletedTopicIds);

      while (questionsToday < config.targetQuestionsPerDay &&
             minutesToday < config.targetMinutesPerDay &&
             sortedRecs.isNotEmpty &&
             rejected < sortedRecs.length) {
        // Cycle the recommendation list so content spans the requested
        // duration instead of front-loading it into the first days.
        // questionsPerTopic never resets, so maxQuestionsPerTopic is what
        // throttles repeats across the whole plan.
        final rec = sortedRecs[recommendationIndex % sortedRecs.length];
        final dependency = dependencyMap[rec.topicId];

        final readinessScore = topicData[rec.topicId]?.readinessScore ?? 0.5;
        // Do not gate a topic on its own readiness: an unstudied topic
        // (readiness 0.0, or 0.5 when no mastery state exists) is exactly
        // what the plan should schedule. Passing null keeps only the
        // prerequisite check, matching get_syllabus_structure_tool.
        final isReady = dependency?.isReady(
              completedForToday.toList(),
              null,
            ) ??
            true;

        if (!isReady) {
          // Deferred, not dropped: reconsider on a later day.
          recommendationIndex++;
          rejected++;
          continue;
        }

        // At most one appearance per topic per day: a repeat within the
        // same day adds no new subject to the day.
        if (scheduledToday.contains(rec.topicId)) {
          recommendationIndex++;
          rejected++;
          continue;
        }

        final currentCount = questionsPerTopic[rec.topicId] ?? 0;
        if (currentCount >= config.maxQuestionsPerTopic) {
          recommendationIndex++;
          rejected++;
          continue;
        }

        final estimatedQuestions = (dependency?.estimatedQuestions ?? 5).clamp(1, config.maxQuestionsPerTopic - currentCount);
        final estimatedMinutes = dependency?.estimatedMinutes ?? 15;

        final topicTitle = topicData[rec.topicId]?.title ?? rec.topicId;
        final reviewUrgency = topicData[rec.topicId]?.reviewUrgency ?? 0.3;
        final subjectId = topicData[rec.topicId]?.subjectId ?? '';

        priorityTopics.add(PlannedTopic(
          topicId: rec.topicId,
          topicTitle: topicTitle,
          priority: rec.priority,
          reason: rec.reason,
          readinessScore: readinessScore,
          reviewUrgency: reviewUrgency,
          estimatedQuestions: estimatedQuestions,
          estimatedMinutes: estimatedMinutes,
          reasons: rec.explanations,
          subjectId: subjectId,
        ));

        questionsPerTopic[rec.topicId] = currentCount + estimatedQuestions;
        questionsToday += estimatedQuestions;
        minutesToday += estimatedMinutes.toDouble();
        scheduledToday.add(rec.topicId);
        recommendationIndex++;
        rejected = 0;
      }

      if (priorityTopics.isEmpty) {
        // Nothing left to study (content exhausted or nothing ready):
        // emit a rest day instead of a zero-target study day, which
        // `calculateAdherenceScore` would score as perfect adherence
        // for doing nothing.
        dailyPlans.add(DailyPlan(
          date: addCalendarDays(now, day - 1),
          dayNumber: day,
          priorityTopics: [],
          reviewQuestionIds: [],
          stretchGoalQuestionIds: [],
          targetQuestions: 0,
          targetMinutes: 0,
          focus: PlanText.planRestAndReview(),
          isRestDay: true,
        ));
        continue;
      }

      dailyPlans.add(DailyPlan(
        date: addCalendarDays(now, day - 1),
        dayNumber: day,
        priorityTopics: priorityTopics,
        reviewQuestionIds: reviewQuestionIds,
        stretchGoalQuestionIds: stretchGoalQuestionIds,
        targetQuestions: questionsToday,
        targetMinutes: minutesToday.round(),
        focus: _generateFocus(priorityTopics, courseName: courseName),
      ));

      plannedCompletedTopicIds.addAll(
        priorityTopics.map((t) => t.topicId),
      );
    }

    return dailyPlans;
  }

  String _generateRecommendationReason(MasteryState state) {
    return PlanText.recommendationReason(
      accuracy: state.accuracy,
      reviewUrgency: state.reviewUrgency,
    );
  }

  String _classifyRecommendation(MasteryState state) {
    if (state.reviewUrgency > MasteryThresholds.urgentReviewThreshold) {
      return 'review_urgent';
    }
    if (state.accuracy < 0.6) return 'weakness';
    if (state.readinessScore > 0.8) return 'stretch';
    if (state.masteryLevel.index < MasteryLevel.developing.index) return 'foundational';
    return 'practice';
  }

  Future<String> _getTopicTitle(String topicId) async {
    try {
      final topicResult = await _topicRepository.get(topicId);
      return topicResult.data?.title ?? topicId;
    } catch (e) {
      _logger.w('Failed to get topic title', e);
      return topicId;
    }
  }

  Future<double> _getReadinessScore(String topicId, String studentId) async {
    try {
      final result = await _masteryService.getReadinessScore(studentId, topicId);
      return result.isSuccess ? result.data! : 0.5;
    } catch (e) {
      _logger.w('Failed to get readiness score', e);
      return 0.5;
    }
  }

  Future<double> _getReviewUrgency(String topicId, String studentId) async {
    try {
      final result = await _masteryService.getReviewUrgency(studentId, topicId);
      return result.isSuccess ? result.data! : 0.3;
    } catch (e) {
      _logger.w('Failed to get review urgency', e);
      return 0.3;
    }
  }

  Future<String> _getSubjectId(String topicId) async {
    try {
      final topicResult = await _topicRepository.get(topicId);
      return topicResult.data?.subjectId ?? '';
    } catch (e) {
      _logger.w('Failed to get subject ID', e);
      return '';
    }
  }

  String _generateFocus(List<PlannedTopic> topics, {String courseName = ''}) {
    final prefix = courseName.isNotEmpty ? '$courseName: ' : '';
    if (topics.isEmpty) {
      return '$prefix${PlanText.focusLabel(isEmpty: true, weakRatio: 0)}';
    }
    final weakCount = topics.where((t) => t.reviewUrgency > 0.6).length;
    return '$prefix${PlanText.focusLabel(isEmpty: false, weakRatio: weakCount / topics.length)}';
  }

  /// Recomputes the stored summary totals from [dailyPlans] after a
  /// mutation that changes day targets (extend, redistribute, pace, rest
  /// day), keeping the invariant `summary.totalMinutes/totalQuestions ==
  /// fold over dailyPlans` that summary cards and pace calculation rely
  /// on. Topic counts, coverage, focus areas and the workload distribution
  /// describe the plan's content, which those mutations do not change,
  /// so they are preserved from [current].
  ///
  /// Static so [PlannerService]'s pace/rest-day mutations recompute the
  /// summary through the same helper instead of duplicating the invariant
  /// (#544).
  static PlanSummary summaryWithTotalsFrom(
    PlanSummary current,
    List<DailyPlan> dailyPlans,
  ) {
    return PlanSummary.fromDailyPlans(
      dailyPlans,
      newTopics: current.newTopics,
      reviewTopics: current.reviewTopics,
      estimatedCoverage: current.estimatedCoverage,
      focusAreas: current.focusAreas,
      workloadDistribution: current.workloadDistribution,
    );
  }

  PlanSummary _generateSummary(
    List<DailyPlan> dailyPlans,
    List<PlanRecommendation> recommendations, {
    int totalSyllabusTopics = 0,
    String courseName = '',
  }) {
    final uniqueTopics = <String>{};
    for (final plan in dailyPlans) {
      for (final topic in plan.priorityTopics) {
        uniqueTopics.add(topic.topicId);
      }
    }

    // New topics are the ones the student has not yet studied: unstudied
    // syllabus topics ('syllabus') and topics still below developing mastery
    // ('foundational'). Mastered 'stretch' topics are neither new nor review;
    // the remaining types need review/practice.
    final newTopics = recommendations
        .where((r) =>
            r.recommendationType == 'syllabus' ||
            r.recommendationType == 'foundational')
        .length;
    final reviewTopics = recommendations
        .where((r) =>
            r.recommendationType == 'review_urgent' ||
            r.recommendationType == 'weakness' ||
            r.recommendationType == 'practice')
        .length;

    final focusAreas = recommendations
        .take(3)
        .map((r) => r.topicId)
        .toList();

    return PlanSummary.fromDailyPlans(
      dailyPlans,
      newTopics: newTopics,
      reviewTopics: reviewTopics,
      estimatedCoverage: _calculateCoverage(uniqueTopics.length, totalSyllabusTopics),
      focusAreas: focusAreas,
    );
  }

  double _calculateCoverage(int uniqueTopics, int totalSyllabusTopics) {
    if (totalSyllabusTopics > 0) {
      return (uniqueTopics / totalSyllabusTopics).clamp(0.0, 1.0);
    }
    return uniqueTopics > 0 ? 1.0 : 0.0;
  }

  /// Returns the highest-priority topics from the student's stored plan.
  ///
  /// This is a read-only query (#2503): it derives the topics from the
  /// already-persisted plan instead of generating (and saving) a new one,
  /// which used to overwrite the stored plan as a side effect.
  Future<Result<List<PlannedTopic>>> getNextStudyTopics(
    String studentId, {
    int limit = 5,
  }) async {
    if (limit <= 0) {
      return Result.failure(
        'PersonalLearningPlanService.getNextStudyTopics: '
        'limit must be positive, got $limit',
      );
    }
    try {
      final initResult = await _planRepository.init();
      if (initResult.isFailure) {
        _logger.w(
          'Failed to initialize plan repository for next study topics',
          initResult.error,
        );
        return Result.failure(initResult.error);
      }
      final planResult = await _planRepository.loadPlan(studentId);
      if (planResult.isFailure) {
        _logger.w('Failed to load plan for next study topics', planResult.error);
        return Result.failure(planResult.error);
      }
      final plan = planResult.data;
      if (plan == null) return Result.success(const <PlannedTopic>[]);

      final uniqueTopics = <String, PlannedTopic>{};
      for (final day in plan.dailyPlans) {
        for (final topic in day.priorityTopics) {
          uniqueTopics.putIfAbsent(topic.topicId, () => topic);
        }
      }

      final sortedTopics = uniqueTopics.values.toList()
        ..sort((a, b) => b.priority.compareTo(a.priority));

      return Result.success(sortedTopics.take(limit).toList());
    } catch (e) {
      _logger.w('Failed to get next study topics', e);
      return Result.failure(
        'PersonalLearningPlanService.getNextStudyTopics: $e',
      );
    }
  }

  Future<Result<List<String>>> getAtRiskTopicIds(String studentId) async {
    final weakResult = await _masteryService.getWeakTopics(studentId);
    if (weakResult.isFailure) {
      return Result.failure(weakResult.error);
    }

    return Result.success(weakResult.data!.map((s) => s.topicId).toList());
  }

  Future<Result<List<String>>> getReadyToAdvanceTopicIds(String studentId) async {
    final statesResult = await _masteryService.getAllTopicMastery(studentId);
    if (statesResult.isFailure) {
      return Result.failure(statesResult.error);
    }

    final readyTopics = statesResult.data!
        .where((s) =>
            MasteryThresholds.isMastered(
              s.accuracy,
              threshold: config.masteryThreshold,
            ) &&
            s.currentStreak >= 3)
        .map((s) => s.topicId)
        .toList();

    return Result.success(readyTopics);
  }

  /// Active plan id for [studentId] (plan-context pointer, then the
  /// loaded plan), or null for the student-wide legacy read.
  /// Resolution failures are logged and fall through.
  Future<String?> _resolveActivePlanId(String studentId) async {
    try {
      await _planContextRepository.init();
      final activeResult =
          await _planContextRepository.getActivePlanId(studentId);
      final activeId = activeResult.data;
      if (activeResult.isSuccess &&
          activeId != null &&
          activeId.isNotEmpty) {
        return activeId;
      }
    } catch (e) {
      _logger.w('Failed to resolve active plan id from plan context', e);
    }
    try {
      final planResult = await _planRepository.loadPlan(studentId);
      final planId = planResult.data?.planId;
      if (planId != null && planId.isNotEmpty) return planId;
    } catch (e) {
      _logger.w('Failed to resolve active plan id from loaded plan', e);
    }
    return null;
  }

  Future<Result<double>> getCurrentAdherence(String studentId) async {
    try {
      await _adherenceRepository.init();
      final planId = await _resolveActivePlanId(studentId);
      final result = planId != null
          ? await _adherenceRepository.getAverageAdherenceForPlan(
              studentId, planId)
          : await _adherenceRepository.getAverageAdherence(studentId);
      if (result.isFailure) {
        _logger.w('Failed to get current adherence: ${result.error}');
        return Result.failure(result.error);
      }
      return Result.success(result.data ?? 0.0);
    } catch (e) {
      _logger.w('Failed to get current adherence', e);
      return Result.failure(e.toString());
    }
  }

  Future<Result<int>> getConsecutiveLowAdherenceDays(String studentId) async {
    try {
      await _adherenceRepository.init();
      final planId = await _resolveActivePlanId(studentId);
      final result = planId != null
          ? await _adherenceRepository.getConsecutiveLowAdherenceDaysForPlan(
              studentId, planId)
          : await _adherenceRepository.getConsecutiveLowAdherenceDays(studentId);
      if (result.isFailure) {
        _logger.w('Failed to get consecutive low adherence days: ${result.error}');
        return Result.failure(result.error);
      }
      return Result.success(result.data ?? 0);
    } catch (e) {
      _logger.w('Failed to get consecutive low adherence days', e);
      return Result.failure(e.toString());
    }
  }
}

/// Cached per-topic lookup result used during plan generation to avoid
/// repeated per-day-per-topic async round-trips.
class _TopicData {
  final double readinessScore;
  final String title;
  final double reviewUrgency;
  final String subjectId;
  const _TopicData({
    required this.readinessScore,
    required this.title,
    required this.reviewUrgency,
    required this.subjectId,
  });
}
