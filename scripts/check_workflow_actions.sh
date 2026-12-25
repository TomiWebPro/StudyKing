#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# check_workflow_actions.sh
#
# Supply-chain gate for GitHub Actions (#3844): every `uses:` reference in
# .github/workflows must be pinned to a full 40-hex commit SHA, optionally
# with a `# vN` comment. A mutable tag or branch (`@v4`, `@main`) can be
# retagged to run arbitrary code with the workflow token, so a compromised
# action release would execute without any repository change.
#
# Local actions (`uses: ./path`) are allowed. Non-GitHub schemes
# (`docker://image:tag`) are reported as unsupported rather than guessed at.
#
# The scan is line-based: a `uses:` line inside a `run:` block would also be
# flagged (fails closed rather than open).
#
# Usage: bash scripts/check_workflow_actions.sh
# ---------------------------------------------------------------------------
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$HERE")"

cd "$REPO"

echo "=== Workflow action pinning check ==="

if [ ! -d .github/workflows ]; then
  echo "  PASS: no .github/workflows directory."
  exit 0
fi

OFFENDERS=0
CHECKED=0
while IFS= read -r file; do
  while IFS= read -r line; do
    # Strip the key: `- uses: owner/repo@ref` or `uses: owner/repo@ref`.
    ref="${line#*uses:}"
    ref="${ref#"${ref%%[![:space:]]*}"}"   # left-trim
    ref="${ref%%#*}"                       # drop a trailing `# vN` comment
    ref="${ref%"${ref##*[![:space:]]}"}"   # right-trim
    if [ -z "$ref" ]; then
      continue
    fi
    case "$ref" in
      ./*)
        continue
        ;;
      docker://*)
        echo "  FAIL: $file: non-GitHub action not covered by this gate: $ref"
        OFFENDERS=$((OFFENDERS + 1))
        continue
        ;;
    esac
    CHECKED=$((CHECKED + 1))
    if ! [[ "$ref" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)*@[0-9a-fA-F]{40}$ ]]; then
      echo "  FAIL: $file: mutable or malformed action ref: $ref"
      OFFENDERS=$((OFFENDERS + 1))
    fi
  done < <(grep -nE '^[[:space:]]*-?[[:space:]]*uses:' "$file" || true)
done < <(find .github/workflows -maxdepth 1 -type f \( -name '*.yml' -o -name '*.yaml' \) | sort)

if [ "$OFFENDERS" -eq 0 ]; then
  echo "  PASS: $CHECKED action reference(s) pinned to full commit SHAs."
  exit 0
fi

echo "  FAIL: $OFFENDERS action reference(s) are not pinned to a commit SHA."
echo "  Pin with: uses: owner/repo@<40-hex-commit> # vN"
exit 1
