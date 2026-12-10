# StudyKing website

Marketing site for StudyKing. Static HTML, CSS and vanilla JS - no build step, no dependencies, no tracking. Open it, or serve it locally.

## Run it

```bash
# simplest: open the file
start index.html        # Windows
open index.html         # macOS
xdg-open index.html     # Linux

# or serve it (recommended, matches production paths)
python -m http.server 8080
# then visit http://localhost:8080
```

## Structure

```
website/
  index.html        all page content and the SVG icon sprite
  css/styles.css    design tokens, layout, components, responsive rules
  js/main.js        every interactive widget (calculator, demos, toggles)
  README.md         this file
```

## Sections

| # | Section | Interactive widget |
|---|---------|--------------------|
| 01 | Cost | Tutoring cost calculator with sliders |
| 02 | Targeted education | Syllabus upload / generate demo |
| 03 | Tracking | Live-ish progress dashboard: rings, topic bars, heatmap |
| 04 | Nudges | Notification phone demo + learning profile + late-night toggle |
| 05 | Memory | Forgetting-curve comparison + mastery-threshold review queue |
| 06 | Built to last | Chat-vs-StudyKing toggle with a persistent library |
| 07 | Sovereignty | Provider picker, API-key field, data-flow breakdown |

## Editing

- **Copy and numbers** live directly in `index.html`.
- **Sources** for the cost figures are linked in the footnote under the calculator:
  - Chen (2026), *The Returns to Private Tutoring Centers*, Annenberg Institute at Brown University - annual spend, hourly rate, hours/week, chain-center pricing.
  - EdChoice-Morning Consult (2025) - parent willingness to pay.
  - Wiingy (2025) - average rates by subject.
- **Colors and type** are CSS custom properties at the top of `css/styles.css` (`--gold`, `--mint`, `--bg`, fonts, radii).
- **Icons** are inline SVG symbols in the sprite at the top of `index.html`; reference them with `<svg><use href="#i-name"/></svg>`.
- **Calculator defaults** are the `value` attributes of the range inputs in `index.html`. There is no hardcoded StudyKing price: the last slider is "your StudyKing + AI spend / month", so the comparison stays honest while pricing is undecided.

## Placeholders to replace

- GitHub links point to `https://github.com/TomiWebPro/StudyKing` (header, hero, final CTA, footer). Update them if the repo lives elsewhere.
- No product screenshots are used - the app UI in the hero and demos is built in HTML/CSS so it stays sharp at any size and never goes stale.

## Notes

- Fully responsive; respects `prefers-reduced-motion`.
- No external assets except the Google Fonts stylesheet (Instrument Serif + Inter), with system fallbacks if it is blocked.
- All demo data is fictional and lives in `js/main.js`.
