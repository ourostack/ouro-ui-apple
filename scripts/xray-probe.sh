#!/bin/sh
# The X-ray's behaviour stage, end to end, for CI: plans from the app's metadata, runs Templates/XrayProbe against the
# installed app with AppIntentsTesting, and writes the merged report. On iOS it creates its own simulator and deletes
# it by UDID when done. On macOS it opens the app on this Mac. Pass --disposable to
# allow refusal runs and import read-backs, which may write: only when the device and the app's backend are throwaway.
#
#   sh scripts/xray-probe.sh --app <path.app> --out <dir> [--platform ios|macos] [--runtime 27.1]
#     [--device-type "iPhone Duo"] [--commit <sha>] [--name <name>] [--disposable]
#     [--sign-identity <sha1> --team <id> [--keychain <path>]] [--seed-dir <dir>] [--ready-file <path>]
#     [--app-env KEY=VALUE ...] [--prepare <command>]
#
# On macOS, AppIntentsTesting runs only for a test bundle signed by the app's own team (error 800 otherwise).
# --sign-identity names an Apple Development identity of that team: the probe bundle is signed with it, and so is the
# app (re-signed in place, so pass a copy you can change). Without it the macOS stage reports its claims as skipped.
# --seed-dir (macOS) opens every file in <dir> with the app first, so a document app has synthetic content to find.
# --ready-file (iOS) names a file, relative to the app's data container, that the app writes once its first launch has
# made and indexed its content. The first launch then waits up to 60 s for it rather than a fixed 8 s, so a loaded
# machine doesn't probe an app whose content Spotlight has not been given yet (#165).
# --app-env (iOS, repeatable) sets KEY=VALUE in the app's environment on every launch, the first one and the probe's,
# such as a debug build's server address. Values are not secret: they reach the probe's log.
# --prepare (iOS) runs <command> with sh once the app is installed and before its first launch, with OURO_AX_UDID and
# OURO_AX_BUNDLE_ID set, so a caller can put a signed-in session or other files in the app's data container
# (`xcrun simctl get_app_container "$OURO_AX_UDID" "$OURO_AX_BUNDLE_ID" data`). If it fails, the probe stops.
#
# Run it with DEVELOPER_DIR set to an Xcode whose AppIntentsTesting matches the OS it runs on, and build the app with
# the same Xcode. XRAY names the ouro-ax-xray binary (default: .build/release/ouro-ax-xray).
set -eu
app=""; out=""; platform="ios"; runtime="27.1"; device_type="iPhone Duo"; commit=""; name=""; disposable=""; sign_identity=""; team=""; keychain=""; seed_dir=""; ready_file=""; app_env=""; prepare=""
while [ $# -gt 0 ]; do
  case "$1" in
    --app) app="$2"; shift 2 ;;
    --out) out="$2"; shift 2 ;;
    --platform) platform="$2"; shift 2 ;;
    --runtime) runtime="$2"; shift 2 ;;
    --device-type) device_type="$2"; shift 2 ;;
    --commit) commit="$2"; shift 2 ;;
    --name) name="$2"; shift 2 ;;
    --disposable) disposable="--disposable"; shift ;;
    --sign-identity) sign_identity="$2"; shift 2 ;;
    --team) team="$2"; shift 2 ;;
    --keychain) keychain="$2"; shift 2 ;;
    --seed-dir) seed_dir="$2"; shift 2 ;;
    --ready-file) ready_file="$2"; shift 2 ;;
    --app-env)
      case "$2" in [A-Za-z_]*=*) ;; *) echo "xray-probe: --app-env takes KEY=VALUE, not $2" >&2; exit 2 ;; esac
      app_env="$app_env$2
"; shift 2 ;;
    --prepare) prepare="$2"; shift 2 ;;
    *) echo "xray-probe: unknown argument $1" >&2; exit 2 ;;
  esac
done
[ -n "$app" ] && [ -n "$out" ] || { echo "xray-probe: --app and --out are required" >&2; exit 2; }
here="$(cd "$(dirname "$0")/.." && pwd)"
xray="${XRAY:-$here/.build/release/ouro-ax-xray}"
[ -z "$sign_identity" ] || [ -n "$team" ] || { echo "xray-probe: --sign-identity needs --team" >&2; exit 2; }
[ "$platform" = ios ] || { [ -z "$app_env" ] && [ -z "$prepare" ]; } || { echo "xray-probe: --app-env and --prepare are iOS only" >&2; exit 2; }
# The probe hands the app the same environment through XCUIApplication.launchEnvironment, as JSON.
app_env_json="$(printf '%s' "$app_env" | python3 -I -c 'import json,sys; print(json.dumps(dict(l.split("=", 1) for l in sys.stdin.read().splitlines() if l)))')"
mkdir -p "$out"
(cd "$here/Templates/XrayProbe" && xcodegen generate >/dev/null)
xcodebuild -version | tee "$out/xcode.txt"

if [ "$platform" = "ios" ]; then
  plist="$app/Info.plist"
  bundle_id="$(python3 -I -c 'import plistlib,sys; print(plistlib.load(open(sys.argv[1], "rb"))["CFBundleIdentifier"])' "$plist")"
  # The xcode-27 image has two iOS 27.2 runtimes, one for the iPhone Duo only (run 51161301791 got the wrong one), so the
  # runtime must list the device, and goes to simctl by its path, which only it has.
  runtime_path="$(xcrun simctl list runtimes -j | python3 -I -c 'import json,sys; v,n=sys.argv[1:]; rs=[r for r in json.load(sys.stdin)["runtimes"] if r.get("platform")=="iOS" and r.get("isAvailable") and (r["version"]==v or r["version"].startswith(v+".")) and any(t["name"]==n for t in r["supportedDeviceTypes"])]; print(rs[-1]["bundlePath"] if rs else "")' "$runtime" "$device_type")"
  type_id="$(xcrun simctl list devicetypes -j | python3 -I -c 'import json,sys; n=sys.argv[1]; ts=[t for t in json.load(sys.stdin)["devicetypes"] if t["name"]==n]; print(ts[0]["identifier"] if ts else "")' "$device_type")"
  [ -n "$runtime_path" ] && [ -n "$type_id" ] || { echo "xray-probe: no iOS $runtime runtime that supports $device_type" >&2; xcrun simctl list runtimes >&2; exit 1; }
  # Built before the simulator exists: beside one still settling after its first boot, this build took 28 minutes
  # instead of one, and the step ran out of time (#359).
  derived="$here/.build/xray-probe-ios"
  xcodebuild build-for-testing -project "$here/Templates/XrayProbe/XrayProbe.xcodeproj" -scheme XrayProbe-iOS \
    -destination "generic/platform=iOS Simulator" ARCHS="$(uname -m)" -derivedDataPath "$derived" > "$out/probe-build.log" 2>&1 \
    || { echo "xray-probe: the probe did not build (see probe-build.log)" >&2; grep -E "error:" "$out/probe-build.log" | head -20 >&2; exit 1; }
  udid="$(xcrun simctl create "ouro-ax-xray-$$" "$type_id" "$runtime_path")"
  echo "simulator $udid ($device_type, $runtime_path)"
  trap 'xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true; xcrun simctl delete "$udid" || true' EXIT
  trap 'exit 130' INT TERM
  # simctl can wait forever on a starved simulator (run 51133312522: silent for 34 minutes): `limit 60 <command>` can't.
  limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }
  # On a hosted runner a new iPhone's first-day jobs and its push daemon overload the Mac: load reached 780 on 3 cores, and the
  # probe's one Spotlight query took 4 to 9 minutes (run 53065036641, #1008). So they never start, except the two that hold
  # Spotlight's index, which the probe reads (#165). Keeping Siri's and Spotlight's other seven too gave the same verdicts
  # and made that query twice as slow (run 53132181445). OURO_KEEP_JOBS names more to keep.
  OURO_KEEP_JOBS="com.apple.searchd com.apple.corespotlightservice ${OURO_KEEP_JOBS:-}"
  export OURO_KEEP_JOBS
  python3 -I "$here/scripts/ci-simulator.py" before-boot "$udid" --no-first-boot-jobs || echo "xray-probe: the simulator boots with its first-day jobs" >&2
  quiet_simulator() { python3 -I "$here/scripts/ci-simulator.py" quiet "$udid" --no-first-boot-jobs || echo "xray-probe: first-day jobs may still be running" >&2; }
  xcrun simctl boot "$udid"
  xcrun simctl bootstatus "$udid" -b >/dev/null
  quiet_simulator
  xcrun simctl install "$udid" "$app"
  if [ -n "$prepare" ]; then
    echo "xray-probe: preparing the app's container"
    OURO_AX_UDID="$udid" OURO_AX_BUNDLE_ID="$bundle_id" sh -c "$prepare"
  fi
  # Launches the app with --app-env's variables (simctl passes SIMCTL_CHILD_KEY to the app as KEY).
  launch_app() {
    set --
    while IFS= read -r kv; do [ -z "$kv" ] || set -- "$@" "SIMCTL_CHILD_$kv"; done <<VARS
$app_env
VARS
    env "$@" xcrun simctl launch "$udid" "$bundle_id" >/dev/null
  }
  # Stops the app and waits for it to exit, so XCTest launches it from nothing: a copy still running when XCTest
  # launches races XCTest's own terminate and relaunch, and the launch can fail with no process ID (#36).
  stop_app() {
    limit 60 xcrun simctl terminate "$udid" "$bundle_id" >/dev/null 2>&1 || true
    # The app's job is listed as "<pid> <status> UIKitApplication:<bundle id>[<instance>]...", with "-" for a pid once
    # it has exited. If the list cannot be read at all, say so rather than take silence for a stopped app.
    i=0
    while :; do
      if ! jobs="$(limit 60 xcrun simctl spawn "$udid" launchctl list 2>&1)"; then
        echo "xray-probe: could not list the simulator's jobs, so whether $bundle_id stopped is unknown: $jobs" >&2
        return 0
      fi
      printf '%s\n' "$jobs" \
        | awk -v job="UIKitApplication:$bundle_id[" 'index($3, job) == 1 && $1 ~ /^[0-9]+$/ { found = 1 } END { exit !found }' \
        || return 0
      i=$((i + 1))
      if [ "$i" -ge 40 ]; then
        echo "xray-probe: $bundle_id was still running 20 s after it was told to stop" >&2
        return 0
      fi
      sleep 0.5
    done
  }
  # The first launch lets the app create its content and index it, as a person's first launch would.
  # With --ready-file it lasts until the app says its content is made and indexed, up to 60 s.
  first_launch() {
    if [ -n "$ready_file" ]; then
      ready="$(xcrun simctl get_app_container "$udid" "$bundle_id" data)/$ready_file"
      rm -f "$ready"
    fi
    launch_app
    sleep 8
    if [ -n "$ready_file" ]; then
      i=0
      while [ ! -e "$ready" ] && [ "$i" -lt 104 ]; do sleep 0.5; i=$((i + 1)); done
      if [ -e "$ready" ]; then
        echo "xray-probe: the app said it was ready $((8 + i / 2)) s after its first launch"
      else
        echo "xray-probe: the app never wrote $ready_file in 60 s; probing anyway" >&2
      fi
    fi
    # So a slow run says whether the machine was the reason.
    echo "xray-probe: load $(sysctl -n vm.loadavg); busiest: $(ps -Aceo pcpu,comm -r | sed -n 2,6p | tr -s ' \n' ' ')"
    stop_app
  }
  first_launch
  plan="$("$xray" plan --app "$app" $disposable)"
  ios_probe() {
    TEST_RUNNER_OURO_AX_PLAN="$plan" TEST_RUNNER_OURO_AX_DISPOSABLE="$([ -n "$disposable" ] && echo 1 || echo 0)" TEST_RUNNER_OURO_AX_RAN_ON="iOS $runtime Simulator ($device_type), $(head -1 "$out/xcode.txt")" \
      TEST_RUNNER_OURO_AX_APP_ENV="$app_env_json" \
      sh "$here/scripts/ci-quiet-watch.sh" "$probe_quiet" "$1" \
      xcodebuild test-without-building -xctestrun "$(ls -t "$derived"/Build/Products/*.xctestrun | head -1)" -destination "id=$udid" -retry-tests-on-failure -test-iterations 2
  }
  # A probe whose log goes quiet this long is stopped: after SpringBoard crashed during its launch, one hung with no
  # output until the step's limit (#207). The longest quiet gap in passing probe logs was 428 s, a Spotlight query (#359).
  probe_quiet="${OURO_XRAY_QUIET:-600}"
  set +e
  ios_probe "$out/probe.log"
  status=$?
  # A probe that never reached the app ran nothing, and xcodebuild's own retry does not help. Reboot the simulator and run
  # once more, with the first log kept beside the report, when the machine failed (scripts/ci-ui-infra.sh: #207, #274,
  # #420) or the app never came up: XCTest could not launch it (no process ID, or it never reached the foreground; see
  # XrayProbeTests), its wait for the foreground held until the test timed out and the runner restarted with nothing left
  # to run (main's X-ray on iOS 27.0, 2026-11-15), or SpringBoard crashed during the launch (#207). The same when App
  # Intents never registered the app: the probe then prints OURO-AX-PROBE-UNREGISTERED and no result (#823).
  if ! grep -q OURO-AX-PROBE-BEGIN "$out/probe.log" \
      && { sh "$here/scripts/ci-ui-infra.sh" "$out/probe.log" \
        || grep -qE "does not have a process ID|Failed to launch.*process ID|OURO-AX-PROBE-UNREACHED|OURO-AX-PROBE-UNREGISTERED|Restarting after unexpected exit, crash, or test timeout|Critical process SpringBoard crashed|Failed to initialize for UI testing" "$out/probe.log"; }; then
    why="the probe never reached the app"
    if grep -q OURO-AX-PROBE-UNREGISTERED "$out/probe.log"; then why="the simulator never registered the app with App Intents"; fi
    echo "xray-probe: $why (see probe-first-try.log); rebooting the simulator and trying once more"
    if [ -n "${GITHUB_ACTIONS:-}" ]; then echo "::warning::xray-probe: on the first try, $why; retried once (see probe-first-try.log)"; fi
    mv "$out/probe.log" "$out/probe-first-try.log"
    xcrun simctl shutdown "$udid" >/dev/null 2>&1
    xcrun simctl boot "$udid"
    xcrun simctl bootstatus "$udid" -b >/dev/null
    quiet_simulator
    first_launch
    ios_probe "$out/probe.log"
    status=$?
  fi
  set -e
else
  plist="$app/Contents/Info.plist"
  bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$plist")"
  set -- -project "$here/Templates/XrayProbe/XrayProbe.xcodeproj" -scheme XrayProbe-macOS -destination "platform=macOS" -derivedDataPath "$here/.build/xray-probe-mac"
  if [ -n "$sign_identity" ]; then
    # Sign the app and the probe with one team, so the system lets the probe call the app's intents.
    if [ -n "$keychain" ]; then codesign --force --deep --sign "$sign_identity" --keychain "$keychain" "$app"; else codesign --force --deep --sign "$sign_identity" "$app"; fi
    set -- "$@" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$sign_identity" DEVELOPMENT_TEAM="$team"
    [ -z "$keychain" ] || set -- "$@" OTHER_CODE_SIGN_FLAGS="--keychain $keychain"
  fi
  if [ -n "$seed_dir" ] && [ -n "$(ls -A "$seed_dir")" ]; then open -a "$app" "$seed_dir"/*; else open "$app"; fi
  sleep 8
  plan="$("$xray" plan --app "$app" $disposable)"
  set +e
  TEST_RUNNER_OURO_AX_PLAN="$plan" TEST_RUNNER_OURO_AX_DISPOSABLE="$([ -n "$disposable" ] && echo 1 || echo 0)" TEST_RUNNER_OURO_AX_RAN_ON="macOS $(sw_vers -productVersion), $(head -1 "$out/xcode.txt")" \
    xcodebuild test "$@" > "$out/probe.log" 2>&1
  status=$?
  set -e
  osascript -e "tell application id \"$bundle_id\" to quit" >/dev/null 2>&1 || true
fi

echo "probe test exit $status"
grep -E "Symbol not found|Test Case|error:|skipped" "$out/probe.log" | head -20 || true
set -- --app "$app" --out "$out" --format text
[ -n "$commit" ] && set -- "$@" --commit "$commit"
[ -n "$name" ] && set -- "$@" --name "$name"
if grep -q OURO-AX-PROBE-BEGIN "$out/probe.log"; then
  "$xray" "$@" --probe "$out/probe.log"
else
  if grep -q OURO-AX-PROBE-UNREGISTERED "$out/probe.log"; then
    if [ "$platform" = ios ]; then where="the iOS $runtime simulator ($device_type)"; else where="this Mac"; fi
    said="$where never registered $bundle_id with App Intents, so the probe asked the app nothing. This is not a fault found in the app."
    echo "xray-probe: $said" >&2
    if [ -n "${GITHUB_ACTIONS:-}" ]; then echo "::error::xray-probe: $said"; fi
  fi
  echo "xray-probe: the probe printed no result; the report has the metadata stage only" >&2
  "$xray" "$@"
  exit 1
fi
