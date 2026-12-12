# `QuickGuideScreen._sendMessage` adds the streaming placeholder via unguarded `setState` after the Hive-write await
Status: claimed by opencode@Automation at 2026-10-11T20:14:42Z

**Severity:** minor
**Affected area:** QuickGuide — `lib/features/quickguide/presentation/quick_guide_screen.dart` (`_sendMessage`)
**Reported by:** codebase audit

## Description

`_sendMessage` persists the student message with an `await` and then adds the tutor streaming placeholder with an **unguarded** `setState`:

```dart
{ final memResult = await _getMemory().addUserMessage(text); ... }   // line 116 — async gap (Hive write)
...
setState(() => _messages.add(placeholder));                          // line 129 — no mounted check
```

`QuickGuideScreen` is a pushed route with **no `PopScope`/`WillPopScope`** anywhere in the file, so the user can press back while `ConversationMemory.addUserMessage` (Hive) is in flight. Once the route pops, the `State` is disposed; when the Hive write completes, line 129 runs `setState` on the disposed `State` → `setState() called after dispose()` FlutterError.

The sibling open issue `quick-guide-screen-l10n-lookup-after-async-gap.md` covers the post-await `AppLocalizations.of(context)!` lookups (lines 136/149/198) and explicitly states *"The `setState` calls in the same method are mounted-guarded (lines 138, 166, 182)"* — that claim is **incorrect for line 129**: the placeholder-add `setState` sits between the await at line 116 and the first guarded `setState` at line 138, and has no `mounted` check. (The `_scrollToBottom()` at line 117 is safe — it checks `_scrollController.hasClients`.)

## Steps to reproduce

1. Open the Quick Guide screen (`/quick-guide`).
2. Send a message and immediately press back while `ConversationMemory.addUserMessage` (Hive write) is still in flight.
3. The write completes after the pop → line 129 `setState` on the disposed `State` → FlutterError in the debug console (error surfaced via `FlutterError.onError` in release).

**Expected vs Actual**

- **Expected:** `if (!mounted) return;` (or a mounted check around the `setState`) between the `await` at line 116 and the `setState` at line 129, matching the guards already present at lines 138/166/182.
- **Actual:** unguarded `setState(() => _messages.add(placeholder))` at line 129 after the async gap.

## Code analysis

- `lib/features/quickguide/presentation/quick_guide_screen.dart:116` — `await _getMemory().addUserMessage(text)` (async gap; Hive write).
- `lib/features/quickguide/presentation/quick_guide_screen.dart:119-127` — placeholder `ConversationMessage` constructed after the gap.
- `lib/features/quickguide/presentation/quick_guide_screen.dart:129` — `setState(() => _messages.add(placeholder));` with no `mounted` check.
- `lib/features/quickguide/presentation/quick_guide_screen.dart:138,166,182` — the later `setState`s *are* guarded with `if (mounted)`, showing the guard was intended but missed at 129.
- No `PopScope`/`WillPopScope` in `quick_guide_screen.dart` — the route can be popped freely during the await.

## Suggested approach

Add `if (!mounted) return;` immediately after the `await` at line 116 (before `_scrollToBottom()`/placeholder construction), or guard the `setState` at line 129 with `if (mounted)`. Also correct the sibling issue's claim that all `setState`s in this method are guarded.
