# #560: a phone that doesn't boot in time, whose shutdown and delete then hang. How many phones run afterwards?
# usage: hung.sh <kit folder> <hang|nothing> <a bystander's udid>
set -u
kit="$1"; how="$2"; other="$3"; real="$(xcrun -f simctl)"; bin="$(mktemp -d)"; export REAL="$real" HOW="$how" FIRST="$bin/first"
cat > "$bin/xcrun" <<'S'
#!/bin/bash
if [ "$1" = simctl ]; then
  case "$2" in
    bootstatus) [ -f "$FIRST" ] || echo "$3" > "$FIRST"; if [ "$(cat "$FIRST")" = "$3" ]; then /usr/bin/xcrun simctl bootstatus "$3" -b > /dev/null; echo "SEE| the first phone booted, but nobody is told"; exec sleep 9999; fi ;;
    shutdown|delete) echo "SEE| asked to $2 $3 ($HOW)" >&2; if [ "$HOW" = hang ]; then exec sleep 9999; else exit 0; fi ;;
  esac
fi
exec /usr/bin/xcrun "$@"
S
chmod +x "$bin/xcrun"; export PATH="$bin:$PATH" OURO_SIM_DEVICE="iPhone 17" RUNNER_TEMP="$bin" GITHUB_ENV="$bin/env"
phones() { pgrep -fl launchd_sim | grep -oE '[0-9A-F]{8}-[0-9A-F-]{27}' | sort -u; }
echo "SEE| $kit $how before: $(phones | tr '\n' ' ') (bystander $other)"
python3 -I "$kit/scripts/ci-simulator.py" start hung; UDID="$(sed -n 's/^UDID=//p' "$bin/env" | tail -1)"; export UDID; first="$UDID"
began=$(date +%s); python3 -I "$kit/scripts/ci-simulator.py" wait hung 240; echo "SEE| $kit $how wait exit $? after $(( $(date +%s) - began )) s"
second="$(sed -n 's/^UDID=//p' "$bin/env" | tail -1)"
echo "SEE| $kit $how after: first $first $(phones | grep -c "$first") running, second $second $(phones | grep -c "$second") running, bystander $(phones | grep -c "$other") running, SpringBoards $(pgrep -x SpringBoard | wc -l | tr -d ' ')"
uptime
for u in "$first" "$second"; do /usr/bin/xcrun simctl shutdown "$u" 2>/dev/null; done; true
