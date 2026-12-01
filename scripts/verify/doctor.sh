#!/usr/bin/env bash
set -uo pipefail
source "$(dirname "$0")/lib.sh"
fail=0
for t in git gh orca codex xcodebuild xcrun swift xcodegen swiftlint supabase deno docker gitleaks python3 jq; do
  if command -v "$t" >/dev/null 2>&1; then printf "  ok   %s\n" "$t"; else printf "  MISS %s\n" "$t"; fail=1; fi
done
docker info >/dev/null 2>&1 && echo "  ok   docker daemon" || { echo "  MISS docker daemon (Docker Desktop を起動)"; fail=1; }
xcrun simctl list runtimes | grep -q "iOS" && echo "  ok   iOS simulator runtime" || { echo "  MISS iOS simulator runtime (xcodebuild -downloadPlatform iOS)"; fail=1; }
for t in blender; do command -v "$t" >/dev/null 2>&1 && echo "  ok   ${t}" || echo "  opt  ${t}（E-030 以降で必要）"; done
[ $fail = 0 ] && result doctor PASS || result doctor FAIL "missing tools"
