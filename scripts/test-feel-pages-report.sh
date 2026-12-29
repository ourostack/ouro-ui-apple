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

# A shut Duo has only half runs when its tests always fail there: the newest is used, or each build says the same again.
duo="$work/now/feel-pages-Shop--iPhone-Duo"
for seen in "$duo" "$work/half"; do
  pages "$seen" Wheel
  for by in 0 100; do
    printf 'Window (Main), 0x1, {{0.0, 0.0}, {400.0, 800.0}}\n  ScrollView, 0x2, {{0.0, 0.0}, {400.0, 800.0}}\n    Button, 0x3, {{20.0, %s.0}, {300.0, 50.0}}, label: '"'Send'"'\n    Button, 0x4, {{20.0, %s.0}, {300.0, 50.0}}, label: '"'Undo'"'\n' $((500 - by)) $((840 - by)) > "$seen/$by.txt"
  done
  printf '[{"attachments":[{"suggestedHumanReadableName":"feel-page Main job 1: Wheel 0.txt","exportedFileName":"0.txt"},{"suggestedHumanReadableName":"feel-page Main job 1: Wheel 1.txt","exportedFileName":"100.txt"}]}]' > "$seen/manifest.json"
done
printf '{"artifacts":[%s]}' "$(one false 2026-12-03T00:00:00Z 8 main)" > "$work/artifacts.json"
report "$work/now" "only half runs on a shut Duo"
says "only half runs on a shut Duo" "It was like this in the last build too."
says "only half runs on a shut Duo" "No earlier build's pages to compare with"
printf '{"artifacts":[%s,%s]}' "$(one false 2026-12-03T00:00:00Z 8 main)" "$(one false 2026-12-02T00:00:00Z 7 main)" > "$work/artifacts.json"
report "$work/now" "a half run on a shut Duo after a whole one"
says "a half run on a shut Duo after a whole one" "It was like this in the last build too."
rm -r "$duo"
printf '{"artifacts":[%s]}' "$(one false 2026-12-02T00:00:00Z 7 main)" > "$work/artifacts.json"
: > "$work/now/$name/partial"
report "$work/now" "half of this run"
says "half of this run" "**Not every page was saved**"
says "half of this run" "1, with no earlier main job to compare"

# A shut Duo's pages say whether the main screen fits it, against its own last run, and never stand in for the phone's (#736).
says "half of this run" "No pages from a shut iPhone Duo"
rm "$work/now/$name/partial"
duo="$work/now/feel-pages-Shop--iPhone-Duo"
pages "$duo" Wheel Sent
report "$work/now" "a shut Duo"
says "a shut Duo" "Seen on iPhone-17."
says "a shut Duo" "\`Wheel\` fits a shut iPhone Duo when the app opens."
grep -q "No pages from" "$work/out" && fail "a shut Duo: it says there are none"
: > "$duo/partial"
report "$work/now" "half of a Duo's run"
says "half of a Duo's run" "wasn't checked after its main job"
says "half of a Duo's run" "**2 → 1**"
rm -r "$work/now/$name"
report "$work/now" "only a Duo"
says "only a Duo" "Seen on iPhone-Duo."
pages "$work/now/$name" Wheel Sent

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

# What asks more of people than the last build did goes on one issue, and nothing goes there otherwise.
cat > "$work/bin/gh" <<'GH'
#!/bin/sh
[ -z "${REFUSED:-}" ] || exit 1
if [ "$1 $2" = "issue list" ]; then cat "$WORK/issues.json"; exit; fi
echo "$*" >> "$WORK/told"
while [ "$1" != --body-file ]; do shift; done; cat "$2" >> "$WORK/told"
GH
tell() { : > "$work/told"; WORK="$work" PATH="$work/bin:$PATH" GH_REPO=o/shop RUN_ID=9 APP_REF=abc TITLE="Shop pages: too much?" sh "$here/feel-pages-tell.sh" "$1" > "$work/log" 2>&1 || fail "$2: it stopped with an error"; cp "$work/told" "$work/out"; }
echo '[]' > "$work/issues.json"
python3 -I "$here/feel-too-much.py" "$work/earlier" "$work/now/$name" --grew "$work/grew.md" > /dev/null
tell "$work/grew.md" "a longer main job"
says "a longer main job" "issue create --title Shop pages: too much?"
says "a longer main job" "The main job takes more taps: 1 → 2."
says "a longer main job" "Is each of these worth it?"
echo '[{"number":3,"title":"Shop pages: too much? No"},{"number":4,"title":"Shop pages: too much?"}]' > "$work/issues.json"
tell "$work/grew.md" "an issue already open"
says "an issue already open" "issue comment 4 "
export REFUSED=1; tell "$work/grew.md" "no right to write"; unset REFUSED
grep -q "::warning" "$work/log" || fail "no right to write: does not say so"
python3 -I "$here/feel-too-much.py" "$work/now/$name" "$work/earlier" --grew "$work/grew.md" > /dev/null
tell "$work/grew.md" "a shorter main job"
[ ! -s "$work/told" ] || fail "a shorter main job: it told somebody"
tell "$work/no-such-file" "a report that stopped"
[ ! -s "$work/told" ] || fail "a report that stopped: it told somebody"
echo "The report of an app's pages compares with the last build and never fails: passed"
