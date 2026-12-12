# RichContentRenderer: no Mermaid/diagram rendering — reconstructed charts and visual blocks display as literal text

Status: claimed by vision-solidifier at 2026-10-20T06:09:58Z
## Vision ref

`agent_must_read.md` §23 (interaction modes):

> Students should be able to … rich rendering for mathematical and scientific content, including **graphs and charts**.

`docs/vision_next_term.md` §3.1 (scenario audit): the confused-student scenario
("I don't get fractions, explain differently") and the e2e acceptance criterion
that every agent tool is reachable from a realistic student utterance. The
`reconstruct_chart` tool produces Mermaid specs whose only consumer is the UI
renderer — which cannot render them.

## Closeness: MISSING

`RichContentRenderer` (`lib/core/widgets/rich_content_renderer.dart`) supports
only LaTeX math (`$…$` / `$$…$$`) and plain text. There is **no** Mermaid or
graph-rendering path. The `ReconstructChartTool` (added after the
`ingestion-pdf-figures-dropped-no-chart-tool.md` and
`e2e-reconstruct-chart-trace-missing.md` closed issues) emits Mermaid specs with
a `blockType` of `"diagram"`, and its own docstring promises "the lesson renderer
can display inline" — but no such renderer exists. Both `ChatBubble` and
`LessonBlockCard` route `LessonBlockType.visual` content through
`RichContentRenderer`, so Mermaid code blocks rendered as literal text to the
student.

This is a **new** gap: the tool did not exist when the prior closed issues were
filed, so none of them tracks the specific failure of rendering the tool's
output.

## Severity

**Major** — A core Vision §23 interaction mode ("graphs and charts") is silently
unimplemented. Students asking for visual explanations or diagram reconstruction
receive raw Mermaid code instead of a rendered diagram, making the feature
actively confusing rather than merely absent.

## Affected area

- `lib/core/widgets/rich_content_renderer.dart` (rendering)
- `lib/features/mentor/services/tools/reconstruct_chart_tool.dart` (produces specs)
- `lib/features/teaching/presentation/widgets/chat_bubble.dart` (line 169 — uses RichContentRenderer)
- `lib/features/lessons/presentation/widgets/lesson_block_card.dart` (lines 48–49 — `LessonBlockType.visual` → `_buildTextCard` → RichContentRenderer)
- `lib/features/mentor/services/tools/explain_differently_tool.dart` (lines 138 — creates `LessonBlockType.visual` blocks that may contain diagram descriptions)

## Description

The mentor/tutor agent toolset now includes `ReconstructChartTool`
(`reconstruct_chart`), registered at `llm_agent_providers.dart:93`. When invoked,
the tool calls the LLM with a prompt asking it to emit **only** a Mermaid
specification (e.g. ` ```mermaid\nflowchart TD\nA --> B\n``` `) and returns:

```dart
{
  'success': true,
  'blockType': 'diagram',
  'mermaidSpec': spec,   // ← Mermaid diagram source
}
```

The tool's docstring (`reconstruct_chart_tool.dart:8-14`) states the Mermaid
spec "can be rendered as a diagram" and that "the lesson renderer can display
inline." Two renderers sit on the consumption path:

1. **`RichContentRenderer`** (`rich_content_renderer.dart:1-169`) — the sole
   content renderer for both chat bubbles and lesson blocks. Its `_parseContent`
   method (lines 102–155) only recognises `$$…$$` (display math), `$…$` (inline
   math), and falls back to plain text. **No Mermaid, no fenced-code rendering, no
   `fl_chart`/`CustomPainter` diagram support.**

2. **`LessonBlockCard`** (`lesson_block_card.dart:48-49`) —
   `case LessonBlockType.visual: return _buildTextCard(context)` and likewise
   `LessonBlockType.analogy`. `_buildTextCard` (line 439) embeds
   `RichContentRenderer` directly, so any Mermaid content in a visual block is
   rendered as raw text.

3. **`ChatBubble`** (`chat_bubble.dart:7,169`) — imports and uses
   `RichContentRenderer` for assistant message content, so Mermaid code
   appearing in a streamed tutor response is displayed verbatim.

There is **no** Mermaid rendering package in `pubspec.yaml` (only
`flutter_math_fork` at line 71). No `WebView` or JS-based Mermaid renderer
exists anywhere in `lib/`.

## Student impact

A student studying a STEM topic asks the mentor, "Can you show me what the
supply-and-demand equilibrium graph looks like?" The mentor agent calls
`reconstruct_chart`, receives a Mermaid spec, and the LLM surfaces it in the chat
as inline text:

```
```mermaid
graph LR
A[Supply] --> B[Equilibrium]
```
```

The student sees raw Mermaid syntax instead of a rendered diagram. The
`explain_differently_tool`'s `visual` style (line 138 → `LessonBlockType.visual`)
has the same problem: visual descriptions with embedded code blocks render as
literal text. The feature exists in spirit but delivers an actively confusing
UX — raw markup instead of a visual aid.

## Steps to reproduce

1. Start a mentor (or tutor) session with an API key configured so the
   `AgentLoop` is wired (`llmAgentProvider` line 326, `agentLoop` at
   `tutor_service.dart:206`).
2. Prompt the agent: "draw me a bar chart of monthly study hours" (or any
   request that would trigger a diagram/visual explanation).
3. The LLM emits a `TOOL_CALL: reconstruct_chart` or includes a ` ```mermaid`
   block in its streamed reply.
4. The response reaches the UI through `ChatBubble` → `RichContentRenderer`
   (chat) or through `LessonBlockCard._buildTextCard` for `LessonBlockType.visual`
   blocks (saved lessons).
5. **Observe** the Mermaid code block rendered as literal monospace text — no
   diagram is drawn.

## Expected per vision vs Actual

- **Expected** (`agent_must_read.md` §23): rich rendering includes "graphs and
  charts." A Mermaid spec emitted by `reconstruct_chart` or embedded by a
  `visual`/`analogy` lesson block is rendered as a viewable diagram (flowchart,
  bar/line/pie chart, or markdown table) inline in the chat and in lesson
  presentation.
- **Actual**: `RichContentRenderer._parseContent` (lines 102–155) only
  extracts `$…$` / `$$…$$` math segments and everything else is a `_TextSegment`
  rendered by a `Text` widget (lines 43–49, 72–73). A fenced ` ```mermaid` block
  passes through unchanged as text content.

## Code analysis (file:line)

| File | Line | Issue |
|------|------|-------|
| `lib/features/mentor/services/tools/reconstruct_chart_tool.dart` | 8–19, 133 | Docstring promises inline rendering; returns `mermaidSpec` + `blockType: 'diagram'` |
| `lib/core/providers/llm_agent_providers.dart` | 93 | `ReconstructChartTool` registered but output has no rendering consumer |
| `lib/core/widgets/rich_content_renderer.dart` | 102–155 | `_parseContent` only handles `$…$`/`$$…$$` math; no Mermaid/fenced-code handling |
| `lib/core/widgets/rich_content_renderer.dart` | 40–51, 72–73 | `_buildMathWidget` / `Text` fallback — Mermaid becomes plain text |
| `lib/features/lessons/presentation/widgets/lesson_block_card.dart` | 48–49 | `LessonBlockType.visual` → `_buildTextCard` → `RichContentRenderer` (no diagram branch) |
| `lib/features/lesson/services/lesson_agent_service.dart` | 148–246 | `_parseBlocksFromText` recognises slide/quiz/exercise/summary/example — no `#visual` or `#analogy` marker parsing |
| `lib/features/teaching/presentation/widgets/chat_bubble.dart` | 169 | `RichContentRenderer` used for all assistant message content |
| `pubspec.yaml` | 71 | Only `flutter_math_fork` — no Mermaid or chart-rendering dependency |

## Solidification criteria

- A ` ```mermaid …``` ` fence block in content fed to `RichContentRenderer` is
  parsed into a `_MermaidSegment` (or equivalent) and rendered as a widget:
  either a `WebView`-backed Mermaid renderer, a `CustomPainter`-based chart
  widget, or a `fl_chart` integration for the chart types the LLM emits.
- `LessonBlockCard` adds an explicit `case LessonBlockType.visual:` branch that
  delegates to the diagram renderer instead of falling through to
  `_buildTextCard`.
- `_parseBlocksFromText` in `lesson_agent_service.dart` recognises `#visual:`
  / `#analogy:` markers and maps them to the corresponding `LessonBlockType`.
- A widget test (separate file per AGENTS.md test-placement table) asserts that
  `RichContentRenderer` displays a rendered diagram for Mermaid content and a
  fallback text for unsupported spec types — no raw code is visible.
- Student-facing: a student who asks the mentor for a chart sees a rendered
  diagram, not source code.
