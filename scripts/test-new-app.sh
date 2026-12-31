#!/bin/bash
# scripts/new-app.sh without a network or a Mac: which template it takes, what it refuses, and what a failure leaves behind.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
bad() { echo "test-new-app: $1" >&2; cat "$work/out" >&2 || true; exit 1; }
says() { grep -qF -- "$1" "$work/out" || bad "it doesn't say: $1"; }

# This package, released at the version its README names, then changed.
kit="$work/kit"
mkdir -p "$kit/scripts" "$kit/Templates"
cp "$root/README.md" "$root/Package.swift" "$kit/"
cp "$root/scripts/new-app.sh" "$kit/scripts/"
cp -R "$root/Templates/App" "$kit/Templates/App"
version=$(sed -nE 's/.*ouro-ui-apple\.git", exact: "([^"]+)".*/\1/p' "$root/README.md" | head -1)
git -C "$kit" init -q
git -C "$kit" add README.md Package.swift scripts
git -C "$kit" commit -qm "Before the template"
git -C "$kit" tag "v$version"

# The service, and a gh that knows only it. $FAILS names the call that fails.
mkdir -p "$work/bin" "$work/service/apps/idea-board/src"
printf 'export const BOARDS: Record<string, BoardConfig> = {\n  rehearsal: { owner: "Slugger", repo: "ourostack/x", builds: false },\n};\n' > "$work/service/apps/idea-board/src/boards.ts"
git -C "$work/service" init -q
git -C "$work/service" add .
git -C "$work/service" commit -qm "Boards"
git clone -q --bare "$work/service" "$work/service.git"
cat > "$work/bin/gh" <<GH
#!/bin/bash
if [ "\${FAILS:-}" = "\$2" ]; then echo "gh: no" >&2; exit 1; fi
case \$2 in
  merge) : ;;
  clone) git clone -q "$work/service.git" "\$4"; if [ "\${FAILS:-}" = push ]; then git -C "\$4" remote set-url --push origin "$work/nowhere"; fi ;;
  list) cat "$work/prs" 2>/dev/null || true ;;
  create) echo https://example.com/pr >> "$work/prs"; echo https://example.com/pr ;;
esac
GH
chmod +x "$work/bin/gh"
export PATH="$work/bin:$PATH"
new() { "$kit/scripts/new-app.sh" "$@" > "$work/out" 2>&1; }
cd "$work"

if new "Tide Times" --no-board; then bad "it made an app from a template its version doesn't have"; fi
says "came before this template"
[ ! -e tide-times ] || bad "it left a folder"

git -C "$kit" add Templates
git -C "$kit" commit -qm "The template"
git -C "$kit" tag -f "v$version" > /dev/null
echo "not released" >> "$kit/Templates/App/README.md"
touch "$kit/Templates/App/.DS_Store"
new "Tide Times" --no-board || bad "it didn't make an app"
! grep -rq "not released" tide-times || bad "the app has a template newer than its version"
! grep -rniE "starter.?app|OURO_UI_VERSION" tide-times || bad "a name from the template is left"
new "Low Tide" --no-board --ouro-ui kit || bad "it didn't make an app from a checkout"
grep -q "not released" low-tide/README.md || bad "--ouro-ui didn't take the checkout's template"
grep -qF "path: \"$(cd "$kit" && pwd)\"" low-tide/project.yml || bad "--ouro-ui isn't from where the script ran"
[ ! -e low-tide/.DS_Store ] || bad "it copied a file git doesn't know"
if new "Tide Times" --no-board; then bad "it wrote over a folder"; fi
if new "Ouro HX" --no-board; then bad "it took the name of a part of Ouro UI"; fi
if new "Tide Times" --repo; then bad "it took --repo with nothing after it"; fi

! grep -rniE "ouro.?ui.?version" tide-times || bad "the version isn't filled in"

# A name with the template's own words in it reads as typed, everywhere.
for app in "My StarterApp" "My Starter App" "Starter App"; do
  at=$(printf %s "$app" | tr 'A-Z ' 'a-z-')
  new "$app" --no-board || bad "it didn't make $app"
  [ "$(head -1 "$at/README.md")" = "# $app" ] || bad "$app has another name in its README"
  for file in project.yml .github/workflows/ci.yml Sources/App.swift Sources/IdeaBoard.swift; do
    grep -qF "\"$app\"" "$at/$file" || bad "$app has another name in $file"
  done
  grep -qF "\"$at\"" "$at/Sources/IdeaBoard.swift" || bad "$app has another board"
done

# The release's template, from a clone that doesn't have the tag, leaves that clone's history as it was.
git -C "$kit" commit -qm "After the release" --allow-empty
git clone -q --no-tags "file://$kit" "$work/person"
before=$(git -C "$work/person" rev-list --count HEAD)
"$work/person/scripts/new-app.sh" "Spring Tide" --no-board > "$work/out" 2>&1 || bad "it couldn't get the release"
[ -f spring-tide/project.yml ] || bad "no app from a release it had to get"
[ "$(git -C "$work/person" rev-list --count HEAD) $(git -C "$work/person" rev-parse --is-shallow-repository)" = "$before false" ] || bad "it cut the clone's history short"
git -C "$work/person" remote set-url origin "$work/nowhere"
if "$work/person/scripts/new-app.sh" "Slack Tide" --no-board > "$work/out" 2>&1; then bad "it went on without the release"; fi
says "nothing was made"
[ ! -e slack-tide ] || bad "it left a folder without the release"

if FAILS=clone new "Ebb clone" --repo ourostack/ebb-clone --owner Ari; then bad "it went on without the service"; fi
says "Nothing was made"
[ ! -e ebb-clone ] || bad "it made an app before it knew its name was free"

for step in push list create; do
  rm -f "$work/prs"
  app="Ebb $step" at="ebb-$step"
  # The list is only read for a branch that an earlier run left.
  if [ $step = list ]; then
    if FAILS=create new "$app" --repo "ourostack/$at" --owner Ari; then bad "create failed and it said nothing"; fi
    rm -rf "$at"
  fi
  if FAILS=$step new "$app" --repo "ourostack/$at" --owner Ari; then bad "$step failed and it said nothing"; fi
  says "--only-board"
  [ -f "$at/project.yml" ] || bad "no app after $step failed"
  if new "$app" --repo "ourostack/$at" --owner Ari; then bad "it made $app twice"; fi
  says "--only-board"
  new "$app" --repo "ourostack/$at" --owner Ari --only-board || bad "it couldn't go on after $step failed"
  new "$app" --repo "ourostack/$at" --owner Ari --only-board || bad "it couldn't be run twice"
  says "already asked for"
  [ "$(wc -l < "$work/prs" | tr -d ' ')" = 1 ] || bad "not one pull request after $step failed"
done
git --git-dir="$work/service.git" show board-ebb-push:apps/idea-board/src/boards.ts | grep -qF '  "ebb-push": { owner: "Ari", repo: "ourostack/ebb-push", builds: false },' || bad "the board isn't in the pull request"
git --git-dir="$work/service.git" branch board-neap HEAD
rm -f "$work/prs"
if new "Neap" --repo ourostack/neap --owner Ari; then bad "it used a branch that isn't its own"; fi
says "Pick another name. Nothing was made."
[ ! -e neap ] || bad "it made an app that can't have its board"
[ "$(git --git-dir="$work/service.git" rev-parse board-neap)" = "$(git --git-dir="$work/service.git" rev-parse HEAD)" ] || bad "it pushed over a branch"

# A name another app has, or has asked for, is refused before anything is made. Another name then works.
echo https://example.com/pr > "$work/prs"
for app in Rehearsal "Ebb push"; do
  if new "$app" --repo ourostack/other --owner Ari --into other; then bad "it took another app's board"; fi
  says "Pick another name. Nothing was made."
  if grep -q "already asked for" "$work/out"; then bad "it took another app's pull request for its own"; fi
  [ ! -e other ] || bad "it made an app that can't have its board"
  if new "$app" --repo ourostack/other --owner Ari --only-board; then bad "it took another app's board"; fi
  says "under another name"
done
rm -f "$work/prs"
FAILS=merge new "Other" --repo ourostack/other --owner Ari || bad "another name didn't work"
says "merge that pull request yourself"
[ "$(wc -l < "$work/prs" | tr -d ' ')" = 1 ] || bad "not one pull request"

# Once it's merged there is nothing left to ask for.
new "New" --repo ourostack/x --owner Ari --only-board || bad "it didn't ask for a board"
git --git-dir="$work/service.git" update-ref HEAD board-new
new "New" --repo ourostack/x --owner Ari --only-board || bad "it failed for a board that's there"
says "already has its board"
if grep -q "once that pull request" "$work/out"; then bad "it waits for a pull request there isn't"; fi
echo "test-new-app: passed"
