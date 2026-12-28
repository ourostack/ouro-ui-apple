#!/bin/sh
# CI only: a shard's runner failed (scripts/ci-ui-infra.sh), or its simulator never started (#74), so requeue the shard
# on a fresh runner.
#
#   sh scripts/ci-broken-runner.sh "<what went wrong>" [xcodebuild log]
#
# A second run on the same runner takes as long as the first, and ran past the job's limit (#299). So the first time,
# this marks the runner broken: it sets OURO_BROKEN_RUNNER=1 for the job's later steps, which then skip,
# and prints the warning scripts/ci-requeue-plan.py looks for in the job's annotations. The shard ends there, and its
# requeue job runs it again on a fresh runner once the other shards finish. The required check passes only when that
# requeued shard passes. In a requeued shard (OURO_REQUEUED=1) a second broken runner fails the job, with the line
# scripts/ci-rerun-broken-runner.py reruns on. A job with no requeue job (OURO_REQUEUED=never) fails with it the first time.
# A job that only saves an app's pages (PAGES_ONLY=1, feel-phones.yml) is no check, so there a second one is a warning too.
# With the log, the warning also names the tests the machine stopped, and the requeued shard gets them as OURO_STOPPED_ON.
# The same test stopped on two fresh Macs is the change's doing until shown otherwise, so that failure names the test and
# carries no line to rerun on (#632: two keyboard tests failed on every Mac, and each rerun cost an hour).
set -u
why="$1"; log="${2:-}"
# The tests that failed, as Class/test, or the one that was running when the log went quiet. A run stopped for taking too
# long names only its failed tests: whichever test a slow Mac had reached did nothing wrong.
stopped_tests() {
  [ -f "$log" ] || return 0
  failed="$(sed -nE '/Invalid usage accessing unfinished future result/d; s/.*: error: -\[([^].]+\.)?([^] ]+) ([^]]+)\] : .*/\2\/\3/p' "$log" | sort -u)"
  if [ -z "$failed" ] && echo "$why" | grep -q "wrote nothing"; then
    failed="$(sed -nE "s/^Test Case '-\[([^].]+\.)?([^] ]+) ([^]]+)\]' (started|passed|failed|skipped).*/\2\/\3 \4/p" "$log" |
      awk '{ if ($2 == "started") now = $1; else now = "" } END { if (now) print now }')"
  fi
  echo "$failed" | tr '\n' ' ' | sed 's/ *$//'
}
stopped="$(stopped_tests)"
if [ -n "${PAGES_ONLY:-}" ] && [ "${OURO_REQUEUED:-0}" = 1 ]; then
  echo "OURO_BROKEN_RUNNER=1" >> "$GITHUB_ENV"
  echo "::warning title=Runner failed again::$why, on a fresh runner too, so not every page was saved. The runner failed, not the app (#74)."
  exit 0
fi
if [ "${OURO_REQUEUED:-0}" = never ]; then
  echo "::error title=Runner failed::$why. The runner failed, not the app; rerun it on a fresh runner (#74)."
  exit 1
fi
if [ "${OURO_REQUEUED:-0}" = 1 ]; then
  for test in $stopped; do
    case " ${OURO_STOPPED_ON:-} " in *" $test "*)
      echo "::error title=The same test stopped on two fresh Macs::$test stopped on two fresh Macs in this run ($why). Two runners rarely fail on the same test, so look at what the change does to it before any rerun."
      exit 1 ;;
    esac
  done
  echo "::error title=Runner failed again::$why, on the fresh runner this shard was requeued on too. The runner failed, not the app; rerun it on a fresh runner (#74)."
  exit 1
fi
echo "OURO_BROKEN_RUNNER=1" >> "$GITHUB_ENV"
echo "::warning title=Broken runner (requeued)::$why. This shard stopped here, and its results here don't count; it runs again on a fresh runner once the other shards finish (#74).${stopped:+ Stopped on: $stopped.}"
echo "ouro-ci: broken runner, requeue this shard (#74)"
