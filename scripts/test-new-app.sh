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

for step in clone push list create; do
  rm -f "$work/prs"
  app="Ebb $step" at="ebb-$step"
  if FAILS=$step new "$app" --repo "ourostack/$at" --owner Ari; then bad "$step failed and it said nothing"; fi
  says "--only-board"
  [ -f "$at/project.yml" ] || bad "no app after $step failed"
  new "$app" --repo "ourostack/$at" --owner Ari --only-board || bad "it couldn't go on after $step failed"
  new "$app" --repo "ourostack/$at" --owner Ari --only-board || bad "it couldn't be run twice"
  says "already asked for"
  [ "$(wc -l < "$work/prs" | tr -d ' ')" = 1 ] || bad "not one pull request after $step failed"
done
git --git-dir="$work/service.git" show board-ebb-push:apps/idea-board/src/boards.ts | grep -qF '  "ebb-push": { owner: "Ari", repo: "ourostack/ebb-push", builds: false },' || bad "the board isn't in the pull request"
git --git-dir="$work/service.git" branch board-neap HEAD
rm -f "$work/prs"
if new "Neap" --repo ourostack/neap --owner Ari; then bad "it used a branch that isn't its own"; fi
says "look at that first"
[ "$(git --git-dir="$work/service.git" rev-parse board-neap)" = "$(git --git-dir="$work/service.git" rev-parse HEAD)" ] || bad "it pushed over a branch"
if new "Rehearsal" --repo ourostack/other --owner Ari; then bad "it took another app's board"; fi
echo "test-new-app: passed"
