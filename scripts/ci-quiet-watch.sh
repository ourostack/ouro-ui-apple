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
# A Mac that stops for a while leaves the reason in the log too: the watch's own nap overran (#393, #425).
# Otherwise it exits with the command's own status.
set -u
quiet="$1"; log="$2"; shift 2
limit="${OURO_RUN_LIMIT:-2700}"
: > "$log"
began="$(date +%s)"
"$@" >> "$log" 2>&1 &
pid=$!
nap="${OURO_QUIET_WATCH_NAP:-15}"
# GNU stat first: its -f reads the file system, not the file.
changed() { stat -c %Y "$log" 2>/dev/null || stat -f %m "$log"; }
while kill -0 "$pid" 2>/dev/null; do
  slept="$(date +%s)"
  sleep "$nap"
  now="$(date +%s)"; why=""
  if [ $((now - slept)) -ge $((nap * 4)) ]; then echo "ci-quiet-watch: the Mac stalled: a $nap s wait took $((now - slept)) s" >> "$log"; fi
  if [ $((now - $(changed))) -ge "$quiet" ]; then why="wrote nothing for $quiet s"
  elif [ $((now - began)) -ge "$limit" ]; then why="was still running after $limit s"; fi
  if [ -n "$why" ] && kill -0 "$pid" 2>/dev/null; then
    echo "ci-quiet-watch: xcodebuild $why; stopped it (#164, #199)" >> "$log"
    kill -TERM "$pid" 2>/dev/null
    sleep 10
    kill -KILL "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    exit 124
  fi
done
wait "$pid"
