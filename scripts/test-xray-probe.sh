#!/bin/sh
# Runs scripts/xray-probe.sh offline, with stand-ins for Xcode, the simulator and ouro-ax-xray, against logs shaped like the one
# main's run 52582908092 saved: sh scripts/test-xray-probe.sh
set -u
here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failures=0
mkdir -p "$work/bin" "$work/Fixture.app"
cat > "$work/Fixture.app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>bot.ouro.ax.xray-fixture</string></dict></plist>
PLIST
cat > "$work/bin/xcrun" <<'STUB'
#!/bin/sh
echo "$*" >> "$WORK/calls"
case "$*" in
  "simctl list runtimes -j") echo '{"runtimes":[{"platform":"iOS","isAvailable":true,"version":"27.2","bundlePath":"/iOS27.2","supportedDeviceTypes":[{"name":"iPhone 17 Pro"}]}]}' ;;
  "simctl list devicetypes -j") echo '{"devicetypes":[{"name":"iPhone 17 Pro","identifier":"iPhone-17-Pro"}]}' ;;
  "simctl create "*) echo TEST-UDID ;;
esac
STUB
cat > "$work/bin/xcodebuild" <<'STUB'
#!/bin/sh
case "$1" in
  -version) echo "Xcode 27.2" ;;
  test-without-building)
    echo "probe" >> "$WORK/calls"
    cat "$WORK/log-$(grep -cx probe "$WORK/calls")" ;;
esac
STUB
printf '#!/bin/sh\nexit 0\n' > "$work/bin/xcodegen"
printf '#!/bin/sh\nexec /bin/sleep 0.01\n' > "$work/bin/sleep"
printf '#!/bin/sh\necho "xray $*" >> "$WORK/calls"\n' > "$work/bin/ouro-ax-xray"
chmod +x "$work/bin/"*

# What the probe prints while it waits, up to the seconds given.
waiting() {
  echo "Test Case '-[XrayProbeUITests.XrayProbeTests testProbe]' started (Iteration 1 of 2)."
  s=0
  while [ "$s" -le "$1" ]; do echo "ouro-ax: App Intents doesn't know the app yet, after $s s"; s=$((s + 5)); done
}
unregistered() {
  waiting 175
  echo "OURO-AX-PROBE-UNREGISTERED App Intents on this device never registered bot.ouro.ax.xray-fixture in 180 s, so the probe asked the app nothing"
  echo "Test Case '-[XrayProbeUITests.XrayProbeTests testProbe]' skipped (199.70 seconds)."
}
answered() {
  waiting 10
  printf 'OURO-AX-PROBE-BEGIN\ne30=\nOURO-AX-PROBE-END\n'
}
run() {
  rm -rf "$work/out" "$work/calls"; : > "$work/calls"
  WORK="$work" PATH="$work/bin:$PATH" XRAY="$work/bin/ouro-ax-xray" OURO_QUIET_WATCH_NAP=0 GITHUB_ACTIONS=true \
    sh "$here/xray-probe.sh" --app "$work/Fixture.app" --out "$work/out" --runtime 27.2 --device-type "iPhone 17 Pro" > "$work/said" 2>&1
  status=$?
}
# expect <what> <command...>
expect() {
  what="$1"; shift
  if "$@" > /dev/null 2>&1; then echo "ok: $what"; else echo "FAIL: $what"; sed 's/^/    /' "$work/said"; failures=$((failures + 1)); fi
}
count() { [ "$(grep -c -- "$2" "$work/calls")" = "$1" ]; }
lacks() { ! grep -q -- "$1" "$2"; }

unregistered > "$work/log-1"; answered > "$work/log-2"
run
expect "never registered, then answered: it passes" [ "$status" = 0 ]
expect "never registered, then answered: it probed twice" count 2 '^probe$'
expect "never registered, then answered: it rebooted the simulator between" count 2 '^simctl boot TEST-UDID$'
expect "never registered, then answered: the first log is kept" grep -q OURO-AX-PROBE-UNREGISTERED "$work/out/probe-first-try.log"
expect "never registered, then answered: the second answer is what's reported" count 1 '^xray --app .*--probe'

unregistered > "$work/log-2"
run
expect "never registered twice: it fails" [ "$status" = 1 ]
expect "never registered twice: it tried twice, not more" count 2 '^probe$'
expect "never registered twice: the error names the simulator" grep -q '^::error::.*the iOS 27.2 simulator (iPhone 17 Pro) never registered' "$work/said"
expect "never registered twice: no answers are held against the app" count 0 '^xray --app .*--probe'

answered > "$work/log-1"
run
expect "answered after a wait: it passes" [ "$status" = 0 ]
expect "answered after a wait: it probed once" count 1 '^probe$'
expect "answered after a wait: nothing is said of the simulator" lacks "never registered" "$work/said"

[ "$failures" = 0 ] || { echo "$failures failed"; exit 1; }
