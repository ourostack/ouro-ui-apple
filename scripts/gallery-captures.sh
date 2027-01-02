#!/bin/sh
# Captures the gallery in light, dark and increased contrast, and its component pages at the largest accessibility
# text size too, on a simulator you created for it:
#   udid=$(xcrun simctl create ouro-hx-gallery "iPhone 17 Pro" com.apple.CoreSimulator.SimRuntime.iOS-27-1)
#   sh scripts/gallery-captures.sh <that UDID> <output folder>
#   xcrun simctl delete <that UDID>
# It never creates or deletes a simulator, so it cannot touch one you already use.
set -eu
udid="$1"
out="$2"
mkdir -p "$out"
app=".build/gallery/Build/Products/Debug-iphonesimulator/OuroHXGallery.app"
test -d "$app" || { echo "build the gallery first (README, Gallery)"; exit 2; }
xcrun simctl boot "$udid" 2>/dev/null || true
xcrun simctl bootstatus "$udid" -b >/dev/null
xcrun simctl install "$udid" "$app"
xcrun simctl status_bar "$udid" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true
# Whether the middle of a picture has anything on it: an app that is still starting is one flat colour.
drawn() {
  sips -s format bmp -c 1200 900 "$1" --out "$out/.middle.bmp" >/dev/null
  python3 -I - "$out/.middle.bmp" <<'PY'
import collections, struct, sys
data = open(sys.argv[1], "rb").read()
start, width = struct.unpack_from("<I", data, 10)[0], struct.unpack_from("<H", data, 28)[0] // 8
pixels = collections.Counter(data[i:i + width] for i in range(start, len(data) - width + 1, width))
sys.exit(pixels.most_common(1)[0][1] > 0.999 * sum(pixels.values()))
PY
}
shoot() { # theme page mode
  size=large
  case "$3" in
    light) xcrun simctl ui "$udid" appearance light; xcrun simctl ui "$udid" increase_contrast disabled ;;
    dark) xcrun simctl ui "$udid" appearance dark; xcrun simctl ui "$udid" increase_contrast disabled ;;
    increased) xcrun simctl ui "$udid" appearance light; xcrun simctl ui "$udid" increase_contrast enabled ;;
    xxxl) xcrun simctl ui "$udid" appearance light; xcrun simctl ui "$udid" increase_contrast disabled; size=accessibility-extra-extra-extra-large ;;
  esac
  xcrun simctl ui "$udid" content_size "$size"
  xcrun simctl terminate "$udid" bot.ouro.hx.gallery 2>/dev/null || true
  # -open 1 opens the sheet page's sheet and sends the toast page's toasts.
  xcrun simctl launch "$udid" bot.ouro.hx.gallery -theme "$1" -page "$2" -open 1 >/dev/null
  picture="$out/$1-$2-$3.png"
  tries=0
  while :; do
    sleep 3
    xcrun simctl io "$udid" screenshot --type=png "$picture" >/dev/null 2>&1
    if drawn "$picture"; then break; fi
    tries=$((tries + 1))
    [ "$tries" -lt 20 ] || { echo "$picture is still blank after a minute"; exit 1; }
  done
  if [ "$tries" -gt 0 ]; then # It has only just drawn, so let what opens by itself finish.
    sleep 3
    xcrun simctl io "$udid" screenshot --type=png "$picture" >/dev/null 2>&1
  fi
  rm -f "$out/.middle.bmp"
  echo "$picture after $tries blank"
}
for theme in pearl abyss brass chart cookbook coral; do
  for mode in light dark increased; do shoot "$theme" colors "$mode"; done
done
for mode in light dark increased; do shoot pearl pairs "$mode"; shoot abyss pairs "$mode"; done
shoot pearl feel light
for page in buttons empty banners screen sheet toasts; do
  for mode in light dark increased xxxl; do shoot pearl "$page" "$mode"; done
done
xcrun simctl ui "$udid" content_size large
