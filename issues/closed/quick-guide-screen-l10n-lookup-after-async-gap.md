# `QuickGuideScreen._sendMessage` reads `AppLocalizations.of(context)!` after async gaps without a `mounted` guard

**Severity:** minor
**Affected area:** QuickGuide — `lib/features/quickguide/presentation/quick_guide_screen.dart` (`_sendMessage`)
**Reported by:** codebase audit

## Description

`_sendMessage` awaits a Hive write (`_getMemory().addUserMessage(text)`, line 116) and an LLM stream, then reads `AppLocalizations.of(context)!` at lines 136, 149 and 198 (the catch block) — each preceded only by an `// ignore: use_build_context_synchronously` comment, which silences the analyzer but does not prevent the crash. `QuickGuideScreen` is a pushed route (`/quick-guide` via `onGenerateRoute`, not a keep-alive tab), so it can be popped while the awaits are in flight. Once the element is deactivated, `AppLocalizations.of(context)!` throws "Looking up a deactivated widget's ancestor is unsafe" (debug assert) / errors on lookup.

The `setState` calls in the same method *are* mounted-guarded (lines 138, 166, 182) — only the `l10n` lookups (and `ref.read` at 151–152) are unguarded.

## Steps to reproduce

1. Open the Quick Guide screen and send a message.
2. Immediately press back while `ConversationMemory.addUserMessage` (Hive) or the LLM stream is in flight.
3. The pending `AppLocalizations.of(context)!` at line 136/149/198 runs on the deactivated element → FlutterError.

**Expected vs Actual**

- **Expected:** resolve `l10n` before the first `await`, or guard every post-await context read with `if (!mounted) return;` (the pattern used in `mentor_screen.dart`).
- **Actual:** post-await `AppLocalizations.of(context)!` with only an analyzer-ignore comment.

## Code analysis

- `lib/features/quickguide/presentation/quick_guide_screen.dart:116` — `await _getMemory().addUserMessage(text)` (async gap).
- `lib/features/quickguide/presentation/quick_guide_screen.dart:135-136` — `// ignore: use_build_context_synchronously` + `final l10n = AppLocalizations.of(context)!;`.
- `lib/features/quickguide/presentation/quick_guide_screen.dart:148-149` — same pattern before building the LLM request.
- `lib/features/quickguide/presentation/quick_guide_screen.dart:197-198` — catch block: `final l10n = AppLocalizations.of(context)!;` after the failed stream.

## Suggested approach

Capture `final l10n = AppLocalizations.of(context)!;` once before the first `await` (it does not change during the method), or add `if (!mounted) return;` before each post-await read. Remove the now-unneeded `// ignore:` comments.
