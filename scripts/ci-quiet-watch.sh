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
# A log this quiet can mean the app stopped answering, so this looks at the app's main thread while it's still there: a
# spindump after 20 quiet seconds and one after 45, beside the log as <log>-look-<time>.txt. scripts/ci-stalls.py says what
# they show. XCUITest gives up after 30 s, and by then the app can be gone (#477). It also keeps the Mac's load, in
# <log>-load.txt. Before it stops a run it looks once more, and samples the test runner, iOS's home screen, xcodebuild and
# Device Hub's driver, with a picture of the Mac's screen: what was stuck is gone afterwards (#518).
# After a pause of the whole Mac these show it awake again, not what stopped it: a large GAP in ci-mac-record.mjs's record
# means that, and its lines from before the gap are the evidence.
set -u
quiet="$1"; log="$2"; shift 2
limit="${OURO_RUN_LIMIT:-2700}"
: > "$log"; : > "${log%.log}-load.txt"
began="$(date +%s)"
"$@" >> "$log" 2>&1 &
pid=$!
nap="${OURO_QUIET_WATCH_NAP:-5}"; first="${OURO_QUIET_WATCH_LOOK:-20}"; second=$((first * 2 + 5))
looked=0; looking=""
# The app under test is the one app installed on the simulator that isn't a test runner. With two, nothing says which it
# is, so it looks at neither. Only where sudo asks for no password, as on GitHub's Macs: spindump needs root.
look() {
  app="$(ps -axo pid=,comm= | awk '/\/CoreSimulator\/Devices\/.*\/Containers\/Bundle\/Application\/[^\/]+\/[^\/]+\.app\/[^\/]+$/ && !/-Runner$/ { print $1 }')"
  case "$app" in ''|*[!0-9]*) return 0 ;; esac
  to="${log%.log}-look-$(date +%H%M%S)"
  # shellcheck disable=SC2024
  sudo -n spindump "$app" 3 10 -onlyTarget -timeline -noBinary -o "$to.part" > "$to.said" 2>&1
  if sudo -n chmod a+r "$to.part" 2>/dev/null; then mv -f "$to.part" "$to.txt"; rm -f "$to.said"; fi
}
# Each on its own and for a minute at most: something stuck may never answer, and a busy Mac took over 20 s for one sample.
sample_all() {
  to="${log%.log}-stopped"; kept=""
  stuck_ones="$(pgrep -f 'xctrunner|-Runner$|SpringBoard.app/SpringBoard|/xcodebuild |ouro-devicehub serve')"
  uptime > "$to.txt"; ps -Arwwxo pid,stat,pcpu,rss,etime,comm | head -40 >> "$to.txt"
  screencapture -x "$to.png" 2>/dev/null & kept="$kept $!"
  look & kept="$kept $!"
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
  now="$(date +%s)"; why=""; still=$((now - $(changed)))
  echo "$(date '+%Y-%m-%d %H:%M:%S') $(sysctl -n vm.loadavg 2>/dev/null | awk '{ print $2 }') $(sysctl -n hw.ncpu 2>/dev/null)" >> "${log%.log}-load.txt"
  # In the background: a Mac that doesn't answer must not stop the watch. Sixteen at most, so a slow run isn't slowed much.
  if [ "$still" -lt "$first" ]; then looked=0
  elif { [ "$looked" = 0 ] || { [ "$looked" = 1 ] && [ "$still" -ge "$second" ]; }; } &&
    [ "$(find "$(dirname "$log")" -name "$(basename "$log" .log)-look-[0-9]*" | wc -l)" -lt 16 ]; then
    looked=$((looked + 1)); look & looking="$looking $!"
  fi
  if [ "$still" -ge "$quiet" ]; then why="wrote nothing for $quiet s"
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
# A look that's still being written says why the run failed, so it gets 30 seconds more.
until="$(($(date +%s) + 30))"
for each in $looking; do while kill -0 "$each" 2>/dev/null && [ "$(date +%s)" -lt "$until" ]; do sleep 1; done; done
wait "$pid"
