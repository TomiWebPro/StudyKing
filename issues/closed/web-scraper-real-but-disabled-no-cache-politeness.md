# Web Scraper Real but Disabled: No Cache, No Politeness, No robots.txt
Status: claimed by opencode-agent at 2026-10-12T13:18:45Z

**Severity:** minor
**Affected area:** Ingestion — Web Source Import
**Reported by:** codebase audit

## Description

Closed `web-scraper-upgrade-proper-html-parser` shipped real code
(Readability DOM, charset, `PageMetadata`, cache classes), but prod wiring
disables it: default provider `cache=null`, `politenessDelay=zero` (early-return),
no `robots.txt` handling anywhere.

## Steps to reproduce

1. Import several pages from one host rapidly → no delay, no cache reuse.
2. Grep `robots` → zero hits.

## Expected behavior

Enabled scrape cache (24h TTL), politeness delay + host throttling,
`robots.txt` respect, configurable user-agent.

## Actual behavior

Cache/metrics path dead in prod; static UA `Mozilla/5.0 (compatible; StudyKing/1.0)`.

## Code analysis

- `lib/features/ingestion/services/web_scraper.dart:22,83-112` — zero delay default.
- `lib/features/ingestion/providers/ingestion_providers.dart:68-70` — `cache=null`.
- `lib/features/ingestion/services/page_metadata.dart:1-229` — unused cache classes.
- `lib/core/constants/app_api_config.dart:68` — static UA.
- `lib/features/ingestion/services/document_extractor.dart:379-487` — real DOM strip (done).

## Suggested approach

1. Wire `HiveScrapeCache` default + enable politeness (e.g. 1s/host, configurable).
2. Add `robots.txt` fetch/cache/respect.
3. Settings toggles: cache TTL, politeness, UA; import-job metrics.
