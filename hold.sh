# Pictures of the screen while a row is held down.
for i in $(seq 1 60); do xcrun simctl io booted screenshot "$1/hold-$(printf %02d "$i").png" >/dev/null 2>&1; sleep 1; done
