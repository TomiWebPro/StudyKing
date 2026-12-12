# OOXML archive part ordering: lexicographic filename sort scrambles sheet/slide order for 10+ parts

Status: claimed by studyking-fixer at 2026-10-13T07:40:22Z
**Severity:** minor (latent — deterministic for any deck/spreadsheet with ≥10 parts)
**Affected area:** Ingestion — `DocumentExtractor` ZIP extraction for `.pptx` / `.xlsx`
**Reported by:** inline finder pass (sk-fixer run)

## Description

`DocumentExtractor._extractPptx` and `_extractXlsx` collect the
archive's part files and re-sort them **by filename string**:

```dart
final sheetFiles = archive.files
    .where((f) => f.name.startsWith('xl/worksheets/sheet') && f.name.endsWith('.xml'))
    .toList()
  ..sort((a, b) => a.name.compareTo(b.name));   // document_extractor.dart:884

final slideFiles = archive.files
    .where((f) => f.name.startsWith('ppt/slides/slide') && f.name.endsWith('.xml'))
    .toList()
  ..sort((a, b) => a.name.compareTo(b.name));   // document_extractor.dart:958
```

String comparison is lexicographic, so `slide10.xml` sorts **before**
`slide2.xml` (`'1' < '2'`). For archives with 10 or more parts the
parts are processed out of their intended order:

- PPTX: slide texts are appended to the output buffer in sort order,
  so a 12-slide deck extracts as slide 1, 10, 11, 12, 2, 3, …
- XLSX: worksheet rows are written in sort order, so sheet 10's rows
  appear between sheet 1's and sheet 2's.

The sort also destroys whatever order the ZIP central directory
preserves, so even correctly-ordered real-world files are scrambled
once they cross the 10-part threshold.

## Steps to reproduce

1. Build a `.pptx` ZIP containing `ppt/slides/slide1.xml` …
   `ppt/slides/slide12.xml`, each slide holding a distinct marker
   (e.g. `<a:t>SLIDE-1</a:t>` … `<a:t>SLIDE-12</a:t>`).
2. Run `DocumentExtractor.extractText(rawContent: 'file://…deck.pptx',
   sourceType: SourceType.document)`.
3. Inspect the returned `ExtractionResult.text`.

Expected: markers appear in order `SLIDE-1, SLIDE-2, …, SLIDE-12`.
Actual: markers appear as `SLIDE-1, SLIDE-10, SLIDE-11, SLIDE-12,
SLIDE-2, SLIDE-3, …` (same defect for `sheet1.xml`…`sheet12.xml`
in `.xlsx`).

## Code analysis

- `lib/features/ingestion/services/document_extractor.dart:881-884` —
  XLSX worksheet sort.
- `lib/features/ingestion/services/document_extractor.dart:955-958` —
  PPTX slide sort.
- Both consumers emit output in list order (`buffer.writeln(text)` per
  part), so the scrambled order leaks directly into the extracted text
  and into the `SourceChunk` pages derived from it.

## Suggested approach

Sort by the trailing number in the part name (numeric-aware
comparator), falling back to the plain string comparison when a name
has no trailing number or both numbers are equal. A part name like
`ppt/slides/slide10.xml` yields trailing number `10`, giving the
intended 1, 2, …, 9, 10, 11, 12 order.
