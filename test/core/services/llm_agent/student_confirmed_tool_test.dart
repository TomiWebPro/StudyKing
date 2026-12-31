import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/llm_agent/student_confirmed_tool.dart';

class _RecordingBox implements ProposalBox {
  final List<Map<String, dynamic>> payloads = [];
  final List<String?> ids = [];

  @override
  Future<Map<String, dynamic>> propose({
    required String tool,
    required String title,
    required Map<String, dynamic> payload,
    required Map<String, dynamic> proposal,
    String? sessionId,
    String? id,
    String note = '',
  }) async {
    payloads.add(payload);
    ids.add(id);
    return {'success': false, 'requiresConfirmation': true};
  }
}

class _Tool extends StudentConfirmedTool {
  _Tool({required super.proposals});

  int applied = 0;

  @override
  String get name => 'move_day';

  @override
  String get description => 'Moves a day. ${StudentConfirmedTool.proposalRule}';

  @override
  Map<String, dynamic> get parameters => const {'type': 'object'};

  @override
  Future<Map<String, dynamic>> execute(Map<String, dynamic> args) => propose(
        args,
        title: 'Day',
        boundTo: const {'expectedActivePlanId': 'plan-a'},
        id: 'move_1',
      );

  @override
  Future<Map<String, dynamic>> applyConfirmed(Map<String, dynamic> args) async {
    applied++;
    return {'success': true};
  }
}

void main() {
  test('a call of the model files the change and never applies it (#166)',
      () async {
    final box = _RecordingBox();
    final tool = _Tool(proposals: box);

    for (var i = 0; i < 3; i++) {
      final result = await tool.execute({'day': 2});
      expect(result['success'], isFalse);
    }

    expect(tool.applied, 0);
    expect(box.ids, ['move_1', 'move_1', 'move_1']);
    expect(box.payloads.first, {
      'tool': 'move_day',
      'args': {'day': 2},
      'expectedActivePlanId': 'plan-a',
    });
  });
}
