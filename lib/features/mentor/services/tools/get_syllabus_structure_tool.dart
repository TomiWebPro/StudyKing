import 'package:studyking/core/data/models/mastery_state_model.dart';
import 'package:studyking/core/data/repositories/topic_repository.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/mastery_graph_service.dart';
import 'package:studyking/core/services/student_id_service.dart';
import 'package:studyking/features/practice/data/repositories/topic_dependency_repository.dart';
import 'package:studyking/features/subjects/data/models/topic_dependency_model.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';

class GetSyllabusStructureTool extends AgentTool {
  final SubjectRepository _subjectRepo;
  final TopicRepository _topicRepo;
  final MasteryGraphService _masteryService;
  final TopicDependencyRepository _dependencyRepo;
  final StudentIdService _studentIdService;

  GetSyllabusStructureTool({
    required SubjectRepository subjectRepo,
    required TopicRepository topicRepo,
    required MasteryGraphService masteryService,
    required TopicDependencyRepository dependencyRepo,
    required StudentIdService studentIdService,
  })  : _subjectRepo = subjectRepo,
        _topicRepo = topicRepo,
        _masteryService = masteryService,
        _dependencyRepo = dependencyRepo,
        _studentIdService = studentIdService;

  @override
  String get name => 'get_syllabus_structure';

  @override
  String get description =>
      'Explore subject structure, topic trees, prerequisites, and progress. '
      'List all subjects, view a subject\'s topic hierarchy, or drill into '
      'a specific topic\'s prerequisites and downstream dependencies.';

  @override
  Map<String, dynamic> get parameters => {
        'type': 'object',
        'properties': {
          'subjectId': {
            'type': 'string',
            'description': 'Subject ID to explore. Omit to list all subjects.',
          },
          'topicId': {
            'type': 'string',
            'description':
                'Specific topic ID to get details for. Requires subjectId.',
          },
          'includePrerequisites': {
            'type': 'boolean',
            'default': true,
            'description': 'Whether to include prerequisite and downstream info.',
          },
          'includeProgress': {
            'type': 'boolean',
            'default': true,
            'description':
                'Whether to include mastery and progress data. '
                'Readiness (isReady/blockedBy) is always evaluated against '
                'completed topics when prerequisites are requested, even '
                'when includeProgress is false; progress fields themselves '
                'are still omitted in that case.',
          },
        },
        'required': [],
      };

  /// Readiness from which a topic counts as complete.
  static const double _completeReadiness = 0.8;

  /// The one definition of a completed topic in this tool (#2040): the
  /// progress of the list and of the tree, prerequisite readiness and the
  /// suggested next topic must never disagree about the same mastery row.
  static bool _isComplete(MasteryState? mastery) =>
      mastery != null && mastery.readinessScore >= _completeReadiness;

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    // Models often send "" for an argument they do not mean to set (#2140).
    String? optionalId(String key) {
      final value = AgentTool.stringArg(args, key)?.trim() ?? '';
      return value.isEmpty ? null : value;
    }

    final subjectId = optionalId('subjectId');
    final topicId = optionalId('topicId');
    final includePrerequisites =
        AgentTool.boolArg(args, 'includePrerequisites') ?? true;
    final includeProgress = AgentTool.boolArg(args, 'includeProgress') ?? true;
    // A failed/empty student id is an error, never a query id: mastery would
    // otherwise be read for a nonexistent student and reported as zero
    // progress. Mastery is read for progress display AND for prerequisite
    // readiness on a subject/topic path, so the id is required whenever
    // either will read it; a pure structure listing needs no id.
    var studentId = '';
    final needsMastery =
        includeProgress || (subjectId != null && includePrerequisites);
    if (needsMastery) {
      final (studentId: id, :error) = AgentTool.readStudentId(
        _studentIdService.getStudentId(),
        tool: name,
      );
      if (error != null) return error;
      studentId = id!;
    }

    if (subjectId == null) {
      return _listAllSubjects(
        studentId: studentId,
        includeProgress: includeProgress,
      );
    }

    if (topicId != null) {
      return _getTopicDetails(
        subjectId: subjectId,
        topicId: topicId,
        studentId: studentId,
        includePrerequisites: includePrerequisites,
        includeProgress: includeProgress,
      );
    }

    return _getSubjectTopicTree(
      subjectId: subjectId,
      studentId: studentId,
      includePrerequisites: includePrerequisites,
      includeProgress: includeProgress,
    );
  }

  Future<Map<String, dynamic>> _listAllSubjects({
    required String studentId,
    required bool includeProgress,
  }) async {
    final subjectsResult = await _subjectRepo.getAll();
    if (subjectsResult.isFailure) {
      return {
        'error': 'Failed to list subjects: '
            '${subjectsResult.error ?? 'Unknown error'}',
      };
    }
    final subjects = subjectsResult.data ?? [];

    // One mastery scan per call: getAllTopicMastery scans the whole Hive box
    // and filters by student, so it returns the same list for every subject.
    // Reading it inside the loop repeated an identical full scan per subject
    // (#2065).
    List<MasteryState> allMastery = const [];
    if (includeProgress && subjects.any((s) => s.topicIds.isNotEmpty)) {
      final masteryResult =
          await _masteryService.getAllTopicMastery(studentId);
      if (masteryResult.isFailure) {
        return {
          'error': 'Failed to load topic mastery: '
              '${masteryResult.error ?? 'Unknown error'}',
        };
      }
      allMastery = masteryResult.data ?? const [];
    }

    final subjectEntries = <Map<String, dynamic>>[];
    for (final subject in subjects) {
      final entry = <String, dynamic>{
        'id': subject.id,
        'name': subject.name,
        'topicCount': subject.topicIds.length,
      };

      if (includeProgress && subject.topicIds.isNotEmpty) {
        final subjectMastery = allMastery
            .where((m) => subject.topicIds.contains(m.topicId))
            .toList();
        final completedCount = subjectMastery.where(_isComplete).length;
        entry['completedTopics'] = completedCount;
        entry['overallProgress'] = completedCount / subject.topicIds.length;
      }

      subjectEntries.add(entry);
    }

    return {
      'subjectCount': subjectEntries.length,
      'subjects': subjectEntries,
    };
  }

  Future<Map<String, dynamic>> _getSubjectTopicTree({
    required String subjectId,
    required String studentId,
    required bool includePrerequisites,
    required bool includeProgress,
  }) async {
    final subjectResult = await _subjectRepo.get(subjectId);
    if (subjectResult.isFailure) {
      return {
        'error': 'Failed to load subject $subjectId: '
            '${subjectResult.error ?? 'Unknown error'}',
      };
    }
    final subject = subjectResult.data;
    if (subject == null) {
      return {'error': 'Subject not found: $subjectId'};
    }

    final topicsResult = await _topicRepo.getBySubject(subjectId);
    if (topicsResult.isFailure) {
      return {
        'error': 'Failed to load topics for subject $subjectId: '
            '${topicsResult.error ?? 'Unknown error'}',
      };
    }
    final topics = topicsResult.data ?? [];

    Map<String, MasteryState> masteryMap = {};
    // Readiness needs completed-topic data whenever prerequisites are
    // requested; gating this load on includeProgress alone would mark
    // every dependent topic blocked even when its prerequisites are
    // already mastered. Progress fields stay gated in _buildTopicEntry.
    if (includeProgress || includePrerequisites) {
      final masteryResult =
          await _masteryService.getAllTopicMastery(studentId);
      if (masteryResult.isFailure) {
        return {
          'error': 'Failed to load topic mastery: '
              '${masteryResult.error ?? 'Unknown error'}',
        };
      }
      final allMastery = masteryResult.data ?? [];
      masteryMap = {
        for (final m in allMastery) m.topicId: m,
      };
    }

    final dependencyMap = <String, TopicDependency>{};
    if (includePrerequisites) {
      final allDepsResult = await _dependencyRepo.getAllDependencies();
      if (allDepsResult.isFailure) {
        return {
          'error': 'Failed to load topic dependencies: '
              '${allDepsResult.error ?? 'Unknown error'}',
        };
      }
      final allDeps = allDepsResult.data ?? [];
      for (final dep in allDeps) {
        if (topics.any((t) => t.id == dep.topicId)) {
          dependencyMap[dep.topicId] = dep;
        }
      }
    }

    final topicEntries = <Map<String, dynamic>>[];
    for (final topic in topics) {
      final entry = _buildTopicEntry(
        topic: topic,
        dependency: dependencyMap[topic.id],
        mastery: masteryMap[topic.id],
        includePrerequisites: includePrerequisites,
        includeProgress: includeProgress,
        completedTopicIds: masteryMap.entries
            .where((e) => _isComplete(e.value))
            .map((e) => e.key)
            .toList(),
      );
      topicEntries.add(entry);
    }

    final completedCount =
        topics.where((t) => _isComplete(masteryMap[t.id])).length;

    final suggestedNext = _suggestNextTopic(
      topicEntries: topicEntries,
      dependencyMap: dependencyMap,
      masteryMap: masteryMap,
    );

    final learningOrder = _buildLearningOrder(topicEntries, dependencyMap);

    return {
      'subjectId': subject.id,
      'subjectName': subject.name,
      'topicCount': topics.length,
      // Left out rather than reported as 0 when progress was not asked for.
      if (includeProgress) ...{
        'completedTopics': completedCount,
        'overallProgress':
            topics.isNotEmpty ? completedCount / topics.length : 0.0,
      },
      'topics': topicEntries,
      'learningOrder': learningOrder,
      if (suggestedNext != null) 'suggestedNextTopic': suggestedNext['topicId'],
      if (suggestedNext != null) 'explanation': suggestedNext['explanation'],
    };
  }

  List<String> _buildLearningOrder(
    List<Map<String, dynamic>> topicEntries,
    Map<String, TopicDependency> dependencyMap,
  ) {
    final entryMap = {
      for (final entry in topicEntries) entry['id'] as String: entry,
    };
    final visited = <String>{};
    final sorted = <String>[];

    void visit(String topicId) {
      if (visited.contains(topicId)) return;
      visited.add(topicId);
      final dep = dependencyMap[topicId];
      if (dep != null) {
        for (final prereq in dep.prerequisites) {
          if (entryMap.containsKey(prereq)) visit(prereq);
        }
      }
      sorted.add(topicId);
    }

    for (final entry in topicEntries) {
      visit(entry['id'] as String);
    }

    return sorted;
  }

  Future<Map<String, dynamic>> _getTopicDetails({
    required String subjectId,
    required String topicId,
    required String studentId,
    required bool includePrerequisites,
    required bool includeProgress,
  }) async {
    final topicsResult = await _topicRepo.getBySubject(subjectId);
    if (topicsResult.isFailure) {
      return {
        'error': 'Failed to load topics for subject $subjectId: '
            '${topicsResult.error ?? 'Unknown error'}',
      };
    }
    final topics = topicsResult.data ?? [];
    final topic = topics.where((t) => t.id == topicId).firstOrNull;
    if (topic == null) {
      return {'error': 'Topic not found: $topicId in subject $subjectId'};
    }

    Result<MasteryState>? masteryResult;
    if (includeProgress) {
      masteryResult = await _masteryService.getTopicMastery(studentId, topicId);
      if (masteryResult.isFailure) {
        return {
          'error': 'Failed to load mastery for topic $topicId: '
              '${masteryResult.error ?? 'Unknown error'}',
        };
      }
    }

    TopicDependency? dependency;
    if (includePrerequisites) {
      final depResult =
          await _dependencyRepo.getTopicDependency(topicId);
      if (depResult.isFailure) {
        return {
          'error': 'Failed to load prerequisites for topic $topicId: '
              '${depResult.error ?? 'Unknown error'}',
        };
      }
      dependency = depResult.data;
    }

    final completedTopicIds = <String>[];
    // Same readiness-load rule as _getSubjectTopicTree: prerequisite
    // readiness must be evaluated even when progress display is off.
    if (includeProgress || includePrerequisites) {
      final allMasteryResult =
          await _masteryService.getAllTopicMastery(studentId);
      if (allMasteryResult.isFailure) {
        return {
          'error': 'Failed to load topic mastery: '
              '${allMasteryResult.error ?? 'Unknown error'}',
        };
      }
      final allMastery = allMasteryResult.data ?? [];
      completedTopicIds.addAll(
        allMastery
            .where(_isComplete)
            .map((m) => m.topicId),
      );
    }

    final entry = _buildTopicEntry(
      topic: topic,
      dependency: dependency,
      mastery: masteryResult?.data,
      includePrerequisites: includePrerequisites,
      includeProgress: includeProgress,
      completedTopicIds: completedTopicIds,
    );

    entry['subjectId'] = subjectId;
    return entry;
  }

  Map<String, dynamic> _buildTopicEntry({
    required dynamic topic,
    TopicDependency? dependency,
    MasteryState? mastery,
    required bool includePrerequisites,
    required bool includeProgress,
    required List<String> completedTopicIds,
  }) {
    final entry = <String, dynamic>{
      'id': topic.id,
      'name': topic.title,
      'description': topic.description,
    };

    if (includePrerequisites) {
      if (dependency != null) {
        entry['prerequisites'] = dependency.prerequisites;
        entry['downstreamTopics'] = dependency.downstreamTopics;
        entry['estimatedMinutes'] = dependency.estimatedMinutes;
        final isReady = dependency.isReady(completedTopicIds, null);
        entry['isReady'] = isReady;
        if (!isReady && dependency.prerequisites.isNotEmpty) {
          entry['blockedBy'] = dependency.prerequisites
              .where((p) => !completedTopicIds.contains(p))
              .toList();
        }
      } else {
        // No dependency record means no prerequisites: the topic is ready.
        entry['isReady'] = true;
      }
    }

    if (includeProgress && mastery != null) {
      entry['mastery'] = mastery.masteryLevel.name;
      entry['accuracy'] = mastery.accuracy;
      entry['readinessScore'] = mastery.readinessScore;
      entry['totalAttempts'] = mastery.totalAttempts;
    }

    return entry;
  }

  Map<String, String>? _suggestNextTopic({
    required List<Map<String, dynamic>> topicEntries,
    required Map<String, TopicDependency> dependencyMap,
    required Map<String, MasteryState> masteryMap,
  }) {
    final hasAnyPrerequisites =
        dependencyMap.values.any((d) => d.prerequisites.isNotEmpty);

    for (final entry in topicEntries) {
      final topicId = entry['id'] as String;
      final mastery = masteryMap[topicId];

      if (_isComplete(mastery)) {
        continue;
      }

      if (hasAnyPrerequisites) {
        // A missing isReady (no dependency record) means no prerequisites.
        if ((entry['isReady'] as bool?) ?? true) {
          final explanation =
              'Ready to study — all prerequisites for $topicId are complete.';
          return {'topicId': topicId, 'explanation': explanation};
        }
      } else {
        final explanation = 'Suggested next topic in the syllabus.';
        return {'topicId': topicId, 'explanation': explanation};
      }
    }
    return null;
  }
}
