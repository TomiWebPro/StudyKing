# StudyKing issues live on GitHub

**GitHub Issues is the single source of truth:**
`TomiWebPro/StudyKing` — https://github.com/TomiWebPro/StudyKing/issues

All work (find, claim, fix, close) happens there with `gh`:

- List: `gh issue list --repo TomiWebPro/StudyKing`
- View: `gh issue view <n> --repo TomiWebPro/StudyKing`
- Claim (before editing any code, one issue per run): check no assignee /
  no `claimed` label, then
  `gh issue edit <n> --repo TomiWebPro/StudyKing --add-assignee @me --add-label claimed`
  and comment `Claimed by <owner>`.
- Release: `gh issue edit <n> --repo TomiWebPro/StudyKing --remove-assignee @me --remove-label claimed`
- Close (only after the fix is verified): remove assignee/`claimed`, then
  `gh issue close <n> --repo TomiWebPro/StudyKing --comment "<evidence>"`
- File new issues (search first so nothing is re-filed):
  `gh issue list --search "<keywords>" --state all --repo TomiWebPro/StudyKing`
  `gh issue create --repo TomiWebPro/StudyKing --title "<title>" --body-file <file>`

## What happened to the local files (2026-12-14 migration)

- The 100 files that were in `issues/open/` were migrated to GitHub issues
  #205–304 (label `migrated-local`; the 24 that were claimed locally also
  carry the `claimed` label and a claim comment naming the previous owner).
  The local `issues/open/*.md` files were then deleted. Do not recreate them.
- `issues/closed/` was NOT migrated: it stays on disk purely as
  a pre-migration archive. It is not a source of truth, nothing new may be
  added to it, and finders must dedupe against GitHub (open + closed), not
  against this folder.
- The retired local claim script, issue loop and service have been removed.
  Attach visual evidence to GitHub issues. Keep generated files under `build/`.
- Stray finder logs (`issues/find-*.md`, root `finder_*.md`) were removed
  as cleanup on 2026-12-14.
