import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/features/planner/services/pending_proposal_box.dart';
import 'package:studyking/core/services/llm_agent/student_confirmed_tool.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/features/planner/data/models/pending_action_model.dart';
import 'package:studyking/features/planner/services/action_executor.dart';

import '../../mentor/services/tools/test_helpers.dart';

/// A tool that records what it applied and answers with [result].
class _RecordingTool extends StudentConfirmedTool {
  _RecordingTool({required super.proposals, this.result = const {'success': true}});

  Map<String, dynamic> result;
  final List<Map<String, dynamic>> applied = [];

  @override
  String get name => 'recording';

  @override
  String get description => 'records';

  @override
  Map<String, dynamic> get parameters => const {'type': 'object'};

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) =>
      propose(args, title: 'Title', boundTo: const {'boundTo': 'plan-a'});

  @override
  Future<Map<String, dynamic>> applyConfirmed(Map<String, dynamic> args) async {
    applied.add(args);
    return result;
  }
}

void main() {
  late FakePendingActionRepository repository;
  late PendingProposalBox box;

  setUp(() {
    repository = FakePendingActionRepository();
    box = fakeProposals(repository: repository);
  });

  Future<Map<String, dynamic>> propose({
    Map<String, dynamic> payload = const {'days': 5},
    String? sessionId,
    String? id,
    PendingProposalBox? into,
  }) =>
      (into ?? box).propose(
        tool: 'recording',
        title: 'Title',
        payload: payload,
        proposal: payload,
        sessionId: sessionId,
        id: id,
        note: 'Mind the lessons.',
      );

  group('PendingProposalBox', () {
    test('files a pending action of the student and says nothing changed',
        () async {
      final result = await propose();

      expect(result['success'], isFalse);
      expect(result['requiresConfirmation'], isTrue);
      expect(result['proposal'], {'days': 5});
      expect(result['message'], contains('Mind the lessons.'));
      expect(result['message'], contains('Pending Actions'));
      final action = repository.actions.values.single;
      expect(action.id, result['pendingActionId']);
      expect(action.studentId, 'student-1');
      expect(action.status, 'pending');
      expect(action.actionType, 'toolChange');
      expect(action.topicTitle, 'Title');
      expect(action.payload, {'days': 5});
    });

    test('reuses the identical open proposal, not an answered one', () async {
      final first = await propose();
      final again = await propose();
      expect(again['pendingActionId'], first['pendingActionId']);

      final other = await propose(payload: const {'days': 6});
      expect(other['pendingActionId'], isNot(first['pendingActionId']));

      await repository.markRejected(first['pendingActionId'] as String);
      final later = await propose();
      expect(later['pendingActionId'], isNot(first['pendingActionId']));
    });

    test('the same change of another lesson is another proposal', () async {
      final first = await propose(sessionId: 'lesson-1');
      final other = await propose(sessionId: 'lesson-2');

      expect(other['pendingActionId'], isNot(first['pendingActionId']));
    });

    test('a newer proposal under a fixed id replaces the open one', () async {
      await propose(id: 'move_1');
      final newer = await propose(id: 'move_1', payload: const {'days': 9});

      expect(newer['pendingActionId'], 'move_1');
      expect(repository.actions.values.single.payload, {'days': 9});
    });

    for (final status in ['executing', 'executed-unconfirmed']) {
      test('a fixed id never overwrites an action that is $status', () async {
        await propose(id: 'move_1');
        repository.actions['move_1'] =
            repository.actions['move_1']!.copyWith(status: status);

        final newer = await propose(id: 'move_1', payload: const {'days': 9});

        expect(newer['requiresConfirmation'], isNull);
        expect(newer['error'], contains(status));
        expect(repository.actions['move_1']!.status, status);
        expect(repository.actions['move_1']!.payload, {'days': 5});
      });
    }

    test('a proposal that cannot be stored is not claimed as one', () async {
      Future<void> expectRefused(PendingProposalBox into) async {
        final result = await propose(into: into);
        expect(result['success'], isFalse);
        expect(result['requiresConfirmation'], isNull);
        expect(result['error'], contains('nothing was changed'));
      }

      await expectRefused(fakeProposals(
        repository: FakePendingActionRepository()..failOnInit = true,
      ));
      await expectRefused(fakeProposals(
        repository: FakePendingActionRepository()..failOnGetPending = true,
      ));
      await expectRefused(fakeProposals(
        repository: FakePendingActionRepository()..failOnCreate = true,
      ));
      await expectRefused(fakeProposals(repository: repository, studentId: ''));
      expect(repository.actions, isEmpty);
    });
  });

  group('PendingProposalBox with a StudentConfirmedTool', () {
    test('files its name and arguments, bound to what they were made for',
        () async {
      final tool = _RecordingTool(proposals: box);

      await tool.execute({'days': 5});

      expect(repository.actions.values.single.payload, {
        'tool': 'recording',
        'args': {'days': 5},
        'boundTo': 'plan-a',
      });
      expect(tool.applied, isEmpty);
    });

    PendingActionModel action(Map<String, dynamic> payload) =>
        PendingActionModel(
          id: 'a1',
          studentId: 'student-1',
          actionType: PendingActionType.toolChange.name,
          topicTitle: '',
          payload: payload,
        );

    test('applyAccepted runs the named tool with the stored arguments',
        () async {
      final tool = _RecordingTool(proposals: box);

      final outcome = await PendingProposalBox.applyAccepted(
        <AgentTool>[tool],
        action({
          'tool': 'recording',
          'args': {'days': 5},
        }),
      );

      expect(outcome.data, ActionExecutionOutcome.executed);
      expect(tool.applied, [
        {'days': 5},
      ]);
    });

    test('applyAccepted parks a change it cannot vouch for', () async {
      for (final flag in ['partialSuccess', 'unverified']) {
        final outcome = await PendingProposalBox.applyAccepted(
          <AgentTool>[
            _RecordingTool(
              proposals: box,
              result: {'success': false, flag: true, 'message': 'half done'},
            ),
          ],
          action({'tool': 'recording', 'args': <String, dynamic>{}}),
        );

        expect(outcome.data, ActionExecutionOutcome.executedUnconfirmed,
            reason: '$flag must not be offered for another run');
      }
    });

    test('applyAccepted fails with the message for the student only', () async {
      final outcome = await PendingProposalBox.applyAccepted(
        <AgentTool>[
          _RecordingTool(
            proposals: box,
            result: {
              'success': false,
              'error': 'HiveError: box closed',
              'message': 'Could not save.',
            },
          ),
        ],
        action({'tool': 'recording', 'args': <String, dynamic>{}}),
      );

      expect(outcome.isFailure, isTrue);
      expect(outcome.error, 'Could not save.');
    });

    test('applyAccepted refuses an unknown tool or a damaged payload',
        () async {
      final tool = _RecordingTool(proposals: box);
      for (final payload in <Map<String, dynamic>>[
        {'tool': 'removed_tool', 'args': <String, dynamic>{}},
        {'tool': 'recording'},
        {'args': <String, dynamic>{}},
      ]) {
        final outcome = await PendingProposalBox.applyAccepted(
          <AgentTool>[tool],
          action(payload),
        );
        expect(outcome.isFailure, isTrue, reason: '$payload');
      }
      expect(tool.applied, isEmpty);
    });
  });
}
