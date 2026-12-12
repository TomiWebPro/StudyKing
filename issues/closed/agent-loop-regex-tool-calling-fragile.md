# Agent Tool-Calling Uses Fragile Regex Instead of Function Calling

**Severity:** major
**Affected area:** Core — Mentor/Tutor Agent Reliability
**Reported by:** codebase audit

## Description

The agent loop has no OpenAI-style function calling; it parses
`TOOL_CALL: <name>` + `ARGUMENTS: {...}` with regexes. Any LLM formatting
drift breaks tool use, and errors collapse to a generic message.

## Steps to reproduce

1. Run mentor agent with a model that wraps tool calls in prose/code fences.
2. Observe missed tool calls or generic `'I encountered an error...'` replies.

## Expected behavior

Structured function-calling (provider tool schemas) with validated args;
regex/JSON-block parsing only as fallback; typed errors per tool.

## Actual behavior

- `_parseResponse` regexes `TOOL_CALL:\s*(\S+)`, `ARGUMENTS:\s*(\{.*\})`, duplicate JSON-block regexes.
- Typo: `'Tool result for $parsed.toolName}:'`.
- Failure → generic message; max 10 iterations then canned completion.

## Code analysis

- `lib/core/services/llm_agent/agent_loop.dart:11` — `_maxIterations 10`.
- `lib/core/services/llm_agent/agent_loop.dart:61-65,113,118-120` — generic fallbacks.
- `lib/core/services/llm_agent/agent_loop.dart:135-184` — prompt + regex parsing.
- `lib/core/services/llm_agent/agent_tool.dart` — 27-line base.

## Suggested approach

1. Add provider function-calling (tools param) with JSON-schema validation per `AgentTool`.
2. Keep regex fallback with strict arg validation + repair turn.
3. Fix prompt typo; surface tool error cause to agent, not generic text.
4. Conformance tests across models/formats.
