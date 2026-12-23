import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/services/llm_agent/tool_call_stream_parser.dart';

/// One row of the table-driven parser tests: chunking in, expected
/// text/call out. Sibling failure modes of the text protocol (split
/// markers, quoted markers, broken JSON, ...) differ only in these fields,
/// so every row runs through the exact same parser.
class _ParserCase {
  final String name;
  final List<String> chunks;
  final String expectedText;
  final String? expectedTool;
  final String? expectedArguments;
  final bool expectedMarker;
  final bool allowInlineJson;

  const _ParserCase(
    this.name, {
    required this.chunks,
    this.expectedText = '',
    this.expectedTool,
    this.expectedArguments,
    this.expectedMarker = false,
    this.allowInlineJson = false,
  });
}

void main() {
  test('markers are recognised whatever their capitals (#3959)', () {
    for (final reply in [
      'tool_call: get_plan\narguments: {"a": 1}',
      'Tool_Call: get_plan\nArguments: {"a": 1}',
    ]) {
      final parser = ToolCallStreamParser();
      // Fed a character at a time, as a slow stream would.
      for (var i = 0; i < reply.length; i++) {
        parser.add(reply[i]);
      }
      parser.finish();

      expect(parser.calls.single.toolName, 'get_plan', reason: reply);
    }
  });

  group('ToolCallStreamParser', () {
    const cases = <_ParserCase>[
      // ---- ordinary text ----
      _ParserCase(
        'plain text is emitted as-is',
        chunks: ['hello ', 'world'],
        expectedText: 'hello world',
      ),
      _ParserCase(
        'a word that starts like a marker mid-line is ordinary text',
        chunks: ['I used a TOOL', ' today'],
        expectedText: 'I used a TOOL today',
      ),
      _ParserCase(
        'TOOL_CALLS: is not a marker',
        chunks: ['TOOL_CALLS: t'],
        expectedText: 'TOOL_CALLS: t',
      ),
      _ParserCase(
        'mid-line TOOL_CALL is not a marker',
        chunks: ['You write TOOL_CALL: t\nARGUMENTS: {} to search'],
        expectedText: 'You write TOOL_CALL: t\nARGUMENTS: {} to search',
      ),
      _ParserCase(
        'four-space indented TOOL_CALL is not a marker',
        chunks: ['    TOOL_CALL: t\nARGUMENTS: {}'],
        expectedText: '    TOOL_CALL: t\nARGUMENTS: {}',
      ),

      // ---- marker split across chunks ----
      _ParserCase(
        'marker split mid-token executes once complete',
        chunks: ['TOOL', '_CALL: t\nARGUMENTS: {"a": 1}'],
        expectedTool: 't',
        expectedArguments: '{"a": 1}',
        expectedMarker: true,
      ),
      _ParserCase(
        'complete marker held until the tool name arrives',
        chunks: ['TOOL_CALL:', ' t\nARGUMENTS: {}'],
        expectedTool: 't',
        expectedArguments: '{}',
        expectedMarker: true,
      ),
      _ParserCase(
        'three-space indented marker executes',
        chunks: ['   TOOL_CALL: t\nARGUMENTS: {}'],
        expectedTool: 't',
        expectedArguments: '{}',
        expectedMarker: true,
      ),
      _ParserCase(
        'marker with spaces before the name executes',
        chunks: ['TOOL_CALL:    t\nARGUMENTS: {}'],
        expectedTool: 't',
        expectedArguments: '{}',
        expectedMarker: true,
      ),
      _ParserCase(
        'indented ARGUMENTS label is accepted',
        chunks: ['TOOL_CALL: t\n  ARGUMENTS: {"a": 1}'],
        expectedTool: 't',
        expectedArguments: '{"a": 1}',
        expectedMarker: true,
      ),
      _ParserCase(
        'text before a split marker is emitted exactly once',
        chunks: ['Let me check.\nTO', 'OL_CALL: t\nARGUMENTS: {}'],
        expectedText: 'Let me check.\n',
        expectedTool: 't',
        expectedArguments: '{}',
        expectedMarker: true,
      ),

      // ---- arguments JSON split / shapes ----
      _ParserCase(
        'arguments JSON split across chunks with nested objects',
        chunks: ['TOOL_CALL: t\nARGUMENTS: {"a": {"b": [1, 2', '], "c": "}"}}'],
        expectedTool: 't',
        expectedArguments: '{"a": {"b": [1, 2], "c": "}"}}',
        expectedMarker: true,
      ),
      _ParserCase(
        'arguments JSON with escaped quotes and braces',
        chunks: ['TOOL_CALL: t\nARGUMENTS: {"q": "a\\"b{c}"}'],
        expectedTool: 't',
        expectedArguments: r'{"q": "a\"b{c}"}',
        expectedMarker: true,
      ),
      _ParserCase(
        'arguments object never closed is withheld',
        chunks: ['TOOL_CALL: t\nARGUMENTS: {"a": 1'],
        expectedMarker: true,
      ),
      _ParserCase(
        'invalid arguments JSON is withheld',
        chunks: ['TOOL_CALL: t\nARGUMENTS: {not json}'],
        expectedMarker: true,
      ),
      _ParserCase(
        'non-object arguments JSON is withheld',
        chunks: ['TOOL_CALL: t\nARGUMENTS: [1, 2]'],
        expectedMarker: true,
      ),
      _ParserCase(
        'non-JSON payload after ARGUMENTS is withheld',
        chunks: ['TOOL_CALL: t\nARGUMENTS: nope'],
        expectedMarker: true,
      ),

      // ---- incomplete markers never leak ----
      _ParserCase(
        'marker followed by a newline is withheld to end of stream',
        chunks: ['TOOL_CALL:', '\nrest of reply'],
        expectedMarker: true,
      ),
      _ParserCase(
        'marker with trailing blanks is withheld to end of stream',
        chunks: ['TOOL_CALL:  ', '  '],
        expectedMarker: true,
      ),
      _ParserCase(
        'marker without ARGUMENTS is withheld',
        chunks: ['TOOL_CALL: t'],
        expectedMarker: true,
      ),
      _ParserCase(
        'partial marker at end of stream is dropped, not surfaced',
        chunks: ['hello\nTOOL'],
        expectedText: 'hello\n',
      ),
      _ParserCase(
        'text after an incomplete marker is withheld too',
        chunks: ['Hello\nTOOL_CALL: t\nno arguments here'],
        expectedText: 'Hello\n',
        expectedMarker: true,
      ),

      // ---- quoted markers are illustrations, never invocations ----
      _ParserCase(
        'fenced TOOL_CALL example is ordinary text',
        chunks: ['Example:\n```\nTOOL_CALL: t\nARGUMENTS: {}\n```'],
        expectedText: 'Example:\n```\nTOOL_CALL: t\nARGUMENTS: {}\n```',
      ),
      _ParserCase(
        'unclosed fence keeps all following text',
        chunks: ['```\nTOOL_CALL: t'],
        expectedText: '```\nTOOL_CALL: t',
      ),
      _ParserCase(
        'inline-code TOOL_CALL example is ordinary text',
        chunks: ['Use `TOOL_CALL: t` like this'],
        expectedText: 'Use `TOOL_CALL: t` like this',
      ),
      _ParserCase(
        'double-backtick TOOL_CALL example is ordinary text',
        chunks: ['``TOOL_CALL: t``'],
        expectedText: '``TOOL_CALL: t``',
      ),
      _ParserCase(
        'marker after a closed fence on a later line executes',
        chunks: ['```\nx\n```\nTOOL_CALL: t\nARGUMENTS: {}'],
        expectedText: '```\nx\n```\n',
        expectedTool: 't',
        expectedArguments: '{}',
        expectedMarker: true,
      ),

      // ---- inline-JSON fallback (run path only) ----
      // The fallback is decided at finish(): text is still emitted while
      // scanning (the run path ignores it when a call is reported).
      _ParserCase(
        'inline JSON call is recognised when enabled',
        chunks: ['{"tool": "searchQuestions", "arguments": {"topic": "math"}}'],
        expectedText: '{"tool": "searchQuestions", "arguments": {"topic": "math"}}',
        expectedTool: 'searchQuestions',
        expectedArguments: '{"topic":"math"}',
        allowInlineJson: true,
      ),
      _ParserCase(
        'inline JSON call is plain text when disabled (streaming)',
        chunks: ['{"tool": "searchQuestions", "arguments": {"topic": "math"}}'],
        expectedText:
            '{"tool": "searchQuestions", "arguments": {"topic": "math"}}',
      ),
      _ParserCase(
        'fenced JSON call is recognised when enabled',
        chunks: ['```json\n{"tool": "t", "arguments": {}}\n```'],
        expectedText: '```json\n{"tool": "t", "arguments": {}}\n```',
        expectedTool: 't',
        expectedArguments: '{}',
        allowInlineJson: true,
      ),
      _ParserCase(
        'inline JSON fallback is skipped once a TOOL_CALL marker was seen',
        chunks: [
          'TOOL_CALL: t\nARGUMENTS: {bad}\n{"tool": "x", "arguments": {}}',
        ],
        expectedMarker: true,
        allowInlineJson: true,
      ),
    ];

    for (final parserCase in cases) {
      test(parserCase.name, () {
        final parser = ToolCallStreamParser(
          allowInlineJson: parserCase.allowInlineJson,
        );
        final emitted = StringBuffer();
        for (final chunk in parserCase.chunks) {
          emitted.write(parser.add(chunk));
        }
        emitted.write(parser.finish());

        expect(emitted.toString(), parserCase.expectedText);
        expect(parser.call?.toolName, parserCase.expectedTool);
        expect(parser.call?.argumentsJson, parserCase.expectedArguments);
        expect(parser.sawMarker, parserCase.expectedMarker);
      });
    }

    test('chunking never changes the outcome', () {
      const reply = 'Sure.\nTOOL_CALL: searchQuestions\n'
          'ARGUMENTS: {"topic": "math", "nested": {"x": [1, 2]}}';
      final whole = ToolCallStreamParser()
        ..add(reply);
      whole.finish();

      final byteByByte = ToolCallStreamParser();
      final emitted = StringBuffer();
      for (final rune in reply.runes) {
        emitted.write(byteByByte.add(String.fromCharCode(rune)));
      }
      emitted.write(byteByByte.finish());

      expect(emitted.toString(), 'Sure.\n');
      expect(byteByByte.call?.toolName, whole.call?.toolName);
      expect(byteByByte.call?.argumentsJson, whole.call?.argumentsJson);
    });

    test('collectAllCalls yields every sequential call with its own payload',
        () {
      const reply = 'Intro.\n'
          'TOOL_CALL: echo\n'
          'ARGUMENTS: {"outer": {"inner": [1, 2]}}\n'
          'Between.\n'
          'TOOL_CALL: searchQuestions\n'
          'ARGUMENTS: {"y": 2}';
      final parser = ToolCallStreamParser(collectAllCalls: true);
      final emitted = StringBuffer()
        ..write(parser.add(reply))
        ..write(parser.finish());

      expect(parser.calls.map((c) => c.toolName), ['echo', 'searchQuestions']);
      expect(parser.calls.map((c) => c.argumentsJson), [
        '{"outer": {"inner": [1, 2]}}',
        '{"y": 2}',
      ]);
      // The first call stays available as [call]; tool syntax is never text.
      expect(parser.call?.toolName, 'echo');
      // Collecting more calls must not change what is safe to surface: the
      // output stops at the first marker, so it stays a contiguous prefix of
      // the reply (no post-call text either).
      expect(emitted.toString(), 'Intro.\n');
      expect(emitted.toString(), isNot(contains('TOOL_CALL')));
      expect(emitted.toString(), isNot(contains('ARGUMENTS')));
    });

    test('collectAllCalls stays fail-closed on malformed arguments', () {
      final parser = ToolCallStreamParser(collectAllCalls: true);
      parser.add('TOOL_CALL: echo\nARGUMENTS: {"x":');
      parser.finish();

      expect(parser.calls, isEmpty);
      expect(parser.sawMarker, isTrue);
      expect(parser.pendingToolName, 'echo');
    });

    test('fenced JSON quoted inside prose is not a call (#1826)', () {
    final parser = ToolCallStreamParser(allowInlineJson: true);
    parser.add('The old format was:\n```json\n'
        '{"tool": "switch_provider", "arguments": {}}\n```\nDo not use it.');
    parser.finish();

    expect(parser.calls, isEmpty);
  });

  test('collectAllCalls keeps the inline-JSON fallback in calls', () {
      final parser = ToolCallStreamParser(
        allowInlineJson: true,
        collectAllCalls: true,
      );
      parser.add('{"tool":"echo","arguments":{"x":1}}');
      parser.finish();

      expect(parser.calls, hasLength(1));
      expect(parser.calls.single.toolName, 'echo');
      expect(parser.calls.single.argumentsJson, '{"x":1}');
    });
  });
}
