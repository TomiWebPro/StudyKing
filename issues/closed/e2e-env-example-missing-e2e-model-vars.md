# .env.example omits STUDYKING_E2E_MODEL and STUDYKING_E2E_BASE_URL env vars required by the ailab e2e harness

Status: claimed by vision-solidifier at 2026-10-18T13:28:48Z
## Vision ref

`docs/vision_next_term.md` §2.1 (What to build):
> "LLM-backed mode (opt-in via env, e.g. `STUDYKING_E2E_MODEL`, default off in
> CI): runs real prompts against the ailab grant model; records transcripts,
> tool-call traces, token counts."

`docs/vision_next_term.md` §2.2 (Harness rules):
> "Never commit keys. Model/base-URL come from `--dart-define`/env (see
> `.env.example` pattern); missing key → clear skip message, not crash."

## Closeness: DRIFTING

The ailab grant-model e2e harness is **fully functional**: the env-var gate
(`grantModelConfigured`), mock/real `http.Client` branching, transcript
artifact persistence (`dumpTranscript`/`verifyTranscriptArtifact`), retry-with-
backoff (`LlmRetryConfig`), prompt-regression goldens, and a tightened
tool-trace coverage test that dispatches all 26 registered tools through the
real `AgentLoop` are all present and verified. We are closing, not deviating.

However, the **documentation pattern** the vision explicitly references —
"`.env.example`" — is incomplete. `STUDYKING_E2E_MODEL` is named in the vision
(§2.1) and consumed at `ailab_model_e2e_test.dart:49`, yet `.env.example` does
not list it. Worse, `STUDYKING_E2E_BASE_URL` — consumed at
`ailab_model_e2e_test.dart:55,101,143` as the API base URL for the grant-model
transport — is documented **nowhere**: not in `.env.example`, not in the test
header doc-comment (lines 6–9), and not in the skip message (lines 62–66). A
developer who wants to point the e2e tests at a self-hosted or ailab endpoint
cannot discover this variable without reading the source.

## Severity

Minor — the e2e capability itself is fully functional (fake mode passes
offline with zero keys; grant-model mode runs real prompts with transcript
artifacts). The defect is a **documentation discoverability gap**: the
`.env.example` pattern referenced by vision §2.2 is not followed for the e2e
env vars, and `STUDYKING_E2E_BASE_URL` has zero documentation.

## Affected area

- `.env.example:1-36` — API Keys section lists `OPENROUTER_API_KEY` (line 7),
  `GOOGLE_API_KEY` (line 8), `WHISPER_API_KEY` (line 9). The "Default Model
  Overrides" section (lines 27–31) lists `DEFAULT_OPENROUTER_MODEL` etc. The
  "API Base URL Overrides" section (lines 33–36) lists `OLLAMA_BASE_URL` and
  `OPENAI_BASE_URL`. **No entry for `STUDYKING_E2E_MODEL` or
  `STUDYKING_E2E_BASE_URL`.**
- `test/integration/agentic_e2e/ailab_model_e2e_test.dart:55` —
  `const String e2eBaseUrl = String.fromEnvironment('STUDYKING_E2E_BASE_URL');`
  — declared, no doc-comment explaining purpose or usage.
- `test/integration/agentic_e2e/ailab_model_e2e_test.dart:62-66` — skip
  message instructs users to pass `STUDYKING_E2E_MODEL` and
  `OPENROUTER_API_KEY` only; omits `STUDYKING_E2E_BASE_URL`.
- `test/integration/agentic_e2e/ailab_model_e2e_test.dart:101` —
  `baseUrl: e2eBaseUrl,` consumed in the real grant-model path.
- `test/integration/agentic_e2e/ailab_model_e2e_test.dart:143` —
  `baseUrl: e2eBaseUrl,` consumed in the mock offline path.

## Student impact

Indirect. The e2e harness is the mechanism that validates the vision’s §4.2
thesis ("Students must be able to see and steer where tokens go") by auditing
grant-model spend against prep-vs-live ratios. If a developer cannot discover
`STUDYKING_E2E_BASE_URL`, they may misconfigure the grant-model endpoint,
silently disabling real-model validation. The `STUDYKING_E2E_MODEL` variable is
at least documented in the test header, but `STUDYKING_E2E_BASE_URL` is entirely
undocumented — any contributor attempting a self-hosted run will hit a dead
end and waste grant compute on misconfiguration.

## Steps to reproduce

1. Open `.env.example`. Search for `STUDYKING_E2E` — no matches.
2. Open `test/integration/agentic_e2e/ailab_model_e2e_test.dart`, lines 6–9:
   the header doc-comment instructs running with
   `--dart-define=STUDYKING_E2E_MODEL=gemini-2.0-flash` and
   `--dart-define=OPENROUTER_API_KEY=sk-...` — no mention of
   `--dart-define=STUDYKING_E2E_BASE_URL=...`.
3. Read the skip message at lines 62–66: it lists `STUDYKING_E2E_MODEL` and
   `OPENROUTER_API_KEY` only.
4. Grep the e2e test directory for `STUDYKING_E2E_BASE_URL`: it appears only
   at line 55 (declaration), lines 101 and 143 (usage) — with no surrounding
   documentation comment explaining when or why to set it.

## Expected per vision vs Actual

- **Expected:** `.env.example` documents all e2e harness env vars per the
  vision §2.2 pattern ("Model/base-URL come from `--dart-define`/env (see
  `.env.example` pattern)"); the test header doc-comment and skip message
  mention every required `--dart-define` flag including
  `STUDYKING_E2E_BASE_URL`.
- **Actual:** `.env.example` lists `OPENROUTER_API_KEY` but not
  `STUDYKING_E2E_MODEL` or `STUDYKING_E2E_BASE_URL`; the test header omits
  `STUDYKING_E2E_BASE_URL`; the skip message omits `STUDYKING_E2E_BASE_URL`.

## Code analysis

- `.env.example:7` — `OPENROUTER_API_KEY=` present.
- `.env.example:6-9` — no `STUDYKING_E2E_MODEL=` or `STUDYKING_E2E_BASE_URL=`
  entry.
- `.env.example:33-36` — "API Base URL Overrides" section has
  `OLLAMA_BASE_URL` and `OPENAI_BASE_URL` but not `STUDYKING_E2E_BASE_URL`.
- `test/integration/agentic_e2e/ailab_model_e2e_test.dart:55` —
  `String.fromEnvironment('STUDYKING_E2E_BASE_URL')` — variable declared,
  no documentation.
- `test/integration/agentic_e2e/ailab_model_e2e_test.dart:62-66` — skip
  message omits `STUDYKING_E2E_BASE_URL`.
- `test/integration/agentic_e2e/ailab_model_e2e_test.dart:101,143` —
  `baseUrl: e2eBaseUrl` consumed in real and mock paths.
- `docs/vision_next_term.md:77` — vision names `STUDYKING_E2E_MODEL`.
- `docs/vision_next_term.md:87` — vision §2.2 references `.env.example`
  pattern for model/base-URL env vars.

## Solidification criteria

- `.env.example` includes entries for `STUDYKING_E2E_MODEL` and
  `STUDYKING_E2E_BASE_URL` with explanatory comments, placed under the
  "Default Model Overrides" and "API Base URL Overrides" sections (or a new
  "E2E Test (opt-in)" section).
- The skip message in `ailab_model_e2e_test.dart:62-66` mentions
  `STUDYKING_E2E_BASE_URL` alongside the other defines.
- The test header doc-comment (lines 6–9) documents `STUDYKING_E2E_BASE_URL`
  usage with an example value.
- A grep for `String.fromEnvironment` in `test/integration/agentic_e2e/`
  returns only variables that are documented in `.env.example` or the test
  header doc-comment.
