# Marketing site layout and review-queue audit

Status: claimed by opencode@tomi at 2026-12-12T07:10:47Z
Direct user request on `website/`. Scope:

- Expandable disclosures (token costs, spacing evidence, FAQ) must be local: opening one must not move later sections down.
- Widgets whose content changes (lesson card, library tabs, builder tabs and plan, notification card, review queue) must keep one size.
- Anchor navigation must land flush under the fixed header, with no leftover top gap.
- The review queue must not turn "higher mastery bar" into "more topics at risk". Risk belongs to mastery (under 50%), independent of the filter.
- Expand "Bring your own materials, too." into concrete inputs (lecture recording, YouTube, course site/docs, textbook, slides/notes/spreadsheets, photos of notes) and promote the extract → structure → ask → schedule pipeline.
- Remove the hero "Try a lesson" CTA because there is no web app to try; keep the scripted demo section.

Verification: live DOM measurements at 1440/1000/800/390/320 px, plus screenshots.

## Verification (live)

Review URL: https://automation.tail7a6374.ts.net:9443/ (Tailscale Serve maps it to `/home/tomi/StudyKing/website`; no build step).

Measured in Chrome on the served page:

- Disclosures (token costs, spacing evidence, two FAQ): opening changes document height by 0 px at 1440, 1000, 800, 390 and 320 px. Four-screen tour opens as a modal with 0 px page delta.
- Anchor links (`#targeted`, `#cost`, `#tracking`, `#nudges`, `#memory`, `#sovereignty`): first content lands 26 px under the fixed header at every width (22 px at 320 px).
- Builder: 427 px at 1440, 427 at 1000, 797 at 800, 844 at 390, 861 at 320; unchanged across both tabs and before/after generating a plan.
- Lesson card: 590 / 590 / 620 / 630 / 740 px at 1440 / 951 / 760 / 390 / 320; unchanged across all three subjects and every branch/feedback state.
- Library tabs: 339/339 desktop, 423/423 mobile. Notification card: 232 px for all three samples and late mode. Review card: 611 px at every threshold.
- Review queue: threshold 50 → 2 to review, 70 → 4, 95 → 8; at-risk count stays 2 at all three. Slider minimum is 50, so skipped topics never overlap the under-50% band.
- Hero "Try a lesson" CTA removed; scripted demo section kept. Ingestion block renders six source cards plus the extract/structure/ask/schedule strip.
- HTML parses without mismatched tags; every internal anchor and SVG symbol resolves; every referenced asset exists.
