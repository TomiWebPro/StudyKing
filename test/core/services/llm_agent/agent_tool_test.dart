import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';

class _TestTool extends AgentTool {
  @override
  String get name => 'test_tool';

  @override
  String get description => 'A test tool';

  @override
  Map<String, dynamic> get parameters => {'param1': {'type': 'string'}};

  @override
  Future<dynamic> execute(Map<String, dynamic> args) async {
    return 'executed ${args['param1']}';
  }
}

void main() {
  group('ToolRegistry', () {
    test('registers and retrieves a tool', () {
      final registry = ToolRegistry();
      registry.register(_TestTool());
      final tool = registry.get('test_tool');
      expect(tool, isNotNull);
      expect(tool!.name, 'test_tool');
    });

    test('returns null for unregistered tool', () {
      final registry = ToolRegistry();
      expect(registry.get('nonexistent'), isNull);
    });

    test('toolDescriptions returns correct format', () {
      final registry = ToolRegistry();
      registry.register(_TestTool());
      final descriptions = registry.toolDescriptions;
      expect(descriptions.length, 1);
      expect(descriptions[0]['name'], 'test_tool');
      expect(descriptions[0]['description'], 'A test tool');
      expect(descriptions[0]['parameters'], {'param1': {'type': 'string'}});
    });

    test('toolNames contains registered tool names', () {
      final registry = ToolRegistry();
      registry.register(_TestTool());
      expect(registry.toolNames, contains('test_tool'));
    });

    test('overwrites tool when re-registering same name', () {
      final registry = ToolRegistry();
      registry.register(_TestTool());
      registry.register(_TestTool());
      expect(registry.toolNames.length, 1);
    });
  });

  group('AgentTool.intArg', () {
    test('parses a num argument to int', () {
      expect(AgentTool.intArg({'days': 30}, 'days'), equals(30));
      expect(AgentTool.intArg({'days': 30.7}, 'days'), equals(30));
    });

    test('parses a stringified numeric argument (LLM emits "30")', () {
      expect(AgentTool.intArg({'days': '30'}, 'days'), equals(30));
    });

    test('returns null for a non-integer numeric string', () {
      expect(AgentTool.intArg({'days': '30.7'}, 'days'), isNull);
    });

    test('returns null when the argument is absent', () {
      expect(AgentTool.intArg({}, 'days'), isNull);
    });

    test('returns null when the argument is unparseable', () {
      expect(AgentTool.intArg({'days': 'abc'}, 'days'), isNull);
      expect(AgentTool.intArg({'days': ''}, 'days'), isNull);
    });
  });

  group('AgentTool.boundedIntArg', () {
    int bounded(Map<String, dynamic> args) => AgentTool.boundedIntArg(
          args,
          'limit',
          fallback: 10,
          min: 1,
          max: 50,
        );

    test('clamps negative and zero values to min without throwing', () {
      expect(bounded({'limit': -5}), equals(1));
      expect(bounded({'limit': 0}), equals(1));
    });

    test('clamps oversized values to max', () {
      expect(bounded({'limit': 1000000}), equals(50));
    });

    test('returns fallback when absent or unparseable', () {
      expect(bounded({}), equals(10));
      expect(bounded({'limit': 'not-a-number'}), equals(10));
    });

    test('passes in-range values through unchanged', () {
      expect(bounded({'limit': 25}), equals(25));
      expect(bounded({'limit': '7'}), equals(7));
    });
  });

  group('AgentTool.optionalStringArg', () {
    test('returns the normalized string for a padded value', () {
      final (:value, :error) = AgentTool.optionalStringArg(
        {'subjectId': '  Math  '},
        'subjectId',
        tool: 'test_tool',
      );
      expect(value, equals('math'));
      expect(error, isNull);
    });

    test('returns null without an error when the argument is absent', () {
      final (:value, :error) = AgentTool.optionalStringArg(
        {},
        'subjectId',
        tool: 'test_tool',
      );
      expect(value, isNull);
      expect(error, isNull);
    });

    test('treats an empty or whitespace-only string as absent', () {
      for (final raw in ['', '   ']) {
        final (:value, :error) = AgentTool.optionalStringArg(
          {'subjectId': raw},
          'subjectId',
          tool: 'test_tool',
        );
        expect(value, isNull, reason: 'raw="$raw"');
        expect(error, isNull, reason: 'raw="$raw"');
      }
    });

    test('rejects a numeric value with a structured tool error', () {
      final (:value, :error) = AgentTool.optionalStringArg(
        {'subjectId': 7},
        'subjectId',
        tool: 'test_tool',
      );
      expect(value, isNull);
      expect(error, isNotNull);
      expect(error!['success'], isFalse);
      expect(error['error'], contains('expected a string'));
    });

    test('rejects a bool value with a structured tool error', () {
      final (:value, :error) = AgentTool.optionalStringArg(
        {'subjectId': true},
        'subjectId',
        tool: 'test_tool',
      );
      expect(value, isNull);
      expect(error, isNotNull);
      expect(error!['success'], isFalse);
    });
  });

  group('AgentTool.readResult', () {
    test('returns the value of a successful Result', () {
      final (:value, :error) = AgentTool.readResult(
        Result.success([1, 2, 3]),
        tool: 'test_tool',
        context: 'loading numbers',
      );
      expect(value, equals([1, 2, 3]));
      expect(error, isNull);
    });

    test('returns a structured tool error for a failed Result', () {
      final (:value, :error) = AgentTool.readResult(
        Result<int>.failure('box is closed'),
        tool: 'test_tool',
        context: 'loading numbers',
      );
      expect(value, isNull);
      expect(error, isNotNull);
      expect(error!['success'], isFalse);
      expect(error['error'], contains('loading numbers failed'));
      expect(error['error'], contains('box is closed'));
    });

    test('never masks an unknown failure reason', () {
      final (:value, :error) = AgentTool.readResult(
        Result<int>.failure(null),
        tool: 'test_tool',
        context: 'loading numbers',
      );
      expect(value, isNull);
      expect(error!['error'], contains('unknown error'));
    });
  });

  group('AgentTool.readStudentId', () {
    test('returns a non-empty student id', () {
      final (:studentId, :error) = AgentTool.readStudentId(
        Result.success('student-1'),
        tool: 'test_tool',
      );
      expect(studentId, equals('student-1'));
      expect(error, isNull);
    });

    test('returns a tool error when the id read fails', () {
      final (:studentId, :error) = AgentTool.readStudentId(
        Result<String>.failure('id box unreadable'),
        tool: 'test_tool',
      );
      expect(studentId, isNull);
      expect(error!['success'], isFalse);
      expect(error['error'], contains('id box unreadable'));
    });

    test('returns a tool error for an empty or whitespace-only id', () {
      for (final id in ['', '   ']) {
        final (:studentId, :error) = AgentTool.readStudentId(
          Result.success(id),
          tool: 'test_tool',
        );
        expect(studentId, isNull, reason: 'id="$id"');
        expect(error!['success'], isFalse, reason: 'id="$id"');
        expect(error['error'], contains('empty'), reason: 'id="$id"');
      }
    });
  });
}
