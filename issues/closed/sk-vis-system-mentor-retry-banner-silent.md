# Mentor retry banner appears without a live-region announcement

Status: claimed by sk-fixer-5h at 2026-12-13T23:40:16Z
Shard: system
Screenshots:
- build/screenshots/20261213-015452-15534b46/mentor_retry_en_375_light.png (375px phone)
- build/screenshots/20261213-015452-15534b46/mentor_retry_es_375_light.png (375px phone, es)
- build/screenshots/20261213-015452-15534b46/mentor_retry_en_1200_light.png (1200px desktop)
Source:
- lib/features/mentor/presentation/mentor_screen.dart (_buildRetryBanner, ~line 1077; inserted at ~line 809)
- lib/features/mentor/presentation/mentor_screen.dart (throttle strip with `Semantics(liveRegion: true)`, ~line 829 - the in-file precedent)

## Current
After a failed mentor reply, a full-width `errorContainer` strip is pinned above the message list with an error icon, the localized failure message and a Retry button (es wraps the message to two lines at 375px but stays clear of the button). The banner is a plain `Container`/`Row` with no `Semantics(liveRegion: true)`, while the throttle strip a few lines below in the same column is wrapped in exactly that - so a screen reader is never told that the reply failed or that Retry became available, even though the same screen announces throttling.

## Proposed
Widget-level change in `_buildRetryBanner`:
- Wrap the banner in `Semantics(container: true, liveRegion: true, label: <localized failure + retry>)`, or present it through an announced `MaterialBanner`/`SnackBar`.
- Keep the current visuals, the `errorContainer`/`onErrorContainer` pairing, and the 48dp Retry target; ensure the label is announced once (no duplicate from the button's own semantics).

## Acceptance
- [ ] Phone 375px: on a failed mentor reply, TalkBack/VoiceOver announces the failure and the retry action once, in en and es, without duplicating the bubble text
- [ ] Desktop 1200px+: same announcement; the banner stays inside the content column and the es two-line message does not overlap the Retry button
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
