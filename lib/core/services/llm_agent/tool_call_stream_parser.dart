import 'dart:convert';

import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/secret_redaction.dart';

/// A tool call recognised in model text by [ToolCallStreamParser].
class ParsedToolCall {
  /// Registry name of the tool to invoke.
  final String toolName;

  /// Raw JSON object text for the tool's arguments. The parser only reports
  /// calls whose payload decoded to a JSON object.
  final String argumentsJson;

  const ParsedToolCall({
    required this.toolName,
    required this.argumentsJson,
  });
}

/// Incremental state machine for the text tool-call protocol.
///
/// The agent prompts the model to answer with:
///
/// ```
/// TOOL_CALL: tool_name
/// ARGUMENTS: {"key": "value"}
/// ```
///
/// Streaming turns that into a parsing problem, not a regex problem: a chunk
/// can end inside the marker (`"TOOL"`), between the marker and the tool
/// name, or inside the ARGUMENTS JSON, and none of that may leak to the
/// student while the call is still incomplete. This class keeps one explicit
/// state model for it:
///
/// `text -> marker -> tool name -> ARGUMENTS -> JSON decode`
///
/// and is shared by every path: the streaming loop ([add] per chunk), the
/// non-streaming reply ([add] once, then [finish]) and the legacy inline-JSON
/// fallback ([allowInlineJson]).
///
/// The parser is fail-closed. Once a line-anchored marker is seen, everything
/// from it onward is withheld unless it completes into a decodable call: a
/// half-written marker is never surfaced to the user. Text inside fenced or
/// inline code spans is never a marker - the model is illustrating the
/// protocol, not invoking it.
class ToolCallStreamParser {
  static final Logger _logger = const Logger('ToolCallStreamParser');

  /// Bare tool-call marker the model is prompted to emit.
  static const String toolMarker = 'TOOL_CALL:';

  /// Arguments label that must follow the tool name on its own line.
  static const String argumentsMarker = 'ARGUMENTS:';

  /// Whether [text] begins with [marker], or with as much of it as has
  /// arrived. Models do not always keep the capitals (#3959).
  static bool _startsLike(String text, String marker) {
    final length = text.length < marker.length ? text.length : marker.length;
    return text.substring(0, length).toUpperCase() ==
        marker.substring(0, length);
  }

  /// Creates a parser.
  ///
  /// [allowInlineJson] enables the legacy inline-JSON fallback at [finish]
  /// time: a reply that is a JSON object like
  /// `{"tool": "name", "arguments": {...}}` (optionally inside a
  /// ```json fence) is reported as a call. Keep it off for streaming, where
  /// inline JSON is ordinary prose (#584).
  ///
  /// [collectAllCalls] keeps scanning after a call completes instead of
  /// stopping at the first one, so a single reply carrying several
  /// sequential calls yields every one of them (#395). The default
  /// (single-call) behaviour is what streaming needs to execute the first
  /// call as soon as it is complete.
  ToolCallStreamParser({
    this.allowInlineJson = false,
    this.collectAllCalls = false,
  });

  /// Whether [finish] may interpret the whole reply as an inline-JSON call.
  final bool allowInlineJson;

  /// Whether scanning continues after a complete call to collect every
  /// sequential call in the reply.
  final bool collectAllCalls;

  final StringBuffer _out = StringBuffer();
  final StringBuffer _toolName = StringBuffer();

  /// All text fed so far. Kept whole so scans stay offset-stable and the
  /// inline-JSON fallback can look at the complete reply.
  String _buf = '';

  /// Scan position in [_buf]: everything before it is classified.
  int _i = 0;

  /// Index of the current line's first character (for line-anchored markers).
  int _lineStart = 0;

  _ParserState _state = _ParserState.text;
  _CodeMode _code = _CodeMode.none;
  int _inlineDelimiter = 0;

  ParsedToolCall? _call;
  final List<ParsedToolCall> _calls = [];
  bool _sawMarker = false;
  bool _rejectedArguments = false;

  /// The first completed call, if the marker grammar produced one.
  ParsedToolCall? get call => _call;

  /// Every completed call. With [collectAllCalls] this is the full sequence
  /// found in the reply; otherwise it holds at most the single [call].
  List<ParsedToolCall> get calls => collectAllCalls
      ? List.unmodifiable(_calls)
      : (_call == null
          ? const <ParsedToolCall>[]
          : <ParsedToolCall>[_call!]);

  /// True when a line-anchored `TOOL_CALL:` marker was seen, even if it never
  /// completed into a call. Callers use this to tell "the model tried to call
  /// a tool" apart from "the model replied with nothing".
  bool get sawMarker => _sawMarker;

  /// True when an `ARGUMENTS:` payload arrived that can never decode, as
  /// opposed to a call the stream merely cut short.
  bool get rejectedArguments => _rejectedArguments;

  /// Tool name of a marker that never completed into a call, when it was
  /// already read. Used only to name the tool in a parse-error observation.
  String? get pendingToolName =>
      _toolName.isEmpty ? null : _toolName.toString();

  /// Feeds the next chunk of model text and returns the text that is now
  /// safe to surface to the user. Incomplete markers stay withheld.
  String add(String chunk) {
    if (chunk.isEmpty) return '';
    _buf += chunk;
    _pump();
    return _takeOutput();
  }

  /// Ends the stream: flushes text that can no longer become a marker and
  /// drops any incomplete marker. Returns the remaining safe text.
  String finish() {
    _pump(atEnd: true);
    if (allowInlineJson && !_sawMarker && _call == null) {
      final inline = _decodeInlineJsonCall();
      if (inline != null) {
        _call = inline;
        _calls.add(inline);
      }
    }
    return _takeOutput();
  }

  void _pump({bool atEnd = false}) {
    var progressed = true;
    while (progressed && _i < _buf.length) {
      progressed = switch (_state) {
        _ParserState.text => _pumpText(atEnd),
        _ParserState.marker => _pumpMarker(),
        _ParserState.toolName => _pumpToolName(),
        _ParserState.argumentsLabel => _pumpArgumentsLabel(atEnd),
        _ParserState.argumentsJson => _pumpArgumentsJson(),
        _ParserState.done || _ParserState.invalid => false,
      };
    }
  }

  String _takeOutput() {
    final text = _out.toString();
    _out.clear();
    return text;
  }

  /// Emits `_buf[_i..end)` and advances the scan position, keeping
  /// [_lineStart] in sync so marker detection stays line-anchored.
  ///
  /// Once a line-anchored marker was seen nothing is written any more:
  /// multi-call mode keeps scanning to collect later calls, but everything
  /// from the first marker onward is tool-turn material, never user text
  /// (#395). Suppressing it here keeps the output a contiguous prefix of the
  /// input for every caller - the streaming loop yields from the raw buffer
  /// and relies on exactly that invariant.
  void _emitTo(int end) {
    if (end <= _i) return;
    if (!_sawMarker) _out.write(_buf.substring(_i, end));
    final lastNewline = _buf.lastIndexOf('\n', end - 1);
    if (lastNewline >= _i) _lineStart = lastNewline + 1;
    _i = end;
  }

  /// Withholds everything from the marker onward for the rest of the stream.
  void _failClosed() {
    _state = _ParserState.invalid;
  }

  /// Handles ordinary text, including code spans, which are copied verbatim
  /// but never scanned for markers.
  bool _pumpText(bool atEnd) {
    switch (_code) {
      case _CodeMode.fence:
        return _pumpFence(atEnd);
      case _CodeMode.inline:
        return _pumpInlineCode(atEnd);
      case _CodeMode.none:
        break;
    }

    final ch = _buf[_i];

    if (ch == '`') {
      final run = _backtickRun(_i);
      if (_i + run == _buf.length && !atEnd) {
        // A longer delimiter may still arrive in the next chunk.
        return false;
      }
      if (run >= 3) {
        _code = _CodeMode.fence;
      } else {
        _code = _CodeMode.inline;
        _inlineDelimiter = run;
      }
      _emitTo(_i + run);
      return true;
    }

    if (_i == _lineStart) {
      var indent = 0;
      while (_i + indent < _buf.length &&
          indent < 4 &&
          (_buf[_i + indent] == ' ' || _buf[_i + indent] == '\t')) {
        indent++;
      }
      if (_i + indent >= _buf.length) {
        if (!atEnd) return false; // could still precede a marker
        _emitTo(_buf.length);
        return false;
      }
      if (indent <= 3) {
        final suffix = _buf.substring(_i + indent);
        if (_startsLike(suffix, toolMarker)) {
          // Partial marker at a line start: hold it. At end of stream it is
          // dropped rather than surfaced half-written.
          if (suffix.length < toolMarker.length) return false;
          _sawMarker = true;
          _state = _ParserState.marker;
          _i += indent + toolMarker.length;
          return true;
        }
      }
      // Not a marker line start: the indentation is ordinary text. Leave the
      // first non-blank character to the normal scan (it may open a code
      // span).
      _emitTo(_i + indent);
      if (indent > 0) return true;
    }

    _emitTo(_i + 1);
    return true;
  }

  bool _pumpFence(bool atEnd) {
    final close = _buf.indexOf('```', _i);
    if (close >= 0) {
      _emitTo(close + 3);
      _code = _CodeMode.none;
      return true;
    }
    var end = _buf.length;
    // A trailing run of one or two backticks may become the closing fence.
    while (end > _i && _buf[end - 1] == '`') {
      end--;
    }
    if (!atEnd) {
      _emitTo(end);
      return false;
    }
    _emitTo(_buf.length);
    return false;
  }

  bool _pumpInlineCode(bool atEnd) {
    var close = -1;
    for (var j = _i; j < _buf.length; j++) {
      if (_inlineDelimiter == 1) {
        if (_buf[j] == '`' || _buf[j] == '\n') {
          close = j;
          break;
        }
      } else if (_buf.startsWith('``', j)) {
        close = j;
        break;
      }
    }
    if (close < 0) {
      if (atEnd) {
        _emitTo(_buf.length);
        return false;
      }
      var end = _buf.length;
      if (_inlineDelimiter == 2) {
        // Hold a trailing backtick that may extend into the closing run.
        while (end > _i && _buf[end - 1] == '`') {
          end--;
        }
      }
      _emitTo(end);
      return false;
    }
    if (_buf[close] == '\n') {
      // A single-backtick span never closed on its line: the newline is
      // ordinary text and the span is over.
      _emitTo(close + 1);
      _code = _CodeMode.none;
      return true;
    }
    _emitTo(close + _inlineDelimiter);
    _code = _CodeMode.none;
    return true;
  }

  bool _pumpMarker() {
    while (_i < _buf.length && (_buf[_i] == ' ' || _buf[_i] == '\t')) {
      _i++;
    }
    if (_i >= _buf.length) return false;
    final ch = _buf[_i];
    if (_isToolNameStart(ch)) {
      _state = _ParserState.toolName;
      _toolName.write(ch);
      _i++;
      return true;
    }
    // The tool name must follow the marker on the same line; anything else
    // means the call can never complete.
    _failClosed();
    return false;
  }

  bool _pumpToolName() {
    while (_i < _buf.length && _isToolNameChar(_buf[_i])) {
      _toolName.write(_buf[_i]);
      _i++;
    }
    if (_i >= _buf.length) return false; // the name may continue
    _state = _ParserState.argumentsLabel;
    return true;
  }

  bool _pumpArgumentsLabel(bool atEnd) {
    for (var j = _i; j < _buf.length; j++) {
      if (j != 0 && _buf[j - 1] != '\n') continue;
      var indent = 0;
      while (j + indent < _buf.length &&
          indent < 4 &&
          (_buf[j + indent] == ' ' || _buf[j + indent] == '\t')) {
        indent++;
      }
      if (indent > 3) continue;
      final suffix = _buf.substring(j + indent);
      if (suffix.length >= toolMarker.length &&
          _startsLike(suffix, toolMarker)) {
        // The next call starts before this one got its ARGUMENTS. Drop this
        // marker so it can never run with a later call's arguments (#1896).
        _toolName.clear();
        _state = _ParserState.text;
        _i = j;
        _lineStart = j;
        return true;
      }
      if (_startsLike(suffix, argumentsMarker)) {
        if (suffix.length >= argumentsMarker.length) {
          _i = j + indent + argumentsMarker.length;
          _state = _ParserState.argumentsJson;
          return true;
        }
        // The label could still complete in a later chunk.
        if (atEnd) _failClosed();
        return false;
      }
    }
    if (atEnd) {
      _failClosed();
    }
    return false;
  }

  bool _pumpArgumentsJson() {
    while (_i < _buf.length && _isWhitespace(_buf[_i])) {
      _i++;
    }
    if (_i >= _buf.length) return false;
    if (_buf[_i] != '{') {
      _rejectedArguments = true;
      _failClosed();
      return false;
    }
    final end = _balancedJsonObjectEnd(_buf, _i);
    if (end == null) return false; // the object may still close
    final payload = _buf.substring(_i, end);
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map<String, dynamic>) {
        final completed = ParsedToolCall(
          toolName: _toolName.toString(),
          argumentsJson: payload,
        );
        _call ??= completed;
        _calls.add(completed);
        if (collectAllCalls) {
          // Keep scanning after a complete call so a reply carrying several
          // sequential calls yields all of them (#395). The payload is tool
          // syntax, never user text, so advance past it without emitting.
          _i = end;
          _lineStart = _buf.lastIndexOf('\n', _i - 1) + 1;
          _toolName.clear();
          _state = _ParserState.text;
          return true;
        }
        _state = _ParserState.done;
        return false;
      }
    } catch (e) {
      _logger.w('TOOL_CALL ARGUMENTS payload is not valid JSON: '
          '${describeParseError(e)}');
    }
    _rejectedArguments = true;
    _failClosed();
    return false;
  }

  /// Legacy inline-JSON fallback, attempted only at [finish] when the text
  /// protocol never started. The whole reply must be the object, bare or in
  /// one fence: JSON quoted inside prose is an illustration (#1826). Only an
  /// object with a non-empty `tool`/`tool_call` name counts.
  ParsedToolCall? _decodeInlineJsonCall() {
    final reply = _buf.trim();
    if (!reply.startsWith('{') && !reply.startsWith('```')) return null;
    try {
      final fenced =
          RegExp(r'^```(?:json)?\s*(\{.*\})\s*```$', dotAll: true)
              .firstMatch(reply);
      final decoded = jsonDecode(fenced?.group(1) ?? reply);
      if (decoded is Map<String, dynamic>) {
        // LLM output is untrusted: coerce instead of downcasting, a numeric
        // or boolean tool name must not throw and abort the turn (#398).
        final toolName =
            decoded['tool']?.toString() ?? decoded['tool_call']?.toString() ?? '';
        final args = decoded['arguments'] ?? decoded['args'] ?? <String, dynamic>{};
        final argsStr = args is String ? args : jsonEncode(args);
        if (toolName.isNotEmpty) {
          return ParsedToolCall(toolName: toolName, argumentsJson: argsStr);
        }
      }
    } catch (e) {
      _logger.w(
          'Failed to parse inline JSON tool call: ${describeParseError(e)}');
    }
    return null;
  }

  int _backtickRun(int at) {
    var run = 0;
    while (at + run < _buf.length && _buf[at + run] == '`') {
      run++;
    }
    return run;
  }

  static bool _isToolNameStart(String ch) {
    final code = ch.codeUnitAt(0);
    return (code >= 0x41 && code <= 0x5A) ||
        (code >= 0x61 && code <= 0x7A) ||
        ch == '_';
  }

  static bool _isToolNameChar(String ch) {
    if (_isToolNameStart(ch)) return true;
    final code = ch.codeUnitAt(0);
    return code >= 0x30 && code <= 0x39;
  }

  static bool _isWhitespace(String ch) =>
      ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r';
}

/// Explicit states of the text tool-call grammar.
enum _ParserState {
  /// Ordinary text / code spans; looking for a line-anchored marker.
  text,

  /// `TOOL_CALL:` seen at a line start; reading the gap before the name.
  marker,

  /// Reading the tool name.
  toolName,

  /// Tool name read; looking for a line-anchored `ARGUMENTS:` label.
  argumentsLabel,

  /// `ARGUMENTS:` read; waiting for a balanced JSON object.
  argumentsJson,

  /// A complete call was decoded; the rest of the reply is ignored.
  done,

  /// The marker can never complete (malformed / invalid payload). Everything
  /// from the marker onward is withheld.
  invalid,
}

/// Whether the parser is currently inside a fenced or inline code span.
enum _CodeMode { none, fence, inline }

/// Index just past the balanced `{...}` object starting at [start]
/// (string- and escape-aware), or null when it never closes.
int? _balancedJsonObjectEnd(String text, int start) {
  var depth = 0;
  var inString = false;
  var escaped = false;
  for (var i = start; i < text.length; i++) {
    final ch = text[i];
    if (inString) {
      if (escaped) {
        escaped = false;
      } else if (ch == r'\') {
        escaped = true;
      } else if (ch == '"') {
        inString = false;
      }
      continue;
    }
    if (ch == '"') {
      inString = true;
    } else if (ch == '{') {
      depth++;
    } else if (ch == '}') {
      depth--;
      if (depth == 0) return i + 1;
    }
  }
  return null;
}
