#!/bin/bash
# Check that every PNG in test/goldens/ (widgets/ and screens/) is produced by
# at least one golden test variant (#2314).
#
# Golden PNGs are untracked local artifacts (see test/goldens/.gitignore),
# regenerated with `flutter test --update-goldens`. When a golden test is
# renamed or removed, its old PNGs stay on disk forever and silently rot. This
# script re-renders every golden test variant in export mode
# (STUDYKING_SCREENSHOT_OUTPUT) into a temp dir and diffs the produced
# filenames against the PNGs on disk. It never deletes anything.
#
# Usage: ./scripts/check_orphan_goldens.sh [goldens-dir] [export-dir]
#   goldens-dir defaults to test/goldens (e.g. pass another checkout's dir to
#   audit its local artifacts without touching it).
#   export-dir reuses an existing export run instead of re-rendering.
# Exit code 1 when orphaned PNGs are found.

set -euo pipefail

GOLDENS_DIR="${1:-test/goldens}"
EXPORT_DIR="${2:-}"

if [ ! -d "$GOLDENS_DIR" ] ||
  [ -z "$(find "$GOLDENS_DIR" -name '*.png' -print -quit)" ]; then
  echo "No golden PNGs in $GOLDENS_DIR - nothing to check."
  exit 0
fi

if ! command -v flutter >/dev/null 2>&1; then
  echo "ERROR: flutter is required to re-render the golden variants."
  exit 1
fi

if [ -z "$EXPORT_DIR" ]; then
  EXPORT_DIR=$(mktemp -d)
  trap 'rm -rf "$EXPORT_DIR"' EXIT

  echo "Re-rendering golden test variants (this takes a few minutes)..."
  mapfile -t GOLDEN_TESTS < <(
    {
      find test -name '*_golden_test.dart'
      for extra in \
        test/features/screen_golden_matrix_test.dart \
        test/features/languages_screens_test.dart \
        test/features/r99_screens_test.dart \
        test/features/n77_screens_test.dart \
        test/core/theme/r99_controls_test.dart; do
        [ -f "$extra" ] && echo "$extra"
      done
    } | sort -u
  )
  STUDYKING_SCREENSHOT_OUTPUT="$EXPORT_DIR" flutter test "${GOLDEN_TESTS[@]}"
else
  echo "Reusing export dir $EXPORT_DIR (skipping re-render)."
fi

ORPHANS=$(comm -23 \
  <(cd "$GOLDENS_DIR" && find . -name '*.png' -printf '%P\n' | sort) \
  <(cd "$EXPORT_DIR" && find . -name '*.png' -printf '%P\n' | sort))

if [ -n "$ORPHANS" ]; then
  echo ""
  echo "ERROR: $(echo "$ORPHANS" | wc -l) orphaned golden PNG(s) in $GOLDENS_DIR:"
  while IFS= read -r orphan; do
    echo "  $orphan"
  done <<< "$ORPHANS"
  echo ""
  echo "These files are produced by no test variant. Delete them, or if the"
  echo "variant is meant to exist, add its golden test back."
  exit 1
fi

echo "OK: every PNG in $GOLDENS_DIR is produced by a golden test variant."
