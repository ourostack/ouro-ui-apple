set -u
git clone -q https://github.com/ourostack/ouro-ui-apple kit
for v in v1.10.1 v1.13.0 v1.15.0 v1.16.0 v1.18.0 v1.19.0 v1.21.2; do git -C kit worktree add -q --detach "../k-$v" "$v"; done
if [ "$1" = words ]; then
one() { printf '%s\n' "$2" > "$1.log"; for v in v1.10.1 v1.13.0 v1.15.0 v1.16.0 v1.18.0 v1.21.2; do out="$(sh "k-$v/scripts/ci-ui-infra.sh" "$1.log" 2>/dev/null)"; echo "SEE| words $1 $v exit $? $out" | cut -c1-200; done; }
one "289-ax-loaded" "OuroFeelFixtureUITests-Runner (5323) encountered an error (The test runner failed to initialize for UI testing. (Underlying Error: Timed out waiting for AX loaded notification))
** TEST EXECUTE FAILED **"
one "385-key-press" "/x/ActionPressTests.swift:40: error: -[G.ActionPressTests testOne] : Failed to synthesize event: Timed out while synthesizing event.
Test Case '-[G.ActionPressTests testOne]' failed (60.0 seconds)."
one "393-assertion-then-lost" "/x/A.swift:4: error: -[G.A testOne] : XCTAssertTrue failed
Lost connection to testmanagerd"
one "393-lost-then-assertion" "Lost connection to testmanagerd
/x/A.swift:4: error: -[G.A testOne] : XCTAssertTrue failed"
one "420-no-device" "xcodebuild: error: Unable to find a device matching the provided destination specifier:"
exit 0
fi
v="$1"; [ "$2" = small ] && sudo sysctl -q -w net.ipv4.ip_local_port_range="50000 50011"
bad=0; same=0; n=0; end=$(( $(date +%s) + 1500 ))
while [ "$(date +%s)" -lt "$end" ] && [ "$n" -lt 40 ]; do n=$((n+1)); s=$(date +%s)
  timeout 300 python3 -I "k-$v/scripts/two-phones.py" --selftest > st.log 2>&1; c=$?
  [ $c = 0 ] || { bad=$((bad+1)); grep -q "already answers" st.log && same=$((same+1)); }
  echo "SEE| selftest $v $2 go $n exit $c $(( $(date +%s) - s )) s $([ $c = 0 ] || tail -1 st.log | cut -c1-200)"
done
echo "SEE| selftest $v $2 ports TOTAL $bad of $n failed, $same with 'already answers'"
