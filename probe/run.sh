#!/bin/bash
# run.sh <out>: opens Settings 20 times as shipped and through a small view, and 4 times pushed bare (expected to loop).
out="$1"; mkdir -p "$out"
for go in $(seq 1 20); do
  for arm in shipped outer direct; do
    [ "$arm" = direct ] && [ "$go" -gt 4 ] && continue
    log="$out/$arm-$go.txt"
    xcrun simctl terminate "$UDID" com.poopalz.app 2>/dev/null
    xcrun simctl install "$UDID" "$RUNNER_TEMP/build-$arm/Build/Products/Debug-iphonesimulator/Poopalz.app"
    xcrun simctl launch --stdout="$log" --stderr="$out/$arm-$go.err" "$UDID" com.poopalz.app -PoopalzFakeAPI YES -PoopalzReset YES \
      -PoopalzSkipOnboarding YES -PoopalzSeedPals YES -PoopalzSeedLog YES -PoopalzTab me
    sleep 30
    [ "$go" = 1 ] && xcrun simctl io "$UDID" screenshot "$out/$arm-held.png"
    { echo "== $arm $go opened=$(grep -c OPENING "$log")"; grep TICK "$log" | tail -1
      echo "worst main-thread lateness after opening: $(sed -n '/OPENING/,$p' "$log" | awk '/TICK/{if($NF>m)m=$NF}END{print m+0}') s"; } | tee -a "$out/summary.txt"
  done
done
python3 - "$out/summary.txt" <<'Q'
import re, sys, collections
r = collections.defaultdict(list)
for arm, opened, bodies in re.findall(r"== (\w+) \d+ opened=(\d+)\nTICK .*? bodies (\d+)", open(sys.argv[1]).read()):
    r[arm].append((int(opened), int(bodies)))
for arm, v in r.items(): print("RESULT", arm, "opens", sum(o for o, _ in v), "of", len(v), "builds", [b for _, b in v])
ok = all(len(r[a]) == 20 and all(o == 1 and 1 <= b <= 5 for o, b in r[a]) for a in ("shipped", "outer"))
print("RESULT shipped and outer open without looping:", ok); sys.exit(not ok)
Q
