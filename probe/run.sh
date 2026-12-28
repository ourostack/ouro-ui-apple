#!/bin/bash
# run.sh <out>: launches the gallery over and over with a sheet open at launch, and says whether it was still up 6 s on.
out="$1"; mkdir -p "$out"; app=bot.ouro.hx.gallery
xcrun simctl install "$UDID" "$RUNNER_TEMP/build/Build/Products/Debug-iphonesimulator/OuroHXGallery.app" || exit 1
"$HUB" press Closed; sleep 8
xcrun simctl launch "$UDID" $app; sleep 15; xcrun simctl terminate "$UDID" $app
one() {
  name="$1"; shift
  xcrun simctl terminate "$UDID" $app 2>/dev/null
  xcrun simctl launch --stdout="$out/$name.out" --stderr="$out/$name.txt" "$UDID" $app -theme pearl -scheme light -foldProbe 1 -page sheet "$@" >/dev/null
  sleep 9
  case "$name" in *-1) xcrun simctl io "$UDID" screenshot "$out/$name.png" >/dev/null 2>&1 ;; esac
  echo "RESULT $name $(grep -o 'END presented.*' "$out/$name.txt" | cut -c1-15)" | tee -a "$out/summary.txt"
}
for go in 1 2 3 4 5; do
  for kind in foldSheet open; do
    for arm in base later wait both; do
      one "shut-$kind-$arm-$go" -foldLayouts 1 "-$kind" 1 -sheetArm $arm
      after=$(echo "0 0.05 0.2 0.4 0.7" | cut -d' ' -f$go)
      one "swap$after-$kind-$arm-$go" -swapLayouts 1 -swapAfter $after "-$kind" 1 -sheetArm $arm
    done
  done
done
for f in "$out"/shut-*-1.txt "$out"/swap*.txt "$out"/shut-*-base-*.txt; do echo "== $(basename "$f")"; grep PROBE "$f" | head -40; done > "$out/events.txt"
cat "$out/events.txt"; sort "$out/summary.txt"
