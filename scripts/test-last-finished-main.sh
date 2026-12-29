#!/bin/sh
# Checks scripts/last-finished-main.sh against a fake `gh` and a small repository, offline: sh scripts/test-last-finished-main.sh
set -eu
script="$(cd "$(dirname "$0")" && pwd)/last-finished-main.sh"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
mkdir "$work/bin" "$work/repo"
# The fake answers as the real call does: every completed run, newest first, through the script's own --jq.
cat > "$work/bin/gh" <<'GH'
#!/bin/sh
[ "$FAKE_RUNS" = fail ] && exit 1
while [ "$1" != --jq ]; do shift; done
printf '%s' "$FAKE_RUNS" | jq -r "$2"
GH
chmod +x "$work/bin/gh"; cd "$work/repo"; git init -q
commit() { git -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -q --allow-empty -m "$1"; git rev-parse HEAD; }
a="$(commit a)"; b="$(commit b)"; c="$(commit c)"; d="$(commit d)"
runs() { # sha conclusion ...
  out=""; while [ $# -gt 0 ]; do out="$out${out:+,}{\"head_sha\":\"$1\",\"conclusion\":\"$2\"}"; shift 2; done; echo "{\"workflow_runs\":[$out]}"
}
failures=0
check() { # what, wanted, the pushed commit, the runs
  got="$(FAKE_RUNS="$4" PATH="$work/bin:$PATH" GITHUB_REPOSITORY=o/r GITHUB_SHA="$3" sh "$script" || echo none)"
  [ "$got" = "$2" ] || { echo "FAIL: $1: got $got, wanted $2"; failures=$((failures + 1)); }
}
check "a replaced commit is skipped" "$a" "$c" "$(runs "$b" cancelled "$a" success)"
check "a red run may have stopped before some jobs ran" "$a" "$c" "$(runs "$b" failure "$a" success)"
check "a rerun of an older commit ignores newer ones and itself" "$a" "$b" "$(runs "$d" success "$b" failure "$a" success)"
check "a commit that is not here is skipped" "$a" "$c" "$(runs 0123456789012345678901234567890123456789 success "$a" success)"
check "nothing finished" none "$c" "$(runs "$b" cancelled)"
check "GitHub can't be read" none "$c" fail
[ "$failures" = 0 ] && echo "last-finished-main: ok"
exit "$failures"
