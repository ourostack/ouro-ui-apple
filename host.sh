# Runs beside the tests on the Mac: does what the test writes in /tmp/see619-ask, to this one simulator.
udid="$1"; rm -f /tmp/see619-ask
while :; do
  if [ -f /tmp/see619-ask ]; then
    read -r what n < /tmp/see619-ask || true; rm -f /tmp/see619-ask
    echo "SEE| host $(date -u +%T) $what $n"
    case "$what" in
      relaunch) sleep "$n"; xcrun simctl launch "$udid" bot.ouro.throwaway -page buttons ;;
      stop) pid="$(pgrep -f 'Throwaway.app/Throwaway' | head -1)"; kill -STOP "$pid"; sleep "$n"; kill -CONT "$pid"; echo "SEE| host $(date -u +%T) let go of $pid" ;;
    esac
  fi
  sleep 0.1
done
