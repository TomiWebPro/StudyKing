# `LessonBlockCard._showSlideFullScreenDialog` leaks a `PageController` (never disposed)
Status: claimed by ling-opencode at 2026-10-12T05:16:14Z

**Severity:** minor
**Affected area:** Lessons — `lib/features/lessons/presentation/widgets/lesson_block_card.dart`
**Reported by:** codebase audit

## Description

`_showSlideFullScreenDialog` creates a `PageController` and pushes it into a `PageRouteBuilder`-based fullscreen route, but nothing ever disposes it:

```dart
void _showSlideFullScreenDialog(BuildContext context) {
  final l10n = AppLocalizations.of(context)!;
  final blocks = widget.allBlocks ?? [widget.block];
  final startIndex = widget.blockIndex ?? 0;
  final pageController = PageController(initialPage: startIndex);   // line 154

  Navigator.of(context).push(
    PageRouteBuilder(
      pageBuilder: (ctx, animation, secondaryAnimation) => Scaffold(
        ... PageView.builder(controller: pageController, ...) ...
```

The route is a raw `PageRouteBuilder` (no `StatefulWidget` wrapper), so there is no `dispose()` to call `pageController.dispose()`. Every open/close of the slide fullscreen view leaks a `PageController` — each holding a `ScrollPosition` with metrics listeners and viewport extents. Repeatedly opening slide view accumulates leaked controllers (a genuine resource bug; the rest of the codebase disposes its controllers in `dispose()`).

## Steps to reproduce

1. Open a lesson with slide blocks.
2. Tap a slide to open fullscreen view; close it.
3. Repeat several times; profile allocations / listen to `PageController` disposal (never called).

**Expected vs Actual**

- **Expected:** the `PageController` is disposed when the fullscreen route is popped (e.g. the route content is a small `StatefulWidget` whose `dispose()` calls `pageController.dispose()`, or `Navigator.push(...).whenComplete(...)` disposes it).
- **Actual:** the controller is never disposed — leaked per fullscreen open.

## Code analysis

- `lib/features/lessons/presentation/widgets/lesson_block_card.dart:150-158` — `_showSlideFullScreenDialog`: `PageController` created at line 154, captured by the pushed `PageRouteBuilder` page, never disposed anywhere in the file.

## Suggested approach

Wrap the fullscreen page in a lightweight `StatefulWidget` (e.g. `_SlideFullScreenView` with a `final PageController controller;` field) and dispose it in its `dispose()`, or dispose via `Navigator.of(context).push(...).whenComplete(() => pageController.dispose())`. Note `PageController` may already have a client when the route is torn down, so dispose after the route is popped, not before the `PageView` is built.
