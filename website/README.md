# StudyKing marketing site

Astro static build with Alpine.js widgets and custom CSS. Source lives in `website/src`; production output is generated in `website/dist`. Do not edit `dist` by hand.

## Commands

Run from `website/`:

- `npm install`
- `npm run dev` — source preview with hot reload.
- `npm run build` — production build into `website/dist`.
- `npm run preview` — serve the built `dist` locally, default `http://127.0.0.1:4321/`.
- `npm run check` — Astro diagnostics.
- `npm run test:layout` — code-based regression test (1409 checks): serves `dist` and, after every single interaction step, asserts all section tops + document height are pixel-identical and nothing overflows, at 1440/1024/768/390/320. Covers all disclosures open+close, tour, mobile menu, every cost slider min/max, memory thresholds+modes, tracking ranges+topics, nudges cycle+late, lasting tabs, provider chips, planner tabs+generation, full lesson path per subject (card top anchored, sections above unmoved), and nav-vs-page order.

## Structure

- `src/pages/index.astro` — page composition.
- `src/layouts/Base.astro` — metadata, global CSS/JS entry, skip link, Alpine bootstrap.
- `src/components/<area>.astro` — one file per page area: header, hero, planner, materials, cost, knows-you, lesson, tracking, nudges, memory, lasting, sovereignty, mission, FAQ, footer.
- `src/components/widgets/` — shared UI: brand, section head, tabs/choice markup, disclosures, rings, icons.
- `src/scripts/app.js` — registers Alpine state with `Alpine.data(...)`.
- `src/scripts/areas/` — one Alpine factory per interactive area: nav, planner, cost, lesson, tracking, nudges, memory, providers, tour.
- `src/scripts/widgets/choice.js` — shared single-selection state for tabs/chips.
- `src/scripts/data/lessons.js` — scripted lesson content.
- `src/styles/global.css` — single CSS entry; imports tokens, layout, widgets, per-area files, then responsive rules.
- `public/assets/` — static source assets; copied to `dist/assets` on build.
- `dist/` — generated only: HTML, hashed JS bundle, inlined CSS, copied assets.

## Layout invariant

Dynamic content must never pull anything outside its own widget. Popups and disclosures (plan result, cost breakdown, evidence, FAQ, tour, mobile menu) float over the page instead of pushing it. The lesson card is the exception: its top stays anchored and growth pushes the card bottom — and later content — downward.

## Deployment

1. `npm run build`
2. Serve `website/dist` at the domain root over HTTPS.
3. Review deployment: `tailscale serve --https=9443 --set-path / /home/tomi/StudyKing/website/dist`
4. Review URL: `https://automation.tail7a6374.ts.net:9443/`

Do not serve the repository root or Flutter project. If redistributing the site as an archive, include the repository `LICENSE` alongside `dist`.

## Content and assets

- The plan builder starts from an idea and also demonstrates a sample upload. Sample plans use local templates. The site does not read files, request keys or contact an AI service.
- The ingestion section lists accepted in-app sources and the extract/structure/ask/schedule pipeline; the page itself uploads nothing.
- Calculator math: annual cost is hours per week × weeks × hourly rate. AI hourly estimate is `(input count × input rate + output count × output rate) / 1,000,000`. Rates are hypothetical USD samples; StudyKing charges zero.
- Retention curves are fixed illustrative examples, not measured outcomes. The review queue keeps at-risk topics below 50% mastery independent of the skip threshold. The threshold slider runs 50–95; raising it adds review, not risk.
- Lessons are scripted branches with a simulated next-day review. The four tour images are WebP exports of Flutter visual tests with sample data.
- Plus Jakarta Sans is distributed under `assets/OFL.txt`.

## Smoke checks

- `npm run build` succeeds; serve `dist`, not `src`.
- At 320/390/760/1000/1440 check default, expanded, generated-plan and answered-lesson states for zero horizontal overflow.
- Generate plans from topic buttons, a typed goal and the example upload. Switching tabs or building a plan must not resize the builder or document.
- Answer lessons through support, review and restart. The card, feedback and next action must not clip or shift later content.
- Toggle Cramming/StudyKing and move the threshold from 50 to 95. Risk stays at two topics; review grows as the bar rises.
- Change tracking ranges/topics, cycle notifications, toggle late mode, switch library tabs, select each provider, open the menu and tour, and use Escape/backdrop to close.
- Check token math at the annual defaults ($3,240.00 tutor, $552.96 AI) and the maximums ($104,000.00 tutor, $865,800.00 AI at 10M tokens, top rates, 50% cached).
- Open evidence and FAQ disclosures. Their overlays must not change document height or clip inside the viewport. The token-cost disclosure drops down over the content below instead, so the live totals stay visible while dragging.
