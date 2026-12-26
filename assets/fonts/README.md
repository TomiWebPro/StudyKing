# Bundled fonts

## PDF fallback fonts

These fonts are embedded in exported PDFs (`lib/core/utils/pdf_fonts.dart`)
as Unicode fallbacks: the pdf package's default Helvetica Type1 font only
covers U+0000-U+00FF, so non-Latin subject/topic/badge text would
otherwise render as placeholder boxes (#2000).

| File | Source | License |
|---|---|---|
| `NotoSansArabic-Regular.ttf` | Noto Sans Arabic (Google) | SIL Open Font License 1.1 (`OFL.txt`) |
| `DroidSansFallbackFull.ttf` | Droid Sans Fallback (Google/Android) | Apache License 2.0 (`Apache-2.0.txt`) |

Latin text keeps using the pdf package's built-in Helvetica, so
Latin-only documents are unchanged.

## Interface fonts

Used by the experimental 1999 interface (`docs/core/experimental_1999_ui.md`)
and declared under `fonts:` in `pubspec.yaml`. The standard interface does
not use them.

| File | Source | License |
|---|---|---|
| `BodoniModa-400.ttf`, `BodoniModa-600.ttf` | Bodoni Moda (The Bodoni Moda Project Authors) | SIL Open Font License 1.1 (`OFL-BodoniModa.txt`) |
| `NotoSerifText.ttf` | Noto Serif SC 2.002 (Adobe, Google), Latin subset, weight axis kept | SIL Open Font License 1.1 (`OFL-NotoSerif.txt`) |
| `NotoSerifHans.ttf` | Noto Serif SC 2.02 (Adobe, Google), 3,863 characters, weight axis kept, cut by `tool/cjk_cut` | SIL Open Font License 1.1 (`OFL-NotoSerif.txt`) |

`NotoSerifHans.ttf` is not declared in `pubspec.yaml`: it is 2.5 MB, and only
needed when the interface is in Chinese. `R99Han` reads it then. It holds the
characters of `tool/cjk_cut/characters.txt`: the first level of GB 2312 and
everything `lib/l10n/app_zh.arb` uses. Rarer characters, in what a student
writes for example, come from the device. To cut it again, with a `NotoSerifSC`
file that has a weight axis:

```sh
dart tool/cjk_cut/bin/cut.dart NotoSerifSC-VF.ttf tool/cjk_cut/characters.txt assets/fonts/NotoSerifHans.ttf
```

Used by the experimental 2077 interface (`docs/core/experimental_2077_ui.md`):

| File | Source | License |
|---|---|---|
| `N77Cut-500.ttf`, `N77Cut-700.ttf` | drawn for StudyKing by `tool/n77_type` | that of this repository |
