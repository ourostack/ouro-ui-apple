#!/bin/sh
# Checks scripts/ci-wait-for-build.sh against a fake `gh`, offline: sh scripts/test-ci-wait-for-build.sh
set -u
here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
mkdir -p "$work/bin"
# The fake prints what the real call's --jq would: artifact names, or "<run_attempt> <conclusion>" for the build job.
cat > "$work/bin/gh" <<'GH'
#!/bin/sh
case "$*" in
  # FAKE_LISTED_AFTER: the upload is listed only from that call on, as the real API does a while after an upload.
  *"/artifacts"*)
    n=$(( $(cat "$FAKE_CALLS" 2>/dev/null || echo 0) + 1 )); echo "$n" > "$FAKE_CALLS"
    [ "$n" -ge "${FAKE_LISTED_AFTER:-1}" ] && printf '%s\n' $FAKE_ARTIFACTS ;;
  *"/jobs"*) echo "$FAKE_BUILD" ;;
esac
GH
chmod +x "$work/bin/gh"
P=gallery-tests-abc-xcode-26.6-17F113-attempt-
failures=0
# check <what> <attempt> <artifacts> <build state> <expected name, or "fail"> [<artifacts call that first lists them>]
check() {
  out="$work/out.$$"; : > "$out"; : > "$work/calls"
  PATH="$work/bin:$PATH" GITHUB_REPOSITORY=o/r GITHUB_RUN_ID=1 GITHUB_RUN_ATTEMPT="$2" GITHUB_OUTPUT="$out" \
    FAKE_ARTIFACTS="$3" FAKE_BUILD="$4" FAKE_LISTED_AFTER="${6:-1}" FAKE_CALLS="$work/calls" WAIT_RECHECK=0 WAIT_POLL=0 WAIT_LISTED_CHECKS=3 \
    sh "$here/ci-wait-for-build.sh" "$P" "Gallery build for testing" > "$work/log" 2>&1 && status=0 || status=$?
  got="$(sed -n 's/^name=//p' "$out")"
  if [ "$5" = fail ]; then
    if [ "$status" -ne 0 ] && [ -z "$got" ]; then echo "ok: $1"; else echo "FAIL: $1 (wanted a failure, got '$got')"; failures=$((failures + 1)); fi
  elif [ "$status" -eq 0 ] && [ "$got" = "$5" ]; then echo "ok: $1"
  else echo "FAIL: $1 (wanted $5, got '$got', status $status)"; cat "$work/log"; failures=$((failures + 1)); fi
}
check "this attempt's build" 1 "${P}1" "1 success" "${P}1"
check "re-run failed jobs: the carried-over build is listed with this attempt's number (#79)" 2 "${P}1" "2 success" "${P}1"
check "re-run failed jobs, listed with the attempt it ran in" 3 "${P}1" "1 success" "${P}1"
check "the newest earlier build" 3 "${P}1 ${P}2" "3 success" "${P}2"
check "a rebuilt attempt uses its own build" 2 "${P}1 ${P}2" "2 success" "${P}2"
check "the build failed" 2 "" "2 failure" fail
check "an upload the API lists only a few looks after the build succeeded" 1 "${P}1" "1 success" "${P}1" 4
check "an upload never listed fails after its looks" 1 "${P}1" "1 success" fail 99
check "the build succeeded for another Xcode" 1 "gallery-tests-abc-xcode-27.0-1A1-attempt-1" "1 success" fail

# Exercise the actual unpack branches from both shard jobs with whole, truncated and unavailable downloads.
workflow="$here/../.github/workflows/ci.yml"
mkdir -p "$work/shard/scripts" "$work/shard/.build" "$work/products/Products"
ln -s "$here/ci-unpack-build.sh" "$work/shard/scripts/ci-unpack-build.sh"
ln -s "$here/ci-broken-runner.sh" "$work/shard/scripts/ci-broken-runner.sh"
echo test > "$work/products/Products/test.xctestrun"
tar -cf "$work/whole.tar" -C "$work/products" Products
cat > "$work/bin/gh" <<'GH'
#!/bin/sh
[ "${FAKE_DOWNLOAD:-ok}" = ok ] || exit 1
while [ "$1" != -D ]; do shift; done
cp "$FAKE_TAR" "$2/$FAKE_NAME"
GH
chmod +x "$work/bin/gh"
for suite in gallery feel; do
  awk -v suite="$suite" '
    $0 ~ "if ! sh scripts/ci-unpack-build.sh .build/" suite "-products.tar" { on=1 }
    on { print substr($0, 11); if ($0 ~ /^          fi$/) exit }
  ' "$workflow" | sed 's/${{ steps.artifact.outputs.name }}/artifact/g' > "$work/shard/step.sh"
  for case in whole retry corrupt unavailable; do
    for requeued in 0 1; do
      rm -rf "$work/shard/.build"; mkdir -p "$work/shard/.build"; : > "$work/env"
      if [ "$case" = whole ]; then cp "$work/whole.tar" "$work/shard/.build/$suite-products.tar"
      else echo truncated > "$work/shard/.build/$suite-products.tar"; fi
      if [ "$case" = corrupt ]; then echo truncated > "$work/again.tar"; else cp "$work/whole.tar" "$work/again.tar"; fi
      if [ "$case" = unavailable ]; then download=fail; else download=ok; fi
      if (cd "$work/shard" && PATH="$work/bin:$PATH" GITHUB_ENV="$work/env" OURO_REQUEUED="$requeued" \
        GITHUB_RUN_ID=1 GITHUB_REPOSITORY=o/r FAKE_TAR="$work/again.tar" FAKE_NAME="$suite-products.tar" \
        FAKE_DOWNLOAD="$download" sh step.sh > "$work/log" 2>&1); then status=0; else status=$?; fi
      if [ "$case" = whole ] || [ "$case" = retry ]; then
        if [ "$status" -eq 0 ] && [ ! -s "$work/env" ] && [ -f "$work/shard/.build/$([ "$suite" = gallery ] && echo gallery || echo feel-fixture)/Build/Products/test.xctestrun" ]; then
          echo "ok: $suite $case, requeued=$requeued"
        else echo "FAIL: $suite $case, requeued=$requeued"; cat "$work/log"; failures=$((failures + 1)); fi
      elif [ "$requeued" = 0 ] && [ "$status" -eq 0 ] && grep -q '^OURO_BROKEN_RUNNER=1$' "$work/env" && grep -q 'ouro-ci: broken runner' "$work/log"; then
        echo "ok: $suite $case requeues"
      elif [ "$requeued" = 1 ] && [ "$status" -ne 0 ] && [ ! -s "$work/env" ]; then
        echo "ok: $suite $case fails on the fresh runner"
      else echo "FAIL: $suite $case, requeued=$requeued"; cat "$work/log"; failures=$((failures + 1)); fi
    done
  done
done
# A failed action must not fail the job before the recovery step can mark it.
awk '/^      - id: download$/ { on=1; n++; next } on && /^      - name: Unpack the build$/ { on=0 } on { print > (dir "/download" n) }' dir="$work" "$workflow"
for n in 1 2; do
  if grep -q '^        uses: actions/download-artifact@v4$' "$work/download$n" &&
     grep -q '^        continue-on-error: true$' "$work/download$n" &&
     grep -q "steps.download.outcome == 'failure'" "$work/download$n"; then
    sed -n 's/^        run: //p' "$work/download$n" > "$work/shard/step.sh"
    for requeued in 0 1; do
      : > "$work/env"
      if (cd "$work/shard" && GITHUB_ENV="$work/env" OURO_REQUEUED="$requeued" sh step.sh > "$work/log" 2>&1); then status=0; else status=$?; fi
      if [ "$requeued" = 0 ] && [ "$status" -eq 0 ] && grep -q '^OURO_BROKEN_RUNNER=1$' "$work/env"; then
        echo "ok: download $n failure requeues"
      elif [ "$requeued" = 1 ] && [ "$status" -ne 0 ] && [ ! -s "$work/env" ]; then
        echo "ok: download $n failure on the fresh runner fails"
      else echo "FAIL: download $n, requeued=$requeued"; cat "$work/log"; failures=$((failures + 1)); fi
    done
  else echo "FAIL: download $n recovery wiring"; failures=$((failures + 1)); fi
done
test "$failures" -eq 0
