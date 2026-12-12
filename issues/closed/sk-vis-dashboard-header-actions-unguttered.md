# Dashboard app-bar actions sit flush to the screen edge while the title keeps a responsive gutter

Status: claimed by codex-study at 2026-12-12T10:39:34Z
Shard: dashboard
Screenshots:
- build/screenshots/20261212-061623-4fbea8b7/dashboard_screen_en_768_light.png (768px tablet)
- build/screenshots/20261212-061623-4fbea8b7/dashboard_screen_es_768_light.png (768px tablet, es)
- build/screenshots/20261212-061623-4fbea8b7/dashboard_screen_en_800_light.png (800px tablet)
Source:
- lib/core/widgets/screen_app_bar.dart (ScreenAppBar, ~lines 26-38)
- lib/features/dashboard/presentation/widgets/dashboard_header.dart (DashboardHeader, ~lines 33-49)
- lib/core/utils/responsive.dart (ResponsiveUtils.screenPadding, ~lines 84-96; dashboardMaxWidth = 1120, ~line 37)

## Current
Below the dashboard's 1120px content width `inset` is 0, so `titleSpacing` falls back to `screenPadding.left` (24dp at the 768/800 md breakpoint, 12dp on xs) while `actionsPadding` is `EdgeInsetsDirectional.only(end: inset)` = 0dp. The title therefore starts 24dp from the leading edge but the last action `IconButton`'s 48dp hit box ends exactly at the screen edge (its icon ~12dp from it), i.e. 24dp outside the content gutter used by the body below. At 1200px+ both sides use `inset` (40dp at 1200) and the header is symmetric, so the defect only shows on phone/tablet widths.

## Proposed
Widget-level fix in `ScreenAppBar`: derive one effective side inset and use it for both slots, e.g.

```dart
final side = math.max(inset, ResponsiveUtils.screenPadding(context).left);
return AppBar(
  titleSpacing: side,
  actionsPadding: EdgeInsetsDirectional.only(end: side),
  ...
);
```

This keeps the centered behavior at ≥1120px unchanged and aligns the actions with the title and body content below. If a flush-right action is intentional at tablet widths, the title should drop to the same 0 inset instead - but one gutter should win.

## Acceptance
- [ ] Phone 375px: the action (overflow menu) hit box ends at the same gutter as the title, and nothing is clipped
- [ ] Desktop 1200px+: title and actions keep the current centered gutter (40dp at 1200 with a 1120px max width) - no visual regression in en/es or light/dark
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (hand-written fakes, i18n rules)
