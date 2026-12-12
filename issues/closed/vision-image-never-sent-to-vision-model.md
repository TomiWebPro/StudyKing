# Vision Interpretation Never Sends the Image to a Vision Model
Status: claimed by vision-solidifier at 2026-11-20T02:16:21Z
**Vision ref:** `agent_must_read.md` §16-23 ("vision-based interpretation of
student work", "handwritten/drawn responses on canvas", "rich rendering for
mathematical and scientific content, including graphs and charts");
`docs/vision_next_term.md` §3.1 tool/context audit (does the LLM have enough?).

**Closeness:** FRAGILE. The pipeline exists end to end (practice canvas → file
picker → `VisionInterpretationService` → `OcrExtractor` → `LlmOcrEngine`), but
the only path available on desktop/web (ML Kit is Android/iOS-only) hands the
model a base64 string inside the *text* prompt. No request ever contains an
OpenAI/OpenRouter `image_url` content part or an Ollama `images` entry, so a
vision model never actually sees the student's work. The same defect affects
rich-answer grading (`LlmGradingMultimodalClient`). This deviates from the
vision rather than approaching it: the UI promises photo interpretation while
the backend ships text.

**Severity:** critical

**Affected area:** Teaching / Practice — image of student work; Practice —
graph/diagram grading; Ingestion — OCR fallback.

**Description:** `LlmOcrEngine` builds its user prompt with
`l10n.ocrUserPrompt(_llmPayload(input))`, and `_llmPayload` returns
`base64Encode(input.bytes)` for byte inputs. `LlmService.chat` only accepts a
plain `String message` and `_buildMessages` always emits
`{'role': 'user', 'content': message}`. Consequently the image bytes are sent
as opaque text, not as image content. Additionally the vision provider is built
from `selectedModelProvider` instead of the multimodal model router, so even a
text-only model can be chosen for OCR.

**Student impact:** A student photographs handwritten working, a graph, or a
geometry answer on desktop (the primary platform) and gets a hallucinated
transcription, a generic failure, or an empty answer — with no way to know the
image was never seen. Graph answers always fall to manual review.

**Steps to reproduce (real journey):**

1. Open Practice on Linux desktop, start any session.
2. Choose "Upload photo of work", pick a PNG of handwritten `y = 2x + 1`.
3. Submit. Inspect the outgoing `/chat/completions` body.

**Expected per vision:** the request carries the actual image (data URL /
`image_url` part) to a multimodal-capable model, so handwriting and math
layout can be transcribed.

**Actual in code:** request body is
`{"messages":[{"role":"user","content":"Extract all text ... Image content
(base64 or reference): iVBORw0KG..."}]}` — no image part; model is whatever
`selectedModelProvider` holds.

**Code analysis:**

- `lib/core/data/extraction/llm_ocr_engine.dart:56-62` — prompt embeds payload;
  `chat` receives only text.
- `lib/core/data/extraction/llm_ocr_engine.dart:100-110` — `_llmPayload`
  base64-encodes bytes into the text prompt.
- `lib/core/services/llm/llm_chat_service.dart:530-546` — `chat` has no image
  parameter.
- `lib/core/services/llm/llm_chat_service.dart:694-710` — `_buildMessages`
  emits text-only user content.
- `lib/core/providers/service_providers.dart:25-35` — OCR uses
  `selectedModelProvider`, not `modelRouterProvider.resolve(transcription)`.
- `lib/core/services/llm_answer_evaluator.dart:112-135` — grading embeds a
  `data:` URL in the text message too.

**Solidification criteria (student terms):**

- A captured/uploaded image reaches the model as real image content
  (`image_url` for OpenRouter/OpenAI, `images` for Ollama).
- OCR/vision interpretation resolves through the multimodal model router, so a
  text-only selected model cannot silently handle images.
- Image bytes participate in the response-cache key so two different photos do
  not share a cached transcription.
- Unit tests assert the serialized request contains the image part and that the
  provider routes to the configured multimodal model; grading client test
  asserts the same for graph grading.
