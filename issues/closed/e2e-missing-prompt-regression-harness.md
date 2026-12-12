# No prompt-regression harness — prompt drift undetectable between changes

Status: claimed by sk-prompt-regression-builder at 2026-10-16T08:02:11Z
## Vision ref

`docs/vision_next_term.md` §2.1 (Prompt-regression harness):
> "Each prompt template has version + golden transcript; diffs on prompt change
> require explicit re-baselining with a reviewer note (optimise prompts
> deliberately, not by drift)."

## Closeness: MISSING

A `version` field exists on `ConversationPromptSet` (`lib/features/teaching/
services/prompts/prompts.dart:25`, default `1`) and is tested in
`test/features/teaching/services/prompts/prompts_test.dart:35`. However, there
is **no golden-transcript mechanism**, **no rebaselining process**, and **no
test that detects prompt drift**. When a developer changes a prompt template,
no test fails; no reviewer note is required; the change silently alters LLM
behaviour.

We are **not** getting closer on this axis — the `version` field was added but
the harness around it (golden transcripts, diff detection, rebaselining gate)
was never built. The version number is purely cosmetic without a regression
test that compares the rendered prompt against a golden baseline.

## Severity

Major — prompt drift can silently degrade teaching quality, confusion detection,
or tool-calling reliability with no test signal.

## Affected area

`lib/features/teaching/services/prompts/prompts.dart:25` — `ConversationPromptSet`
has `version = 1` but no golden transcript.
`lib/features/mentor/services/mentor_context_builder.dart` — mentor system prompt
has no version or golden transcript.
`lib/core/services/llm_agent/agent_loop.dart` — no prompt-version check before
sending to the LLM.
`test/features/teaching/services/prompts/prompts_test.dart` — tests version field
existence but not prompt content regression.

## Student impact

A developer tweaks the teaching system prompt to add confusion-detection logic.
The change alters the LLM's response style. Because there is no golden-transcript
test, the change ships silently and the tutor starts responding differently —
students see inconsistent teaching quality with no test catching the regression.

## Steps to reproduce

1. Modify the teaching system prompt in `prompts.dart` (e.g. add or remove a
   sentence to the directive).
2. Run `flutter test test/features/teaching/services/prompts/prompts_test.dart`.
3. Observe: all tests still pass — no diff is detected, no reviewer note is
   required.

## Expected per vision vs Actual

- **Expected:** Each prompt template has a version number and a golden transcript
  (saved expected prompt string). A test compares the rendered prompt against the
  golden; any change requires explicit re-baselining with a reviewer note.
- **Actual:** `ConversationPromptSet` carries a `version` field but no golden
  transcript exists, no test compares prompt output across changes, and no
  rebaselining gate exists.

## Code analysis

- `lib/features/teaching/services/prompts/prompts.dart:25` — `const
  ConversationPromptSet({this.version = 1, required this.localeName});`
- `test/features/teaching/services/prompts/prompts_test.dart:35` — tests version
  is set but does not assert on prompt content stability.
- `lib/features/mentor/services/mentor_context_builder.dart:74` — builds context
  prompt dynamically with no golden baseline or version check.
- `lib/core/services/llm_agent/agent_loop.dart` — no `promptVersion` parameter or
  golden-transcript comparison before sending to the LLM.

## Solidification criteria

Each prompt template (teaching system prompt, mentor context prompt, etc.) has a
`version` integer and a golden transcript file
(e.g. `test/features/teaching/services/prompts/goldens/teaching_prompt_v1.txt`).
A test renders the prompt and asserts it matches the golden; changing the prompt
requires bumping the version and regenerating the golden with a reviewer note.
