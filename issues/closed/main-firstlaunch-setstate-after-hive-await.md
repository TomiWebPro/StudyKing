# MainScreen first-launch check calls setState after await inside a stale mounted guard

Status: claimed by issue-fixer@Automation:2484252 at 2026-10-12T20:02:20Z
**Severity:** trivial
**Affected area:** Shell — `lib/main.dart` (`_MainScreenState._handleFirstLaunch`)
**Reported by:** inline finder pass (convention scan: setState-after-await without mounted guard)

## Description

`_handleFirstLaunch` checks `if (mounted)` (main.dart:535) **before**
`await Hive.openBox(HiveBoxNames.settings)` (536), then calls
`setState(() => _showApiKeyBanner = true)` (545) **after** the await.
If the `MainScreen` State is disposed during the box open (root route
replaced during startup), `setState` runs on the disposed State.

Low practical risk: `Hive.openBox` on an already-open box completes in
a microtask, so the window is tiny — but the pattern violates the
codebase convention (guard after every await that precedes a
`setState`, as done in `tutor_screen.dart`).

## Code analysis

- `lib/main.dart:523-559` — `_handleFirstLaunch`: mounted guard (535)
  precedes the await (536); `setState` (545) follows it unguarded.
- The later awaits (549-555) are correctly guarded with fresh
  `if (mounted)` checks after each await.

## Suggested approach

Move the `mounted` check to immediately before the `setState` (or add
`if (!mounted) return;` after the await), matching the pattern used
elsewhere. Widget test: dispose `MainScreen` while the box open is in
flight; assert no FlutterError.
