#!/bin/bash
# A new iPhone and iPad app of ours, made from Templates/App: Ouro UI, Ouro Feel in CI, and "Got an idea?" on a board of its own.
#
#   scripts/new-app.sh "Tide Times" --repo ourostack/tide-times --owner Ari
#
# Makes the folder tide-times where you are, and opens the pull request that adds its board to the service. --owner is who
# decides the ideas our agents can't. For our own apps only: the boards are on our service.
#
#   --into <folder>      make it there instead
#   --only-board         the app is made already, so only open the pull request for its board
#   --no-board           leave the board out of the service, for CI and for trying this script
#   --ouro-ui <folder>   build against this checkout of the package, with its template, instead of the newest release
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
usage() { sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
fail() { echo "new-app: $1" >&2; exit "${2:-1}"; }
name="" repo="" owner="" into="" board=yes make=yes package=""
while [ $# -gt 0 ]; do
  case $1 in
    --repo|--owner|--into|--ouro-ui) if [ $# -lt 2 ]; then usage; fi ;;
  esac
  case $1 in
    --repo) repo=$2; shift 2 ;;
    --owner) owner=$2; shift 2 ;;
    --into) into=$2; shift 2 ;;
    --ouro-ui) package=$2; shift 2 ;;
    --only-board) make=no; shift ;;
    --no-board) board=no; shift ;;
    -*) usage ;;
    *) [ -z "$name" ] || usage; name=$1; shift ;;
  esac
done
if [ -z "$name" ] || [ $make$board = nono ]; then usage; fi
if [ $board = yes ] && { [ -z "$repo" ] || [ -z "$owner" ]; }; then usage; fi
[[ $name =~ ^[A-Za-z][A-Za-z0-9]*(\ [A-Za-z0-9]+)*$ ]] || fail "the name can have letters, digits and single spaces, and starts with a letter" 2
[ -z "$repo" ] || [[ $repo =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || fail "--repo is owner/name" 2
[[ $owner =~ ^[A-Za-z\ ]*$ ]] || fail "--owner is a person's name" 2
slug=$(printf %s "$name" | tr 'A-Z ' 'a-z-')
# "tide times" is TideTimes in code.
code=$(python3 -I -c 'import sys; print("".join(w[0].upper() + w[1:] for w in sys.argv[1].split()))' "$name")
if grep -q "name: \"$code\"" "$root/Package.swift"; then fail "$code is a part of Ouro UI, so Xcode can't build an app called that. Pick another name." 2; fi
into=${into:-$slug}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

again="$root/scripts/new-app.sh \"$name\" --repo $repo --owner \"$owner\" --only-board"
if [ $make = yes ]; then nothing=" Nothing was made."; else nothing=""; fi

if [ $make = yes ] && [ -e "$into" ]; then
  if [ $board = no ]; then fail "$into is already there"; fi
  fail "$into is already there. If that is this app, and only its board is missing, run:
  $again"
fi

# This app's line in a list of boards, whoever's it is.
entry() { grep -E "^  \"?$slug\"?: \{" || true; }
taken() {
  local then="Pick another name.$nothing"
  if [ $make = no ]; then then="Make this app again under another name."; fi
  fail "$1 $then"
}
# Before anything is made, so nobody is left with an app whose name can't have a board.
state=none
if [ $board = yes ]; then
  list=apps/idea-board/src/boards.ts
  { gh repo clone ourostack/ouro-work-substrate "$work/service" -- --quiet --depth 1 \
    && branch=$(git -C "$work/service" ls-remote --heads origin "refs/heads/board-$slug"); } \
    || fail "couldn't look at the service's boards.$nothing Run this again."
  line=$(entry < "$work/service/$list")
  if [ -n "$line" ]; then
    grep -qF "repo: \"$repo\"" <<< "$line" || taken "Another app already has a board called $slug: ${line#  }"
    state=there
  elif [ -n "$branch" ]; then
    # Somebody asked for a board of this name, and may have added to it, so the branch is never pushed over.
    git -C "$work/service" fetch --quiet --depth 1 origin "refs/heads/board-$slug" \
      || fail "couldn't look at the service's boards.$nothing Run this again."
    line=$(git -C "$work/service" show "FETCH_HEAD:$list" | entry)
    [ -n "$line" ] || taken "The service has a branch board-$slug that adds no board called $slug."
    grep -qF "repo: \"$repo\"" <<< "$line" || taken "Another app has asked for a board called $slug: ${line#  }"
    state=branch
  fi
fi

if [ $make = yes ]; then
  version=$(sed -nE 's/.*ouro-ui-apple\.git", exact: "([^"]+)".*/\1/p' "$root/README.md" | head -1)
  # The template the version came with, or the app could ask for something that isn't released. Only what git knows is copied.
  if [ -n "$package" ]; then
    package=$(cd "$package" && pwd)
    (cd "$package" && git ls-files -z Templates/App | xargs -0 tar -cf -) | tar -xf - -C "$work"
  else
    from=$root
    if ! git -C "$root" rev-parse -q --verify "refs/tags/v$version" > /dev/null; then
      # Somewhere of its own: fetched into this clone, it would cut the clone's history short.
      from="$work/release"
      { git init --quiet "$from" \
        && git -C "$from" fetch --quiet --depth 1 "$(cd "$root" && git remote get-url origin)" "refs/tags/v$version:refs/tags/v$version"; } \
        || fail "couldn't get Ouro UI $version, and nothing was made. Run this again."
    fi
    [ -n "$(git -C "$from" ls-tree "v$version" Templates/App)" ] \
      || fail "Ouro UI $version, the newest release, came before this template. Run this again after the next release. Nothing was made."
    git -C "$from" archive "v$version" Templates/App | tar -xf - -C "$work"
  fi
  python3 -I - "$work/Templates/App" "$name" "$slug" "$code" "$version" "$package" <<'PY'
import pathlib, re, sys
made, name, slug, code, version, package = sys.argv[1:]
words = {"OURO_UI_VERSION": version, "Starter App": name, "StarterApp": code, "starter-app": slug}
for path in sorted(pathlib.Path(made).rglob("*")):
    if not path.is_file():
        continue
    # In one pass, so a name with the template's own words in it is left as it was typed.
    text = re.sub("|".join(words), lambda found: words[found.group()], path.read_text(encoding="utf-8"))
    if package and path.name == "project.yml":
        text = re.sub(r"url: https://github\.com/ourostack/ouro-ui-apple\.git\n\s+exactVersion: \S+", lambda _: f'path: "{package}"', text)
    path.write_text(text, encoding="utf-8")
PY
  mkdir -p "$(dirname "$into")"
  mv "$work/Templates/App" "$into"
  echo "new-app: made $name in $into"
fi
if [ $board = no ]; then exit 0; fi
if [ $state = there ]; then echo "new-app: $name already has its board"; exit 0; fi

ask_for_board() {
  local open
  cd "$work/service" || return
  if [ $state = branch ]; then
    # A run that stopped partway may have left the pull request, or only its branch.
    open=$(gh pr list --head "board-$slug" --state open --json url,isCrossRepository --jq '.[] | select(.isCrossRepository | not) | .url') || return
    if [ -n "$open" ]; then echo "new-app: its board is already asked for, in $open"; return 0; fi
  else
    python3 -I - "$slug" "$repo" "$owner" "$list" <<'PY' || return
import re, sys
slug, repo, owner, path = sys.argv[1:]
text = open(path, encoding="utf-8").read()
key = slug if re.fullmatch(r"[a-z][a-z0-9]*", slug) else f'"{slug}"'
start = "export const BOARDS: Record<string, BoardConfig> = {\n"
if start not in text:
    sys.exit(f"new-app: {path} no longer starts its list the way this script knows")
# Off until Ouro Idea Boards is let into the app's repository, or a yes would be stuck.
line = f'  {key}: {{ owner: "{owner}", repo: "{repo}", builds: false }},\n'
open(path, "w", encoding="utf-8").write(text.replace(start, start + line))
PY
    git switch --quiet -c "board-$slug" && git commit --quiet -am "Add $name's idea board" \
      && git push --quiet -u origin "board-$slug" || return
  fi
  gh pr create --head "board-$slug" --title "Add $name's idea board" --body "The board for [$repo](https://github.com/$repo), made by ouro-ui-apple's \`scripts/new-app.sh\`. $owner decides the ideas our agents can't.

\`builds\` is off, so a yes waits on the board. Turn it on once the GitHub App Ouro Idea Boards is let into $repo." || return
  gh pr merge "board-$slug" --auto --squash || echo "new-app: auto-merge didn't turn on, so merge that pull request yourself"
}
if ! ask_for_board; then
  fail "the app is made, but its board isn't asked for yet. Once what went wrong above is fixed, run:
  $again"
fi
cat <<DONE
new-app: its board works once that pull request is merged and deployed. Then:
  - send a few ideas of our own from the app, so it doesn't open empty
  - turn builds on, once Ouro Idea Boards is let into $repo
  - say on its privacy page what an idea sends: https://github.com/ourostack/ouro-work-substrate/blob/main/docs/idea-board.md
DONE
