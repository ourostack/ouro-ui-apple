#!/bin/sh
# Tests scripts/ci-mac-record.mjs with a pretend uploader that keeps a copy of what it is given: the record goes out again
# and again, in turns under two names, with the test log beside it, and a pause shows as a gap. Pausing the recorder is the
# nearest a test gets to a Mac that stops; #518 has the run where the Mac itself went.
set -u
here="$(cd "$(dirname "$0")" && pwd)"; work="$(mktemp -d)"
cat > "$work/uploader.js" <<'EOF'
const fs = require("node:fs"), env = process.env;
fs.cpSync(env.INPUT_PATH, `${env.KEPT}/${env.INPUT_NAME}`, { recursive: true });
fs.appendFileSync(`${env.KEPT}/order`, env.INPUT_NAME + "\n");
EOF
mkdir "$work/kept"; echo "Test Case started" > "$work/test.log"
KEPT="$work/kept" OURO_RECORD_UPLOADER="$work/uploader.js" OURO_RECORD_BEAT=0.5 OURO_RECORD_SEND=2 \
  node "$here/ci-mac-record.mjs" "$work/record" mac "$work/test.log" "$work/not-there.log" &
pid=$!
sleep 5; kill -STOP "$pid"; sleep 4; kill -CONT "$pid"; sleep 4; kill -KILL "$pid"; wait "$pid" 2>/dev/null
failures=0
check() { what="$1"; shift; if "$@"; then echo "ok: $what"; else echo "FAIL: $what"; failures=$((failures + 1)); fi; }
check "it goes out in turns under two names" sh -c '[ "$(head -3 "$1" | tr "\n" " ")" = "mac-a mac-b mac-a " ]' _ "$work/kept/order"
check "the test log goes with it" grep -q "Test Case started" "$work/kept/mac-b/test.log"
check "it says how the Mac is doing" grep -qE "load [0-9.]+ .*free [0-9]+ MB" "$work/kept/mac-b/mac.log"
check "a pause shows as a gap" grep -qE "GAP: clock [4-9] s" "$work/record/mac.log"
[ "$failures" = 0 ] || { cat "$work/record/mac.log"; exit 1; }
