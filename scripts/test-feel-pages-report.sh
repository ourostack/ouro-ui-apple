#!/bin/sh
# Checks feel-pages-report.sh offline, with a stand-in for gh: sh scripts/test-feel-pages-report.sh
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
fail() { echo "FAIL: $1"; cat "$work/out"; exit 1; }
says() { grep -qF -- "$2" "$work/out" || fail "$1: does not say \"$2\""; }

# pages <folder> <step>...: one saved picture and tree for each step of the main job.
pages() {
  mkdir -p "$1"; folder="$1"; shift; n=0; list=""
  for step in "$@"; do
    n=$((n + 1))
    printf 'Window (Main), 0x1, {{0.0, 0.0}, {400.0, 800.0}}\n' > "$folder/$n.txt"; : > "$folder/$n.png"
    for kind in txt png; do list="$list,{\"suggestedHumanReadableName\":\"feel-page Main job $n: $step 0.$kind\",\"exportedFileName\":\"$n.$kind\",\"timestamp\":$n}"; done
  done
  printf '[{"attachments":[%s]}]' "${list#,}" > "$folder/manifest.json"
}
name="feel-pages-Shop--iPhone-17"
pages "$work/now/$name" Wheel Sent
pages "$work/earlier" Wheel "Who gets it" Sent

# gh: lists what $work/artifacts.json holds, and downloads run 7's pages only.
mkdir "$work/bin"
cat > "$work/bin/gh" <<'GH'
#!/bin/sh
if [ "$1" = api ]; then [ -f "$WORK/artifacts.json" ] || exit 1; cat "$WORK/artifacts.json"; exit; fi
if [ "$1 $2 $3" = "run download 8" ] && [ -d "$WORK/half" ]; then while [ "$1" != --dir ]; do shift; done; mkdir -p "$2"; cp "$WORK"/half/* "$2"; exit; fi
if [ "$1 $2 $3" = "run download 7" ]; then while [ "$1" != --dir ]; do shift; done; mkdir -p "$2"; cp "$WORK"/earlier/* "$2"; exit; fi
exit 1
GH
chmod +x "$work/bin/gh"
report() { WORK="$work" PATH="$work/bin:$PATH" GH_REPO=o/shop BRANCH=main MAIN=main RUN_ID=9 sh "$here/feel-pages-report.sh" "$1" > "$work/out" 2>"$work/err" || fail "$2: it stopped with an error: $(cat "$work/err")"; }
one() { printf '{"expired":%s,"created_at":"%s","workflow_run":{"id":%s,"head_branch":"%s","repository_id":1,"head_repository_id":%s}}' "$1" "$2" "$3" "$4" "${5:-1}"; }

report "$work/none" "no pages"
says "no pages" "This run saved no pages."
says "no pages" "its simulator may not have started"

report "$work/now" "artifacts it cannot list"
says "artifacts it cannot list" "GitHub wouldn't list"
says "artifacts it cannot list" "1, with no earlier main job to compare"
says "artifacts it cannot list" "Seen on iPhone-17."

# Never this run's own, a later run's, another branch's, an expired one or a fork's: only run 7 is an earlier build.
printf '{"artifacts":[%s,%s,%s,%s,%s,%s]}' "$(one false 2026-12-05T00:00:00Z 9 main)" "$(one false 2026-12-04T00:00:00Z 8 someones-branch)" \
  "$(one true 2026-12-03T00:00:00Z 8 main)" "$(one false 2026-12-01T00:00:00Z 8 main 2)" "$(one false 2026-12-06T00:00:00Z 11 main)" "$(one false 2026-12-02T00:00:00Z 7 main)" > "$work/artifacts.json"
report "$work/now" "an earlier build"
says "an earlier build" "https://github.com/o/shop/actions/runs/7"
says "an earlier build" "**2 → 1**"
says "an earlier build" "gh run download 9 -R o/shop -n '$name' -D now"

# Half a run is never what a build is compared with, and is never itself compared.
pages "$work/half" Wheel; : > "$work/half/partial"
printf '{"artifacts":[%s,%s]}' "$(one false 2026-12-03T00:00:00Z 8 main)" "$(one false 2026-12-02T00:00:00Z 7 main)" > "$work/artifacts.json"
report "$work/now" "half an earlier run"
says "half an earlier run" "https://github.com/o/shop/actions/runs/7"
says "half an earlier run" "**2 → 1**"
: > "$work/now/$name/partial"
report "$work/now" "half of this run"
says "half of this run" "**Not every page was saved**"
says "half of this run" "1, with no earlier main job to compare"

# The pages are kept when the machine stopped the tests' step before it read them, and marked as perhaps not all.
# shellcheck disable=SC2016
printf '#!/bin/sh\nwhile [ "$1" != --output-path ]; do shift; done; cp "$WORK"/earlier/* "$2"\n' > "$work/bin/xcrun"; chmod +x "$work/bin/xcrun"
mkdir -p "$work/feel/feel-attempt-1.xcresult"
WORK="$work" PATH="$work/bin:$PATH" sh "$here/feel-pages-save.sh" "$work/feel" "$work/saved" > "$work/out"
[ -f "$work/saved/manifest.json" ] && [ -e "$work/saved/partial" ] || fail "a stopped step: its pages are lost, or not marked"
: > "$work/feel/whole"
WORK="$work" PATH="$work/bin:$PATH" sh "$here/feel-pages-save.sh" "$work/feel" "$work/all" > "$work/out"
[ -f "$work/all/manifest.json" ] && [ ! -e "$work/all/partial" ] || fail "a whole run: its pages are lost, or marked partial"
WORK="$work" PATH="$work/bin:$PATH" sh "$here/feel-pages-save.sh" "$work/nothing" "$work/none-saved" > "$work/out" || fail "no results: it stopped with an error"
echo "The report of an app's pages compares with the last build and never fails: passed"
