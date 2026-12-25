#!/bin/bash
# Checks scripts/api-break.sh's verdicts against a fake `swift` and a small repository, offline: bash scripts/test-api-break.sh
set -eu
script="$(cd "$(dirname "$0")" && pwd)/api-break.sh"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
mkdir "$work/bin" "$work/repo"
printf '#!/bin/sh\necho "$FAKE_OUT"\nexit "$FAKE_STATUS"\n' > "$work/bin/swift"; chmod +x "$work/bin/swift"
cd "$work/repo"; git init -q
commit() { git -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -q --allow-empty -m "$1"; }
failures=0
check() { # what, wanted exit, swift's exit, swift's words
  got=0; FAKE_OUT="$4" FAKE_STATUS="$3" PATH="$work/bin:$PATH" GITHUB_STEP_SUMMARY=/dev/null bash "$script" > /dev/null || got=$?
  [ "$got" = "$2" ] || { echo "FAIL: $1: exit $got, wanted $2"; failures=$((failures + 1)); }
}
broke="  API breakage: func gone() has been removed"
commit "Breaking: an old one"; git tag v1.2.0; commit "Not Breaking: words (#1)"
check "no break" 0 0 ""
check "a break nobody meant, though one before the release was" 1 1 "$broke"
check "a comparison that failed" 3 3 "error: no such module"
commit "Breaking: drop gone() (#2)"; commit "Fix a button (#3)"
check "a break an earlier merge since the release meant" 0 1 "$broke"
[ "$failures" = 0 ] && echo "api-break.sh: 4 cases pass"
