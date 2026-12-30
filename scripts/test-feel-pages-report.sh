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

# The words nobody has read are read by a fresh reader, and a line that stops it is told once (#744).
spoken() {  # spoken <folder> <page>=<line>...: a page that says one line, or <page>=<line>|<what its picture shows>
  rm -rf "$1"; mkdir -p "$1"; folder="$1"; shift; n=0; list=""
  for page in "$@"; do
    n=$((n + 1))
    printf 'Window (Main), 0x1, {{0.0, 0.0}, {400.0, 800.0}}\n  StaticText, 0x2, {{20.0, 90.0}, {300.0, 20.0}}, label: '"'%s'"'\n' "$(printf '%s' "${page#*=}" | cut -d'|' -f1)" > "$folder/$n.txt"; printf '%s' "${page##*[=|]}" > "$folder/$n.png"
    part="$(printf '%s' "$list" | grep -o "feel-page ${page%%=*} [0-9]*.txt" | wc -l | tr -d ' ')"  # a page given twice is a long one, in two parts
    for kind in txt png; do list="$list,{\"suggestedHumanReadableName\":\"feel-page ${page%%=*} $part.$kind\",\"exportedFileName\":\"$n.$kind\",\"timestamp\":$n}"; done
  done
  printf '[{"attachments":[%s]}]' "${list#,}" > "$folder/manifest.json"
}
cat > "$work/bin/gh" <<'GH'
#!/bin/sh
if [ "$1" = api ]; then [ -f "$WORK/records.json" ] || exit 1; cat "$WORK/records.json"; exit; fi
if [ "$1 $2 $3" = "run download 7" ]; then while [ "$1" != --dir ]; do shift; done; cp "$WORK/last.json" "$2/read.json"; exit; fi
exit 1
GH
# The critic: it can't make sense of any line with "owner" in it, and reads no picture that says "unreadable".
cat > "$work/critic.mjs" <<'JS'
import fs from 'node:fs';
const [flow, ...rest] = process.argv.slice(2), flag = (name) => rest[rest.indexOf(`--${name}`) + 1];
fs.writeFileSync(`${process.env.WORK}/asked`, JSON.stringify([...process.argv.slice(3), process.env.GH_TOKEN ?? 'no GitHub token']));
const frames = fs.readdirSync(flow).sort().map((file, i) => ({ id: `s1-f${i + 1}`, says: fs.readFileSync(`${flow}/${file}`, 'utf8') }));
const read = frames.filter((f) => f.says !== 'unreadable');
const confusing = read.filter((f) => /owner|soon|^[^a-z]*$|Jan/.test(f.says)).map((f) => ({ quote: f.says, why: 'Who is @that &commat;x? www.a.example https://b.example/x GH-12', stopped: /owner|^[^a-z]*$|Jan/.test(f.says), frames: [f.id] }));
fs.mkdirSync(flag('out'), { recursive: true });
fs.writeFileSync(`${flag('out')}/reader-report.json`, JSON.stringify({ frames, errors: read.length < frames.length ? [{ error: 'no answer' }] : [], reader: read.length ? [{ frames: read.map((f) => f.id), confusing, unnecessary: [], forNow: [], questions: ['Whose is it?'] }] : [] }));
process.exit(1);
JS
read_words() { rm -f "$work/asked" "$work/new.json"; : > "$work/grew.md"; WORK="$work" PATH="$work/bin:$PATH" GH_REPO=o/shop GH_TOKEN=writes BRANCH=main MAIN=main RUN_ID=9 NAME="Shop pages" PURPOSE="sells hats" READER="You like hats." COPILOT_GITHUB_TOKEN="${KEY-key}" \
  python3 -I "$here/feel-pages-read.py" "$work/said" --critic "$work/critic.mjs" --record "$work/new.json" --grew "$work/grew.md" > "$work/out" 2>"$work/err" || fail "$1: it stopped with an error: $(cat "$work/err")"; }
next() { cp "$work/new.json" "$work/last.json"; printf '{"artifacts":[%s]}' "$(one false 2026-12-02T00:00:00Z 7 main)" > "$work/records.json"; }
told() { [ "$(grep -c "^- On" "$work/grew.md")" = "$2" ] || { cat "$work/grew.md"; fail "$1: it didn't tell $2 lines"; }; }
said="$work/said/$name"
spoken "$said" "Home=Hats, 3 left" "Slow=Only the owner can see it" "Sent=Coming soon"

read_words "a record it cannot list"
says "a record it cannot list" "**Nobody read this build's words**"
[ ! -e "$work/asked" ] && [ ! -e "$work/new.json" ] || fail "a record it cannot list: it read, or forgot what had been read"

echo '{"artifacts":[]}' > "$work/records.json"
KEY=''; read_words "no key"; unset KEY
says "no key" "**Nobody read the words on these pages**: \`Home\`, \`Slow\`, \`Sent\`"
says "no key" 'passes no `COPILOT_GITHUB_TOKEN`'
told "no key" 0; next

read_words "the first read, after a build nobody could read"
told "the first read" 1
grep -q "no GitHub token" "$work/asked" || fail "the first read: the reader was given the token that writes issues"
says "the first read" "- On \`Slow\`: \`Only the owner can see it\` Who is that & commat;x? … … GH 12"
says "the first read" "Coming soon"
grep -q '"--purpose","sells hats","--reader","You like hats."' "$work/asked" && grep -q '"--app","Shop"' "$work/asked" || fail "the first read: the reader wasn't told what the app is and who holds the phone"
next

spoken "$said" "Home=Hats, 2 left" "Slow=Only the owner can see it" "Sent=Coming soon"
read_words "only a number changed"
says "only a number changed" "nobody read them again"
[ ! -e "$work/asked" ] || fail "only a number changed: it asked a reader"

spoken "$said" "Home=Caps" "Slow=Only the owner can see it" "Sent=Ask the owner"
read_words "two pages changed"
told "two pages changed" 1
grep -q "Ask the owner" "$work/grew.md" || fail "two pages changed: it told the wrong line"
next

spoken "$said" "Home=Caps" "Slow=Wait a moment" "Sent=Ask the owner"
read_words "a line taken out"; told "a line taken out" 0; next
spoken "$said" "Home=Caps" "Slow=Only the owner can see it" "Sent=Ask the owner"
read_words "the line comes back"; told "the line comes back" 0; next

spoken "$said" "Home=Gloves for an owner" "Slow=unreadable"; : > "$said/partial"
read_words "half a read of half a run"
told "half a read of half a run" 1
says "half a read of half a run" "**Nobody read the words on this page**: \`Slow\`"
next; spoken "$said" "Home=Gloves for an owner" "Slow=unreadable" "Sent=Ask the owner"
read_words "the rest of it"
says "the rest of it" "**Nobody read the words on this page**: \`Slow\`"
told "the rest of it" 0

# What a reader is stopped by is told whichever page it is on, once, and only a line on the issue counts as told.
echo '{"artifacts":[]}' > "$work/records.json"
spoken "$said" "Home=Our own Mac" "Sent=Hats"; read_words "a line the first reader passed over"; told "a line the first reader passed over" 0; next
spoken "$said" "Home=Our own Mac|Our owner" "Sent=Caps"; read_words "a page read before"; told "a page read before" 1; next
read_words "the same picture again"; told "the same picture again" 0
spoken "$said" "Home=Ask the owner" "Sent=Caps"; read_words "a short line"; told "a short line" 1; next
spoken "$said" "Home=Ask the owner of the relay for its key" "Sent=Caps"; read_words "a longer line that holds it"; told "a longer line that holds it" 1; next
spoken "$said" "Home=Ask the owner of the relay for its key" "Sent=Gloves"
read_words "a rerun of the run that told it"; told "a rerun of the run that told it" 0; next
spoken "$said" "Home=Boots"; read_words "an old build run again"; next; read_words "an old build run a third time"; next
spoken "$said" "Home=Ask the owner of the relay for its key" "Sent=Gloves"; read_words "the newest build after it"; told "the newest build after it" 0
[ ! -e "$work/asked" ] || fail "the newest build after it: it forgot what had been read"
spoken "$said" "Home=Ask the owner of the relay for its key|Ask the owner … its key"; rm -f "$work/last.json"; echo '{"read":[],"told":["asktheowneroftherelayforitskey"]}' > "$work/last.json"
read_words "a quote that skips the middle"; told "a quote that skips the middle" 0
spoken "$said" "Home=Ask the owner of the relay for its key|Ask an owner of the relay for its key"
read_words "a quote with a slip in it"; told "a quote with a slip in it" 0
for line in "Ask the owner of the relay not for its key" "Ask the owner of the relay for its key Relay"; do
  spoken "$said" "Home=Ask the owner of the relay for its key|$line"; read_words "$line"; told "$line" 1
done

spoken "$said" "Home=Boots" "Sent=The owner"
read_words "an issue nobody can write to"; told "an issue nobody can write to" 1
WORK="$work" PATH="$work/bin:$PATH" GH_REPO=o/shop RUN_ID=9 APP_REF=abc TITLE="Shop pages: too much?" READ="$work/new.json" sh "$here/feel-pages-tell.sh" "$work/grew.md" > "$work/log" 2>&1 || fail "an issue nobody can write to: it stopped with an error"
[ ! -e "$work/new.json" ] || fail "an issue nobody can write to: its lines count as told"

# A shut iPhone Duo's pages are for whether the main screen fits it (#736), so the phone's own are read, whichever name comes first.
echo '{"artifacts":[]}' > "$work/records.json"; mv "$work/said" "$work/said-17"
spoken "$work/said/feel-pages-Shop--iPhone-SE" "Home=Hats" "Sent=Ask the owner"; spoken "$work/said/feel-pages-Shop--iPhone-Duo" "Home=Boots"
read_words "a shut Duo beside an iPhone SE"; told "a shut Duo beside an iPhone SE" 1
rm -r "$work/said/feel-pages-Shop--iPhone-SE"; read_words "only a shut Duo"
says "only a shut Duo" "read one page: \`Home\`"
rm -r "$work/said"; mv "$work/said-17" "$work/said"

# A page nobody can read by its words is still read, or named.
echo '{"artifacts":[]}' > "$work/records.json"
spoken "$said" "Home=|Drawn by its owner" "Offline=No answer"; rm "$said/2.png"
python3 -I - "$said/manifest.json" <<'PY'
import json, sys
tests = json.load(open(sys.argv[1]))
tests[0]["attachments"] = [a for a in tests[0]["attachments"] if a["exportedFileName"] != "2.png"]
json.dump(tests, open(sys.argv[1], "w"))
PY
read_words "words only in the picture"; told "words only in the picture" 1
says "words only in the picture" "**Nobody could read \`Offline\`**"
next; read_words "words only in the picture, again"; told "words only in the picture, again" 0
[ ! -e "$work/asked" ] || fail "words only in the picture, again: it asked a reader"
says "words only in the picture, again" "Nothing here can tell whether words that are only in a picture changed"

# A line with no letters is a line too, but a date that moves on isn't a new one.
echo '{"artifacts":[]}' > "$work/records.json"
for line in "Sat 3 Jan" "404" "👻"; do spoken "$said" "Home=Hats $line x|$line"; rm -f "$work/asked"; read_words "$line"; told "$line" 1; next; done
spoken "$said" "Home=Boots|Sun 4 Jan"; read_words "the next day"; told "the next day" 0

# A quote counts as told only when the line it is of was told, and a longer number isn't a new line.
seen() { rm -f "$work/last.json" "$work/new.json"; echo "{\"read\":[],\"told\":[\"$1\"]}" > "$work/new.json"; next; }
seen send; spoken "$said" "Home=Send|Only the sender or owner can open it"; read_words "a line that holds a told word"; told "a line that holds a told word" 1
seen ownerkey; spoken "$said" "Home=Owner key" "Relay=Owner cannot be reached by anyone here|owner"
printf "    StaticText, 0x3, {{20.0, 190.0}, {300.0, 20.0}}, label: 'Owner key'\n" >> "$said/2.txt"
read_words "a word of a told line and a new one"; told "a word of a told line and a new one" 1; next
spoken "$said" "Home=Boots|Owner key" "Relay=Hats"; read_words "the told line"; told "the told line" 0
seen 0; spoken "$said" "Home=Boots 10|10"; read_words "a number with another digit"; told "a number with another digit" 0

# What a reader said is in the summary even when no unread page was finished, with only the pages it had.
seen nothing; spoken "$said" "Home=Boots" "Slow=unreadable"; read_words "one of two pages"; next
spoken "$said" "Home=Boots|Boots for an owner" "Slow=unreadable"; read_words "a line on a page read before"; told "a line on a page read before" 1
says "a line on a page read before" "- On \`Home\`: \`Boots for an owner\`"
says "a line on a page read before" "had never seen the app read one page: \`Home\`"
if grep -q "nobody read them again" "$work/out"; then fail "a line on a page read before: it says nobody read it"; fi

# Half of a long page without its picture isn't a page somebody read.
spoken "$said" "Long=Gloves" "Long=Mittens"; sed 's/,{"suggestedHumanReadableName":"feel-page Long 1.png","exportedFileName":"2.png","timestamp":2}//' "$said/manifest.json" > "$work/m" && mv "$work/m" "$said/manifest.json"
read_words "half a page"; says "half a page" "**Nobody could read \`Long\` (only a part of it was read)**"; says "half a page" "read one page: part of \`Long\`"
spoken "$said" "Long=Gloves" "Long=unreadable"; read_words "half an answer"; next
says "half an answer" "this page**: \`Long\` (only a part of it was read)."; says "half an answer" "read one page: part of \`Long\`"
spoken "$said" "Long=Gloves" "Long=Mittens"; read_words "all of the page"; says "all of the page" "had never seen the app read one page: \`Long\`"

spoken "$said" "Home=Hats"; read_words "a field"; next
printf "    TextField, 0x3, {{20.0, 290.0}, {300.0, 40.0}}, placeholderValue: 'Only the owner can type'\n" >> "$said/1.txt"
read_words "a field that asks for something new"
[ -e "$work/asked" ] || fail "a field that asks for something new: nobody read it"

echo "The report of an app's pages compares with the last build and never fails: passed"
