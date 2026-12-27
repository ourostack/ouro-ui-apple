#!/bin/sh
# CI only: run a command with its output in a log, and stop it if the log stays unchanged too long or it runs too long.
#
#   sh scripts/ci-quiet-watch.sh <quiet seconds> <log> <command...>     # OURO_RUN_LIMIT: seconds in all, 2700 unless set
#
# A simulator launch that loses its process can leave xcodebuild waiting forever: on #163 a gallery shard logged
# "Failed to send signal 19" and then nothing for 52 minutes, until the job's limit cancelled it with no retry (#164).
# A working run writes a line at least every 2 minutes (the longest gap in that run's other three shards was 120 s, at
# boot). A runner can also be so slow that the job's limit cancels a run that never went quiet (#199); a shard's run
# takes about 25 minutes at most. Either way this appends the reason to the log, stops the command and exits 124.
# scripts/ci-ui-infra.sh counts that line as the machine's failure, so the shard runs again on a fresh runner.
# Otherwise it exits with the command's own status.
#
# When the log says an app's main thread was busy for 30 s, this samples the app at once, beside the log: the stack says
# whether the app hung or iOS held it (#477). Before it stops a run it keeps the same for the app, the test runner, iOS's
# home screen, xcodebuild and Device Hub's driver, and a picture of the Mac's screen: what was stuck is gone afterwards (#518).
# After a pause of the whole Mac these show it awake again, not what stopped it: a large GAP in ci-mac-record.mjs's record
# means that, and its lines from before the gap are the evidence.
set -u
quiet="$1"; log="$2"; shift 2
limit="${OURO_RUN_LIMIT:-2700}"
: > "$log"
began="$(date +%s)"
"$@" >> "$log" 2>&1 &
pid=$!
nap="${OURO_QUIET_WATCH_NAP:-5}"
stuck=0
sample_apps() {
  xcrun simctl spawn "${UDID:-booted}" launchctl list | awk '$3 ~ /^UIKitApplication:/ && $3 !~ /:com\.apple\.|xctrunner/ { print $1 }' |
    while read -r app; do uptime; sample "$app" 3 -mayDie 2>&1; done > "${log%.log}-stuck-$(date +%H%M%S).txt"
}
# Each on its own and for a minute at most: something stuck may never answer, and a busy Mac took over 20 s for one sample.
sample_all() {
  to="${log%.log}-stopped"; kept=""
  # Listed before sample_apps starts, whose own awk has "xctrunner" in its arguments.
  stuck_ones="$(pgrep -f 'xctrunner|-Runner$|SpringBoard.app/SpringBoard|/xcodebuild |ouro-devicehub serve')"
  uptime > "$to.txt"; ps -Arwwxo pid,stat,pcpu,rss,etime,comm | head -40 >> "$to.txt"
  screencapture -x "$to.png" 2>/dev/null & kept="$kept $!"
  sample_apps & kept="$kept $!"
  for each in $stuck_ones; do
    sample "$each" 3 -mayDie > "$to-$each.txt" 2>&1 & kept="$kept $!"
  done
  # By the clock: on a Mac that slow, sixty sleeps of a second take far longer than a minute.
  until="$(($(date +%s) + ${OURO_QUIET_WATCH_KEEP:-60}))"
  while [ "$(date +%s)" -lt "$until" ]; do
    running=0; for each in $kept; do kill -0 "$each" 2>/dev/null && running=1; done
    [ "$running" = 1 ] || return 0
    sleep 1
  done
  for each in $kept; do kill -KILL "$each" 2>/dev/null; done
}
# GNU stat first: its -f reads the file system, not the file.
changed() { stat -c %Y "$log" 2>/dev/null || stat -f %m "$log"; }
while kill -0 "$pid" 2>/dev/null; do
  sleep "$nap"
  busy="$(grep -c 'process main thread busy' "$log")"
  # In the background: a simulator that doesn't answer must not stop the watch.
  if [ "$busy" -gt "$stuck" ]; then stuck="$busy"; sample_apps & fi
  now="$(date +%s)"; why=""
  if [ $((now - $(changed))) -ge "$quiet" ]; then why="wrote nothing for $quiet s"
  elif [ $((now - began)) -ge "$limit" ]; then why="was still running after $limit s"; fi
  if [ -n "$why" ] && kill -0 "$pid" 2>/dev/null; then
    echo "ci-quiet-watch: xcodebuild $why; stopped it (#164, #199)" >> "$log"
    sample_all 2>/dev/null
    kill -TERM "$pid" 2>/dev/null
    sleep 10
    kill -KILL "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    exit 124
  fi
done
wait "$pid"
