# Onboarding completion buttons leak the dialog route onto the navigation stack

## Severity
Medium-high — on first launch (and from Settings → "show onboarding tour"), pressing Skip or "Get Started" lands on the Dashboard **on top of** the still-live onboarding dialog route; the back button returns to the onboarding dialog, and each repeated completion pushes another Dashboard.

## Affected area
Onboarding — `lib/features/onboarding/presentation/onboarding_dialog.dart` (Skip and Get Started button callbacks); call sites `lib/main.dart:528-532` and `lib/features/settings/presentation/settings_screen.dart` (show-tour action).

## Description
The onboarding UI is shown with `showDialog(barrierDismissible: false, builder: (_) => const OnboardingDialog())`, which pushes a `DialogRoute` onto the root `Navigator`. Both completion buttons do:

```dart
await _completeOnboarding();
if (!context.mounted) return;
Navigator.pushNamed(context, AppRoutes.dashboard);
```

`pushNamed` **pushes** `DashboardScreen` onto the same root navigator — it does not pop the dialog route. `_completeOnboarding()` only writes the onboarding flags; it never pops. Resulting stack after first-launch completion: `[MainScreen, DialogRoute(OnboardingDialog), DashboardScreen]`.

Consequences:
- Pressing back from Dashboard returns to the onboarding dialog (barrierDismissible: false; its only exits are Skip/Get Started, so the user is trapped in a loop).
- Tapping "Get Started" again re-runs `_completeOnboarding()` and pushes **another** Dashboard — the leak compounds.
- The dialog State is still alive, so its page controller/checkbox state persists behind the Dashboard.

(The Android back button while the dialog is showing does dismiss the dialog — but that is not the completion path; the primary completion buttons are broken.)

## Steps to reproduce
1. Fresh install (or clear app data) → first launch shows the onboarding dialog.
2. Tap "Get Started" (or "Skip").
3. Land on Dashboard. Press the Android back button.
4. Observe: the onboarding dialog is still there, in front of the previous screen.
5. Tap "Get Started" again → another Dashboard is stacked; back now cycles Dashboard → Dashboard → dialog.

**Expected vs Actual**

- **Expected:** completing onboarding replaces/dismisses the dialog route, leaving a clean stack (e.g. `[MainScreen, DashboardScreen]`); back from Dashboard behaves normally.
- **Actual:** the dialog route is never popped; Dashboard is pushed on top of it, and back returns to the dialog.

## Code analysis
- `lib/features/onboarding/presentation/onboarding_dialog.dart:130-134` — Skip button: `await _completeOnboarding(); … Navigator.pushNamed(context, AppRoutes.dashboard);` (no pop).
- `lib/features/onboarding/presentation/onboarding_dialog.dart:157-164` — Get Started button: same pattern.
- `lib/features/onboarding/presentation/onboarding_dialog.dart:35-63` — `_completeOnboarding` only calls `service.markCompleted()` / `markDontShowAgain()` and shows a SnackBar on failure; no `Navigator.pop`.
- `lib/main.dart:527-533` — `_handleFirstLaunch` shows the dialog via `showDialog(… barrierDismissible: false)` on the root navigator.
- `lib/features/settings/presentation/settings_screen.dart` (~line 1819) — "show onboarding tour" action uses the same `showDialog`, so the same leak occurs from Settings.

## Suggested approach
Pop the dialog before/instead of pushing, e.g. replace `Navigator.pushNamed(context, AppRoutes.dashboard)` with:
```dart
Navigator.of(context).pop();          // dismiss the DialogRoute
// then navigate from the underlying context, or:
```
or simply `Navigator.pushReplacementNamed(context, AppRoutes.dashboard)` — since the dialog route is the top route when the button is pressed, replacement yields a clean stack. Add a widget test that pumps the dialog, taps "Get Started", and asserts the resulting route stack contains no `DialogRoute` and exactly one Dashboard route.
