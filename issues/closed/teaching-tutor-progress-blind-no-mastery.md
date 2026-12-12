# Tutor blind to progress — lesson prompt carries only current topic, bypasses AgentLoop so no tools reachable mid-lesson
Status: claimed by vision-solidifier at 2026-10-16T22:16:44Z
## Vision ref

`agent_must_read.md` §32-45 (adaptive tutor: adapt to understanding, review answers, guide problem solving, keep a record of how the class went) + §86-96 (adaptive practice + progress tracking feed teaching).

## Closeness: DRIFTING

Delivery works (streaming, slides, canvas, voice, confusion flag, syllabus-switch now wired); adaptation does not. The lesson prompt knows only the current topic + pace + phase + style hint + feedback complaints. No mastery, attempts, syllabus %, adherence, history, or weak areas are injected, and teaching bypasses `AgentLoop` entirely so no tool can fill the gap mid-lesson.

## Severity

Major — tutor cannot adapt to the student it supposedly tracks.

## Affected area

- Teaching conversation prompt + tool access

## Description

`tutorMessage()` (`prompts.dart:51-60`) accepts only subjectId/topicTitle/pace/phase/scheduledSession/learningPreferences/feedbackContext/confusionCount. `ConversationManager.sendMessage` (`conversation_manager.dart:268-284`) sends `${entry.systemPrompt}\n\n${entry.userPrompt}` straight to `llmService.chatStream` — no `AgentLoop`/`ToolRegistry`, no mastery/attempt/history/adherence injection. Write path exists (`tutor_service.dart:285-304` records mastery/session/LTM/recap) but read-back into the next lesson's prompt does not. "Explain differently ×3" has no `VaryExplanation` tool (tracked separately in `e2e-teaching-missing-explanation-variation-tool.md`); this issue is the missing read-path context itself.

## Student impact

Student practices weak topics all week; tutor starts the next lesson unaware of weak areas, past mistakes, or syllabus progress, and cannot pull them in via tools. Adaptation is limited to in-session confusion counting.

## Steps to reproduce

1. Student builds a week of attempts with clear weak topics + low adherence.
2. Starts a lesson on that topic.
3. Tutor system prompt contains topic title + pace + phase only — weak topics, past attempts, lesson history absent; no tool call possible mid-lesson.

## Expected per vision vs Actual

- **Expected:** lesson prompt (or teaching agent tools) includes weak topics / recent attempts / lesson history / syllabus progress; tutor adapts explanations and exercises to them.
- **Actual:** current-topic-only prompt; direct `chatStream`, zero tools.

## Code analysis (file:line)

- `lib/features/teaching/services/prompts/prompts.dart:51-93,118-126` prompt inputs.
- `lib/features/teaching/services/conversation_manager.dart:268-284` direct `chatStream`, no agent.
- `lib/features/teaching/services/tutor_service.dart:169-181` syllabus wiring (fixed) vs `:285-304,324-394,519-542` write-only progress path.

## Solidification criteria

Lesson prompt or teaching-loop tools inject weak topics + recent attempts + lesson history; tutor demonstrably references a past mistake or weak area in-lesson. Service test asserts context present; e2e trace proves a tool/context path from a realistic "I still don't get X" turn.
