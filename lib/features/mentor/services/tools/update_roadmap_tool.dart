import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_agent/student_confirmed_tool.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/features/planner/data/models/roadmap_model.dart';
import 'package:studyking/features/planner/services/planner_service.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Agent tool that updates an existing learning roadmap or one of its
/// milestones.
///
/// Vision contract (`agent_must_read.md` §Mentor):
/// > "This mode should NOT silently alter schedules or commitments without
/// > explicit user confirmation when important changes are involved."
///
/// Changing a roadmap's goal/duration or toggling a milestone rewrites the
/// student's learning commitments, so the tool only proposes the change; see
/// [StudentConfirmedTool].
class UpdateRoadmapTool extends StudentConfirmedTool {
  static final Logger _logger = const Logger('UpdateRoadmapTool');

  static const int minDays = 1;
  static const int maxDays = 3650;

  final PlannerService _plannerService;
  final String _localeName;

  UpdateRoadmapTool({
    required super.proposals,
    required PlannerService plannerService,
    required String localeName,
  }) : _plannerService = plannerService,
       _localeName = localeName;

  @override
  String get name => 'update_roadmap';

  @override
  String get description =>
      'Update an existing learning roadmap: change its goal text and/or '
      'duration in days, or mark one milestone completed/incomplete. '
      'Call this only when the student explicitly asks to change a roadmap. '
      'Do NOT call it for mere mentions of a roadmap, questions about it, '
      'negations, or hypotheticals. '
      '${StudentConfirmedTool.proposalRule}';

  @override
  Map<String, dynamic> get parameters => {
    'type': 'object',
    'properties': {
      'roadmapId': {
        'type': 'string',
        'description':
            'Roadmap to update. Use an id from the mentor context '
            '(active roadmaps) or from loadRoadmaps.',
      },
      'goal': {
        'type': 'string',
        'description': 'New goal text (optional; requires days when provided).',
      },
      'days': {
        'type': 'integer',
        'minimum': minDays,
        'maximum': maxDays,
        'description':
            'New duration in days from today (optional; requires goal '
            'when provided).',
      },
      'subjectId': {
        'type': 'string',
        'description':
            'Optional subject id to (re)scope the roadmap to a syllabus '
            'subject.',
      },
      'milestoneId': {
        'type': 'string',
        'description':
            'Milestone to mark complete/incomplete (optional; requires '
            'milestoneCompleted).',
      },
      'milestoneCompleted': {
        'type': 'boolean',
        'description':
            'For milestoneId: true marks it completed, false reopens it.',
      },
    },
    'required': ['roadmapId'],
  };

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) async {
    final l10n = lookupAppLocalizations(Locale(_localeName));
    final roadmapId = args['roadmapId']?.toString().trim() ?? '';
    if (roadmapId.isEmpty) {
      return {
        'success': false,
        'message': l10n.toolUpdateRoadmapMissingParam('roadmapId'),
      };
    }

    final validationFailure = _validateRequest(args, l10n);
    if (validationFailure != null) return validationFailure;

    // Resolve the roadmap before proposing or applying anything: a proposal
    // for a roadmap that does not exist could never be applied.
    final roadmapResult = await _loadRoadmap(roadmapId);
    if (roadmapResult.failure != null) return roadmapResult.failure!;
    final roadmap = roadmapResult.roadmap!;

    final goal = args['goal']?.toString().trim() ?? '';
    final subjectId = args['subjectId']?.toString().trim() ?? '';
    final milestoneId = args['milestoneId']?.toString().trim() ?? '';
    final milestone =
        roadmap.milestones.where((m) => m.id == milestoneId).firstOrNull;
    if (milestoneId.isNotEmpty && milestone == null) {
      _logger.w(
        'update_roadmap found no milestone "$milestoneId" in "$roadmapId"',
      );
      return {
        'success': false,
        'message': l10n.toolUpdateRoadmapNoMilestone,
        'error': l10n.toolUpdateRoadmapNoMilestone,
        'roadmapId': roadmapId,
        'milestoneId': milestoneId,
      };
    }

    return propose(
      {
        'roadmapId': roadmap.id,
        if (goal.isNotEmpty) ...{
          'goal': goal,
          'days': AgentTool.intArg(args, 'days'),
          if (subjectId.isNotEmpty) 'subjectId': subjectId,
        },
        if (milestone != null) ...{
          'milestoneId': milestone.id,
          'milestoneTitle': milestone.title,
          'milestoneCompleted': args['milestoneCompleted'],
        },
      },
      title: roadmap.goal,
    );
  }

  @override
  Future<Map<String, dynamic>> applyConfirmed(Map<String, dynamic> args) async {
    final l10n = lookupAppLocalizations(Locale(_localeName));
    final roadmapId = args['roadmapId'] as String;
    // The roadmap may have been deleted since the proposal was made.
    final roadmapResult = await _loadRoadmap(roadmapId);
    if (roadmapResult.failure != null) return roadmapResult.failure!;
    final roadmap = roadmapResult.roadmap!;

    try {
      final goal = args['goal']?.toString().trim() ?? '';
      final days = AgentTool.intArg(args, 'days');
      final milestoneId = args['milestoneId']?.toString().trim() ?? '';
      final milestoneCompleted = args['milestoneCompleted'] as bool?;

      RoadmapModel? updated;
      var milestoneChanged = false;

      if (goal.isNotEmpty && days != null) {
        final subjectId = args['subjectId']?.toString().trim();
        final result = await _plannerService.updateRoadmap(
          roadmapId: roadmapId,
          goal: goal,
          days: days,
          l10n: l10n,
          subjectId: (subjectId == null || subjectId.isEmpty)
              ? roadmap.subjectId
              : subjectId,
        );
        updated = result.data;
        if (!result.isSuccess || updated == null) {
          _logger.w(
            'update_roadmap failed to update roadmap "$roadmapId": '
            '${result.error ?? 'roadmap not found'}',
          );
          return {
            'success': false,
            'message': l10n.toolUpdateRoadmapError,
            'error': result.error ?? l10n.toolUpdateRoadmapNoRoadmap,
            'roadmapId': roadmapId,
          };
        }
      }

      if (milestoneId.isNotEmpty && milestoneCompleted != null) {
        final result = await _plannerService.toggleMilestoneCompletion(
          roadmapId: roadmapId,
          milestoneId: milestoneId,
          isCompleted: milestoneCompleted,
        );
        if (!result.isSuccess || result.data == null) {
          _logger.w(
            'update_roadmap failed to toggle milestone "$milestoneId" of '
            '"$roadmapId": ${result.error ?? 'roadmap or milestone not found'}',
          );
          return {
            'success': false,
            'message': l10n.toolUpdateRoadmapError,
            'error': result.error ?? l10n.toolUpdateRoadmapNoMilestone,
            // The goal half is already saved: do not offer it again.
            if (updated != null) 'partialSuccess': true,
            'roadmapId': roadmapId,
            'milestoneId': milestoneId,
          };
        }
        updated = result.data;
        milestoneChanged = true;
      }

      final applied = updated ?? roadmap;
      return {
        'success': true,
        'roadmapId': applied.id,
        'goal': applied.goal,
        'targetCompletionDate': applied.targetCompletionDate?.toIso8601String(),
        'milestones': applied.milestones
            .map(
              (m) => {
                'id': m.id,
                'title': m.title,
                'isCompleted': m.isCompleted,
              },
            )
            .toList(),
        'milestoneChanged': milestoneChanged,
        'message': l10n.toolUpdateRoadmapUpdated(applied.goal),
      };
    } catch (e) {
      _logger.w('update_roadmap_tool failed', e);
      return {'success': false, 'message': l10n.toolUpdateRoadmapError};
    }
  }

  /// Rejects malformed requests before the student is asked to confirm a change
  /// the tool could never apply.
  Map<String, dynamic>? _validateRequest(
    Map<String, dynamic> args,
    AppLocalizations l10n,
  ) {
    final goal = args['goal']?.toString().trim() ?? '';
    final days = AgentTool.intArg(args, 'days');
    final milestoneId = args['milestoneId']?.toString().trim() ?? '';
    final milestoneCompleted = args['milestoneCompleted'];

    final hasGoalChange = goal.isNotEmpty || days != null;
    final hasMilestoneChange =
        milestoneId.isNotEmpty || milestoneCompleted != null;

    if (!hasGoalChange && !hasMilestoneChange) {
      return {
        'success': false,
        'message': l10n.toolUpdateRoadmapNothingToChange,
      };
    }
    if (hasGoalChange) {
      if (goal.isEmpty) {
        return {
          'success': false,
          'message': l10n.toolUpdateRoadmapMissingParam('goal'),
        };
      }
      if (days == null || days <= 0) {
        return {
          'success': false,
          'message': l10n.toolUpdateRoadmapMissingParam('days'),
        };
      }
      if (days < minDays || days > maxDays) {
        final message =
            'days must be between $minDays and $maxDays (got $days).';
        _logger.w('update_roadmap rejected $message');
        return {'success': false, 'message': message, 'error': message};
      }
    }
    if (hasMilestoneChange) {
      if (milestoneId.isEmpty) {
        return {
          'success': false,
          'message': l10n.toolUpdateRoadmapMissingParam('milestoneId'),
        };
      }
      if (milestoneCompleted is! bool) {
        return {
          'success': false,
          'message': l10n.toolUpdateRoadmapMissingParam('milestoneCompleted'),
        };
      }
    }
    return null;
  }

  /// Loads the roadmap by id, returning a failure map (nothing changed) when
  /// it cannot be read or does not exist.
  Future<({Map<String, dynamic>? failure, RoadmapModel? roadmap})> _loadRoadmap(
    String roadmapId,
  ) async {
    final l10n = lookupAppLocalizations(Locale(_localeName));
    final result = await _plannerService.loadRoadmaps();
    if (result.isFailure) {
      _logger.w('update_roadmap could not load roadmaps: ${result.error}');
      return (
        failure: {
          'success': false,
          'message': l10n.toolUpdateRoadmapError,
          'error': result.error ?? l10n.toolUpdateRoadmapError,
          'roadmapId': roadmapId,
        },
        roadmap: null,
      );
    }
    final roadmaps = result.data;
    final roadmap = roadmaps?.where((r) => r.id == roadmapId).firstOrNull;
    if (roadmap == null) {
      _logger.w('update_roadmap found no roadmap "$roadmapId"');
      return (
        failure: {
          'success': false,
          'message': l10n.toolUpdateRoadmapNoRoadmap,
          'error': l10n.toolUpdateRoadmapNoRoadmap,
          'roadmapId': roadmapId,
          'availableRoadmapIds': roadmaps == null
              ? <String>[]
              : roadmaps.map((r) => r.id).toList(),
        },
        roadmap: null,
      );
    }
    return (failure: null, roadmap: roadmap);
  }
}
