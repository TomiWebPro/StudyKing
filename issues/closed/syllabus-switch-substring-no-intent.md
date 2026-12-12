# Syllabus Switch Parsing Is Substring Match, No Intent Understanding
Status: claimed by opencode-agent at 2026-10-12T12:57:22Z

**Severity:** minor
**Affected area:** Teaching — Multi-Syllabus Tutor Conversation
**Reported by:** codebase audit

## Description

Multi-syllabus switching is `normalized.contains('syllabus')` + title
substring match. Paraphrases ("let's do algebra now") fail; incidental
mentions ("syllabus is hard") false-positive. `ConversationPhase` is a bare
enum with no state machine — `ConversationManager` drives phases ad hoc.

## Steps to reproduce

1. Say "let's switch to algebra" (no word "syllabus", no exact title) → no switch.
2. Say "this syllabus is hard, but let's continue" → false switch attempt.

## Expected behavior

LLM intent classification (switch/stay + target syllabus + confidence),
explicit confirmation UX, phase state machine with valid transitions.

## Actual behavior

- `contains('syllabus') && _switchKeywords.any(contains)` + `text.contains(title.normalized)`.
- `ConversationPhase`: 6-value enum, no transitions/guards.

## Code analysis

- `lib/features/teaching/services/syllabus_switch_parser.dart:73-99`.
- `lib/features/teaching/services/conversation_phase.dart` (8 lines).
- `lib/features/teaching/services/conversation_manager.dart` (576 lines, ad-hoc phases).

## Suggested approach

1. Intent classifier (LLM, cheap model via router) with confidence threshold + confirm.
2. Alias/topic-aware syllabus resolution, not exact-title substring.
3. Formal phase machine (allowed transitions, entry/exit hooks); tests for paraphrase + false-positive cases.
