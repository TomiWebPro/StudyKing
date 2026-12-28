#!/usr/bin/env python3
"""Deprecated one-shot generator, kept only as a compatibility shim.

The per-key l10n tests are generated from the ARB by
scripts/l10n_test_coverage.py, which also provides the --check gate used by
scripts/check_i18n_coverage.sh. Running this file regenerates the key tests
(idempotent: it produces no new content once they are in sync).
"""

import runpy
import sys

print("gen_test.py is deprecated; use scripts/l10n_test_coverage.py --write")
sys.argv = ["scripts/l10n_test_coverage.py", "--write"]
runpy.run_path("scripts/l10n_test_coverage.py", run_name="__main__")
