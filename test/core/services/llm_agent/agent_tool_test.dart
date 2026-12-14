import 'package:flutter_test/flutter_test.dart';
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

  group('AgentTool.stringArg', () {
    test('returns the string unchanged', () {
      expect(AgentTool.stringArg({'subjectId': 's1'}, 'subjectId'), 's1');
    });

    test('accepts a number for an id (LLM emits 42 for "42")', () {
      expect(AgentTool.stringArg({'subjectId': 42}, 'subjectId'), '42');
      expect(AgentTool.stringArg({'subjectId': 4.5}, 'subjectId'), '4.5');
    });

    test('returns null when absent or of an unexpected type', () {
      expect(AgentTool.stringArg({}, 'subjectId'), isNull);
      expect(AgentTool.stringArg({'subjectId': null}, 'subjectId'), isNull);
      expect(AgentTool.stringArg({'subjectId': true}, 'subjectId'), isNull);
      expect(AgentTool.stringArg({'subjectId': ['s1']}, 'subjectId'), isNull);
      expect(
        AgentTool.stringArg({'subjectId': {'a': 1}}, 'subjectId'),
        isNull,
      );
    });
  });

  group('AgentTool.boolArg', () {
    test('returns a bool unchanged', () {
      expect(AgentTool.boolArg({'enabled': true}, 'enabled'), isTrue);
      expect(AgentTool.boolArg({'enabled': false}, 'enabled'), isFalse);
    });

    test('accepts "true"/"false" strings (case-insensitive, trimmed)', () {
      expect(AgentTool.boolArg({'enabled': 'true'}, 'enabled'), isTrue);
      expect(AgentTool.boolArg({'enabled': ' False '}, 'enabled'), isFalse);
      expect(AgentTool.boolArg({'enabled': 'TRUE'}, 'enabled'), isTrue);
    });

    test('accepts 0/1 numbers', () {
      expect(AgentTool.boolArg({'enabled': 1}, 'enabled'), isTrue);
      expect(AgentTool.boolArg({'enabled': 0}, 'enabled'), isFalse);
    });

    test('returns null when absent or unparseable', () {
      expect(AgentTool.boolArg({}, 'enabled'), isNull);
      expect(AgentTool.boolArg({'enabled': null}, 'enabled'), isNull);
      expect(AgentTool.boolArg({'enabled': 'yes'}, 'enabled'), isNull);
      expect(AgentTool.boolArg({'enabled': ['true']}, 'enabled'), isNull);
    });
  });
}
