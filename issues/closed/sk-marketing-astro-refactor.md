# Marketing site: Astro component split + Alpine widgets

Status: claimed by opencode@tomi at 2026-12-12T07:17:48Z
Direct user follow-up on `website/`:

- Some states still overflow (long generated plans, lesson feedback, open disclosures).
- Some widgets reserve too much blank space in their collapsed/default state (lesson card, plan pane).
- Split the single `index.html`, `styles.css` and `main.js` into per-area files.
- Refactor repeated widgets (tabs, disclosures, panels, pills, section heads, phone frame) instead of bespoke markup/CSS/JS per section.
- Use established dependencies instead of hand-rolled widget plumbing; the current code is hard to debug.

Plan: migrate to Astro (components per page area, shared widget components), Alpine.js for declarative widget state, split CSS into per-area files imported by one global entry. Build to `website/dist` and point the Tailscale review URL at the build. Fix overflow by sizing widgets to their real content (no clipping, no forced scroll), and remove dead space by filling reserved areas with meaningful default content (instruction + disabled next action) rather than empty boxes.

Acceptance:

- `npm run build` succeeds; `website/dist` renders identically to the current design.
- Every page area lives in its own component file; shared widgets are components/Alpine factories.
- No element overflows its container at 320/390/760/1000/1440 in default, expanded, generated-plan and answered-lesson states.
- Default states have no oversized empty regions; detail views never push later sections down.
- README documents the new structure, commands and deployment path.
