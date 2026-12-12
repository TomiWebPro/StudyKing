# Spanish copy mixes tú and usted address forms inside the same widgets

Status: claimed by codex-vis-fixes at 2026-12-12T01:19:47Z
Shard: widgets
Screenshots:
- build/screenshots/20261211-114052-2ae33312/tutor_screen_es_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/mentor_screen_es_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/dashboard_screen_es_375_light.png (375px phone)
- build/screenshots/20261211-114052-2ae33312/practice_screen_es_375_light.png (375px phone)
Source:
- lib/core/widgets/conversation_input.dart (ConversationInput, hint row ~line 206)
- lib/l10n/app_es.arb (sendHint line 4928, typeYourMessage line 2390, askMentorAnything line 2402, addSubjectFirst line 5062, topicFocus line 235, weakAreas line 243)
- lib/features/dashboard/presentation/widgets/empty_dashboard_checklist.dart (checklist card titles)
- lib/features/practice/presentation/widgets/practice_mode_grid.dart (mode card labels, ~lines 138-149)

## Current
In `es`, the shared `ConversationInput` (used by both tutor and mentor) mixes address forms inside one widget: the placeholder and speaker label are formal *usted* ("Escriba su mensaje...", "Pregúntele a su mentor...", "Usted"), while the shortcut hint right below the field is informal *tú*: "Presiona Enter para enviar, Ctrl+Enter para nueva línea" (visible in `tutor_screen_es_375_light.png`; the mentor PNG shows the formal placeholder of the same widget). English is register-neutral ("Type your message..." / "Press Enter to send..."), so the clash only appears in `es`.

The same mix repeats on other screens: the dashboard Getting Started checklist uses infinitives for three cards ("Agregar Materia", "Subir Material de Estudio", "Comenzar a Practicar") but a *usted* imperative for the fourth ("Programe una Sesión con el Tutor de IA"), while the helper text on practice is informal *tú* ("Añade una materia primero para empezar a practicar") even though most instructional strings elsewhere are *usted* ("Agregue...", "Seleccione...", "Toque...", "Escriba..."). This is a copy/consistency defect, not a fixture artifact: all cited strings are static l10n values rendered identically in the en and es goldens.

## Proposed
Pick one address form for instructional copy and apply it everywhere. Recommended: *usted*, because it already dominates the es catalog (e.g. "Escriba su mensaje...", "Agregue materias...", "Seleccione...", "Toque...", "Configure..."). Convert the informal strings, e.g.:
- `sendHint`: "Presione Enter para enviar, Ctrl+Enter para nueva línea"
- `addSubjectFirst`: "Agregue una materia primero para empezar a practicar"
- "Toca para expandir/colapsar" -> "Toque para expandir/colapsar"
- "Añade y organiza tus materias y temas" -> "Agregue y organice sus materias y temas"
- "Añade un comentario (opcional)" -> "Agregue un comentario (opcional)"
- Getting Started checklist titles: use one style (all infinitives or all *usted* imperatives).

Keep short button labels as infinitives ("Guardar", "Cancelar") if that is the existing convention; the point is that sentences/descriptions in the same surface must not switch between tú and usted. Scope: widget-level for `ConversationInput`, string-level for the ARB catalog; no layout change.

## Acceptance
- [ ] Phone 375px: the tutor and mentor es composers show a single address form (placeholder + shortcut hint agree), and no es widget mixes "tú" and "usted" imperatives.
- [ ] Desktop 1200px+: same strings at desktop widths; `en` copy is unchanged.
- [ ] No `flutter analyze` warnings; affected golden + widget tests pass
- [ ] Follows AGENTS.md (Riverpod overrides, hand-written fakes, i18n rules)
