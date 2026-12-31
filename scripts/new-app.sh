#!/bin/bash
# A new iPhone and iPad app of ours, made from Templates/App: Ouro UI, Ouro Feel in CI, and "Got an idea?" on a board of its own.
#
#   scripts/new-app.sh "Tide Times" --repo ourostack/tide-times --owner Ari
#
# Makes the folder tide-times where you are, and opens the pull request that adds its board to the service. --owner is who
# decides the ideas our agents can't. For our own apps only: the boards are on our service.
#
#   --into <folder>      make it there instead
#   --no-board           leave the board out of the service, for CI and for trying this script
#   --ouro-ui <folder>   build against this checkout of the package instead of the newest release
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
usage() { sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
name="" repo="" owner="" into="" board=yes package=""
while [ $# -gt 0 ]; do
  case $1 in
    --repo) repo=${2:?}; shift 2 ;;
    --owner) owner=${2:?}; shift 2 ;;
    --into) into=${2:?}; shift 2 ;;
    --ouro-ui) package=${2:?}; shift 2 ;;
    --no-board) board=no; shift ;;
    -*) usage ;;
    *) [ -z "$name" ] || usage; name=$1; shift ;;
  esac
done
if [ -z "$name" ]; then usage; fi
if [ $board = yes ] && { [ -z "$repo" ] || [ -z "$owner" ]; }; then usage; fi
if ! [[ $name =~ ^[A-Za-z][A-Za-z0-9]*(\ [A-Za-z0-9]+)*$ ]]; then
  echo "new-app: the name can have letters, digits and single spaces, and starts with a letter" >&2; exit 2
fi
if [ -n "$repo" ] && ! [[ $repo =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]]; then echo "new-app: --repo is owner/name" >&2; exit 2; fi
if ! [[ $owner =~ ^[A-Za-z\ ]*$ ]]; then echo "new-app: --owner is a person's name" >&2; exit 2; fi
slug=$(printf %s "$name" | tr 'A-Z ' 'a-z-')
into=${into:-$slug}
if [ -e "$into" ]; then echo "new-app: $into is already there" >&2; exit 1; fi

cp -R "$root/Templates/App" "$into"
python3 -I - "$into" "$name" "$slug" "$root/README.md" "$package" <<'PY'
import pathlib, re, sys
into, name, slug, readme, package = sys.argv[1:]
version = re.search(r'ouro-ui-apple\.git", exact: "([^"]+)"', open(readme, encoding="utf-8").read()).group(1)
# "tide times" is TideTimes in code.
code = "".join(word[0].upper() + word[1:] for word in name.split())
for path in sorted(pathlib.Path(into).rglob("*")):
    if not path.is_file():
        continue
    text = path.read_text(encoding="utf-8")
    if package and path.name == "project.yml":
        text = re.sub(r"url: https://github\.com/ourostack/ouro-ui-apple\.git\n\s+exactVersion: OURO_UI_VERSION", lambda _: f"path: {package}", text)
    for old, new in [("OURO_UI_VERSION", version), ("Starter App", name), ("StarterApp", code), ("starter-app", slug)]:
        text = text.replace(old, new)
    path.write_text(text, encoding="utf-8")
PY
echo "new-app: made $name in $into"

if [ $board = no ]; then exit 0; fi
work=$(mktemp -d)
gh repo clone ourostack/ouro-work-substrate "$work/service" -- --quiet --depth 1
cd "$work/service"
python3 -I - "$slug" "$repo" "$owner" <<'PY'
import re, sys
slug, repo, owner = sys.argv[1:]
path = "apps/idea-board/src/boards.ts"
text = open(path, encoding="utf-8").read()
if re.search(rf'^  "?{re.escape(slug)}"?: \{{', text, re.M):
    sys.exit(f"new-app: there is already a board called {slug}. Give the app another name, or delete the folder and use --no-board.")
key = slug if re.fullmatch(r"[a-z][a-z0-9]*", slug) else f'"{slug}"'
start = "export const BOARDS: Record<string, BoardConfig> = {\n"
if start not in text:
    sys.exit(f"new-app: {path} no longer starts its list the way this script knows")
# Off until Ouro Idea Boards is let into the app's repository, or a yes would be stuck.
line = f'  {key}: {{ owner: "{owner}", repo: "{repo}", builds: false }},\n'
open(path, "w", encoding="utf-8").write(text.replace(start, start + line))
PY
git switch --quiet -c "board-$slug"
git commit --quiet -am "Add $name's idea board"
git push --quiet -u origin "board-$slug"
gh pr create --title "Add $name's idea board" --body "The board for [$repo](https://github.com/$repo), made by ouro-ui-apple's \`scripts/new-app.sh\`. $owner decides the ideas our agents can't.

\`builds\` is off, so a yes waits on the board. Turn it on once the GitHub App Ouro Idea Boards is let into $repo."
gh pr merge --auto --squash || echo "new-app: auto-merge didn't turn on, so merge that pull request yourself"
cat <<DONE
new-app: its board works once that pull request is merged and deployed. Then:
  - send a few ideas of our own from the app, so it doesn't open empty
  - turn builds on, once Ouro Idea Boards is let into $repo
  - say on its privacy page what an idea sends: https://github.com/ourostack/ouro-work-substrate/blob/main/docs/idea-board.md
DONE
