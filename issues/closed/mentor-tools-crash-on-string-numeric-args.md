# Mentor agent tools crash on string-typed numeric args from the LLM (`as num?` throws)
Status: claimed by ling-flash at 2026-10-11T14:25:50Z

**Severity:** Medium — every mentor tool with numeric parameters fails entirely when the LLM emits a JSON string for a numeric parameter (a common LLM behavior despite the `"type": "integer"` schema), returning an error payload instead of data.

**Affected area:** Mentor agent tools — `lib/features/mentor/services/tools/*.dart` (all tools with numeric parameters); failure is surfaced via `lib/core/services/llm_agent/agent_loop.dart:101-105`.

## Description

AGENTS.md convention aside, the concrete defect: tool argument parsing uses an unchecked downcast for every numeric parameter:

```dart
final days = (args['days'] as num?)?.toInt() ?? 14;
```

`AgentLoop` builds `args` from `jsonDecode(parsed.toolArguments)` (`agent_loop.dart:86-90`), so the JSON schema's `"type": "integer"` is only a hint — LLMs routinely emit `"days": "30"` (a JSON string). In Dart, `'30' as num?` **throws** `_TypeError: type 'String' is not a subtype of type 'num?'` (verified by executing the cast — it does *not* yield null), so the whole `execute` throws. `AgentLoop` catches it and feeds the LLM `{'error': 'TypeError...'}` (`agent_loop.dart:101-105`), i.e. the tool call fails instead of degrading to the default.

Affected sites (all parse LLM-supplied numbers with `as num?`):
- `get_adherence_trends_tool.dart:39` — `days`
- `get_lesson_history_tool.dart:65-66` — `daysBack`, `limit`
- `create_plan_tool.dart:41` — `hoursValue`
- `create_practice_session_tool.dart:105-109` — `questionCount`, `durationMinutes`, `easyCount`, `mediumCount`, `hardCount`
- `modify_plan_tool.dart:100, 132, 173, 207-208` — `newTargetMinutesPerDay`, `extendDays`, `missedMinutes`, `newDailyMinutes`, `newDailyQuestions`
- `schedule_lesson_tool.dart:78` — `durationMinutes`
- `search_questions_tool.dart:40` — `limit`

(The `fromJson`-style `as num?` casts elsewhere in `lib/` are safe because the app wrote that JSON itself; only LLM-supplied arguments are untrusted input.)

## Steps to reproduce

1. In the mentor, ask something that triggers a tool with a numeric arg, with the LLM emitting a stringified number, e.g. `TOOL_CALL: get_adherence_trends` / `ARGUMENTS: {"days": "30"}`.
2. `GetAdherenceTrendsTool.execute` throws `_TypeError` at `get_adherence_trends_tool.dart:39`.
3. `AgentLoop.run` catches it (`agent_loop.dart:101-105`), logs `Tool execution failed`, and returns `{'error': 'TypeError: type 'String' is not a subtype of type 'num?' in type cast'}` to the LLM.

**Expected vs Actual**

- **Expected:** numeric args are parsed tolerantly (accept `num` or numeric `String`), falling back to the documented default when absent/unparseable.
- **Actual:** the tool throws and returns an error to the LLM whenever a number is stringified; the user's request fails.

## Code analysis

- `lib/features/mentor/services/tools/get_adherence_trends_tool.dart:39` — `(args['days'] as num?)?.toInt() ?? 14`.
- `lib/core/services/llm_agent/agent_loop.dart:86-90` — `jsonDecode(parsed.toolArguments) as Map<String, dynamic>` preserves the LLM's string/number distinction.
- `lib/core/services/llm_agent/agent_loop.dart:101-105` — tool exceptions become `{'error': ...}` payloads.
- Verification: `dart` REPL — `('30' as num?)` throws `_TypeError`; `(30 as num?)` works.

## Suggested approach

Add a shared tolerant-parse helper (e.g. in `AgentTool` or a util) and use it at every LLM-arg site:

```dart
int? intArg(Map<String, dynamic> args, String key, [int? dflt]) {
  final v = args[key];
  if (v == null) return dflt;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString()) ?? dflt;
}
```

Then `final days = intArg(args, 'days', 14);`. Add unit tests per tool passing `{'days': '30'}` and asserting the parsed value (and that `execute` completes without throwing). The same hardening applies to `as String` casts on LLM-supplied args (e.g. `generate_lesson_blocks_tool.dart:40-42` throws when the LLM omits a "required" field).
