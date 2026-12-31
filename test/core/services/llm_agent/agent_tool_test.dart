import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/llm_agent/agent_tool.dart';
import 'package:studyking/core/services/llm_usage_meter.dart';
import 'package:studyking/core/services/prep_budget.dart';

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

  group('AgentTool.enumArg', () {
    const allowed = {'evenly', 'front_loaded'};

    test('returns a listed value, normalized', () {
      expect(AgentTool.enumArg({'s': ' Evenly '}, 's', allowed), 'evenly');
    });

    test('returns null for anything else, never a default (#1734)', () {
      expect(AgentTool.enumArg({'s': 'backwards'}, 's', allowed), isNull);
      expect(AgentTool.enumArg({'s': 3}, 's', allowed), isNull);
      expect(AgentTool.enumArg(const {}, 's', allowed), isNull);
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

    test('trims whitespace around a stringified numeric argument', () {
      expect(AgentTool.intArg({'days': ' 5 '}, 'days'), equals(5));
      expect(AgentTool.intArg({'days': ' 30.0 '}, 'days'), equals(30));
    });

    test('accepts an integral double (string or JSON number)', () {
      expect(AgentTool.intArg({'days': '30.0'}, 'days'), equals(30));
      expect(AgentTool.intArg({'days': 30.0}, 'days'), equals(30));
    });

    test('truncates a fractional numeric string like a JSON number', () {
      expect(AgentTool.intArg({'days': '30.7'}, 'days'), equals(30));
      expect(AgentTool.intArg({'days': 30.7}, 'days'), equals(30));
    });

    test('rejects non-finite values instead of throwing', () {
      expect(AgentTool.intArg({'days': double.nan}, 'days'), isNull);
      expect(AgentTool.intArg({'days': double.infinity}, 'days'), isNull);
      expect(AgentTool.intArg({'days': 'NaN'}, 'days'), isNull);
      expect(AgentTool.intArg({'days': 'Infinity'}, 'days'), isNull);
    });

    test('returns null when the argument is absent', () {
      expect(AgentTool.intArg({}, 'days'), isNull);
    });

    test('returns null when the argument is unparseable', () {
      expect(AgentTool.intArg({'days': 'abc'}, 'days'), isNull);
      expect(AgentTool.intArg({'days': ''}, 'days'), isNull);
    });

    test('returns null for non-finite numbers instead of throwing (#1926)', () {
      // An LLM can emit an absurd exponent (`1e999` decodes to infinity).
      expect(AgentTool.intArg({'days': double.infinity}, 'days'), isNull);
      expect(
          AgentTool.intArg({'days': double.negativeInfinity}, 'days'), isNull);
      expect(AgentTool.intArg({'days': double.nan}, 'days'), isNull);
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

  group('AgentTool.subjectIdArg', () {
    test('normalizes every spelling of one subject (#2041)', () {
      expect(AgentTool.subjectIdArg({'subjectId': ' Math '}), 'math');
      expect(AgentTool.subjectIdArg({'subjectId': 'math'}), 'math');
      expect(AgentTool.subjectIdArg({'subjectId': 42}), '42');
    });

    test('is empty when the id is absent or no scalar', () {
      expect(AgentTool.subjectIdArg({}), '');
      expect(AgentTool.subjectIdArg({'subjectId': '  '}), '');
      expect(AgentTool.subjectIdArg({'subjectId': ['math']}), '');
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

    test('accepts padded and integral-double strings before clamping', () {
      expect(bounded({'limit': ' 25 '}), equals(25));
      expect(bounded({'limit': '30.0'}), equals(30));
      expect(bounded({'limit': ' 100 '}), equals(50));
    });

    test('falls back for NaN instead of throwing', () {
      expect(bounded({'limit': double.nan}), equals(10));
      expect(bounded({'limit': 'NaN'}), equals(10));
    });
  });

  group('LlmNum', () {
    test('tryNum decodes every accepted spelling to a finite number', () {
      expect(LlmNum.tryNum(2), equals(2));
      expect(LlmNum.tryNum(1.5), equals(1.5));
      expect(LlmNum.tryNum('30'), equals(30));
      expect(LlmNum.tryNum(' 30.0 '), equals(30.0));
    });

    test('tryNum rejects absent, unparseable and non-finite values', () {
      expect(LlmNum.tryNum(null), isNull);
      expect(LlmNum.tryNum('abc'), isNull);
      expect(LlmNum.tryNum(''), isNull);
      expect(LlmNum.tryNum(double.nan), isNull);
      expect(LlmNum.tryNum(double.infinity), isNull);
      expect(LlmNum.tryNum('NaN'), isNull);
      expect(LlmNum.tryNum('Infinity'), isNull);
    });

    test('boundedInt clamps and falls back like boundedIntArg', () {
      int bounded(Object? value) => LlmNum.boundedInt(
            value,
            fallback: 10,
            min: 1,
            max: 50,
            field: 'limit',
          );
      expect(bounded(' 5 '), equals(5));
      expect(bounded('30.0'), equals(30));
      expect(bounded(1000), equals(50));
      expect(bounded(-3), equals(1));
      expect(bounded('abc'), equals(10));
      expect(bounded(null), equals(10));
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

    test('coerces a numeric value to its string form (master #398)', () {
      final (:value, :error) = AgentTool.optionalStringArg(
        {'subjectId': 7},
        'subjectId',
        tool: 'test_tool',
      );
      expect(value, equals('7'));
      expect(error, isNull);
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

  group('reservePrepBudget (#3442)', () {
    PrepBudgetService budgetWithCap(int cap) => PrepBudgetService(
          meter: LlmUsageMeter(),
          budget: PrepBudget(
            enabled: true,
            caps: {
              PrepCategory.pdfIngestion: cap,
              PrepCategory.lessonPrep: cap,
            },
          ),
        );

    test('direct invocation reserves through the budget exactly once', () {
      final budget = budgetWithCap(100000);

      final lease =
          reservePrepBudget(budget, PrepCategory.pdfIngestion, 5000);

      expect(lease, isNotNull);
      expect(budget.reservations.reservedFor('pdf_ingestion'), 5000);
      lease!.release();
      expect(budget.reservations.reservedFor('pdf_ingestion'), 0);
    });

    test('direct invocation returns null when the cap cannot fit it', () {
      final budget = budgetWithCap(4000);

      expect(reservePrepBudget(budget, PrepCategory.pdfIngestion, 5000), isNull);
      expect(budget.reservations.reservedFor('pdf_ingestion'), 0);
    });

    test('reuses the enclosing executor lease instead of reserving twice',
        () {
      final budget = budgetWithCap(100000);
      final enclosing = budget.tryReserve(PrepCategory.pdfIngestion, 5000)!;

      PrepReservation? inner;
      runZoned(
        () => inner =
            reservePrepBudget(budget, PrepCategory.pdfIngestion, 5000),
        zoneValues: {prepReservationKey: enclosing},
      );

      expect(inner, isNotNull);
      expect(
        budget.reservations.reservedFor('pdf_ingestion'),
        5000,
        reason: 'the executor lease must be the only reservation',
      );
      // The nested view cannot end the owner's reservation early.
      inner!.release();
      expect(
        budget.reservations.reservedFor('pdf_ingestion'),
        5000,
        reason: 'only the owner releases the lease',
      );
      enclosing.release();
      expect(budget.reservations.reservedFor('pdf_ingestion'), 0);
    });

    test('a lease for another category does not cover this invocation', () {
      final budget = budgetWithCap(100000);
      final other = budget.tryReserve(PrepCategory.lessonPrep, 5000)!;

      PrepReservation? inner;
      runZoned(
        () => inner =
            reservePrepBudget(budget, PrepCategory.pdfIngestion, 3000),
        zoneValues: {prepReservationKey: other},
      );

      expect(inner, isNotNull);
      expect(budget.reservations.reservedFor('pdf_ingestion'), 3000);
      expect(budget.reservations.reservedFor('lesson_prep'), 5000);
      inner!.release();
      other.release();
      expect(budget.reservations.reservedByTaskType, isEmpty);
    });
  });
}
