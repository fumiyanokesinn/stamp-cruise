#!/usr/bin/env bash
set -uo pipefail
source "$(dirname "$0")/lib.sh"
cd "$ROOT"
need gitleaks static
gitleaks git --no-banner --redact . 2>&1 | tail -5; [ "${PIPESTATUS[0]}" = 0 ] || result static FAIL "gitleaks (履歴)"
gitleaks dir --no-banner --redact . 2>&1 | tail -5; [ "${PIPESTATUS[0]}" = 0 ] || result static FAIL "gitleaks (作業ツリー)"
if [ -d ios ] && ls ios/**/*.swift ios/*/*.swift >/dev/null 2>&1; then
  swiftlint lint --quiet --strict ios || result static FAIL "swiftlint"
fi
"$ROOT/scripts/verify/harness-selftest.sh" || result static FAIL "harness self-test"
python3 "$ROOT/scripts/verify/features-guard.py" "${FEATURES_BASE:-origin/main}" || result static FAIL "features.json の改変"
result static PASS
