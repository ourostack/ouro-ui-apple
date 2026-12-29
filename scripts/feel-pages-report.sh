#!/bin/sh
# feel-pages-report.sh <folder>: the review of the pages an app's Feel tests saved, as Markdown, for a run's summary (#578).
#
# <folder> holds one folder for each phone, named feel-pages-<app>--<phone>, as download-artifact leaves them. One phone's
# pages are enough. A shut iPhone Duo's are read only for whether the main screen fits it (#736), unless they are all there is. They are compared with the last ones an earlier run than this (RUN_ID) saved on this branch or on
# main (BRANCH, MAIN), never a fork's. What asks more of people than last time goes in the file GREW names, if it's set. It blocks nothing: with no pages, or nothing to compare, it says so and ends well.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
phones="$(find "$1" -mindepth 1 -maxdepth 1 -type d -name 'feel-pages-*' 2>/dev/null | sort)"
small="$(printf '%s\n' "$phones" | grep -e '--iPhone-Duo$' | head -1)" || small=""
now="$(printf '%s\n' "$phones" | grep -v -e '--iPhone-Duo$' | head -1)" || now=""
if [ -z "$now" ]; then now="$small"; small=""; fi
if [ -z "$now" ]; then
  echo "**This run saved no pages.** So nothing here says what grew since the last build, or how many taps the app's main job takes. Look at the phone's job first: its simulator may not have started, or the app may not have built. If the tests did run, none of them saves a page: [how to save them](https://github.com/ourostack/ouro-ui-apple/blob/main/docs/ouro-feel/README.md#an-app-saves-its-pages)."
  exit 0
fi
artifact="$(basename "$now")"
echo "Seen on ${artifact##*--}."
echo
before="$(mktemp -d)"
# earlier <artifact>: the last runs that saved these pages, newest first. Sets `listed` empty when GitHub won't say.
earlier() {
  listed="$(gh api -X GET "repos/$GH_REPO/actions/artifacts" -f "name=$1" -F per_page=100)" || listed=""
  earlier="$(printf '%s' "$listed" | jq -r --arg branch "$BRANCH" --arg main "$MAIN" --argjson run "$RUN_ID" \
    '[.artifacts[] | select(.expired | not) | select(.workflow_run.id < $run and .workflow_run.head_repository_id == .workflow_run.repository_id) | select(.workflow_run.head_branch == $branch or .workflow_run.head_branch == $main)] | sort_by(.workflow_run.id) | reverse | .[:5][] | .workflow_run.id')" || earlier=""
}
# last_whole <artifact> [any]: the newest of them whose tests all passed, in `last`: half a run would make a page look new, or the main job look longer.
# With `any`, the newest half run when none is whole, or an app whose tests always fail on this phone hears the same thing after every build.
last_whole() {
  earlier "$1"; last=""; half=""
  for run in $earlier; do
    if gh run download "$run" --name "$1" --dir "$before/$1/$run" >&2 && [ -f "$before/$1/$run/manifest.json" ]; then
      if [ ! -e "$before/$1/$run/partial" ]; then last="$run"; break; fi
      half="${half:-$run}"
    fi
  done
  if [ -z "$last" ] && [ "${2:-}" = any ]; then last="$half"; fi
}
last=""
if [ -e "$now/partial" ]; then
  echo "**Not every page was saved**: the tests stopped early or failed. A page that isn't here may still be in the app, and the taps may be more than counted, so nothing is compared."
else
  last_whole "$artifact"
  if [ -n "$last" ]; then echo "Compared with the pages [this earlier run](https://github.com/$GH_REPO/actions/runs/$last) saved."
  elif [ -z "$listed" ]; then echo "GitHub wouldn't list the earlier runs' pages, so nothing here is compared. Give the job that calls feel-phones.yml \`actions: read\`."
  else echo "No earlier build's pages to compare with, so these are the counts by themselves."; fi
fi
echo
if [ -n "$last" ]; then set -- "$before/$artifact/$last"; else set --; fi
if [ -n "$small" ]; then
  last_whole "$(basename "$small")" any
  set -- "$@" --small "$small"
  if [ -n "$last" ]; then set -- "$@" --small-before "$before/$(basename "$small")/$last"; fi
elif [ "${artifact##*--}" != iPhone-Duo ]; then
  echo "**No pages from a shut iPhone Duo**, so nothing here says whether the main screen fits one. Look at that phone's job."
  echo
fi
python3 -I "$here/feel-too-much.py" "$now" "$@" ${GREW:+--grew "$GREW"}
cat <<ASK

**Which page do people only tap through?** Three fresh readers can say, from a Mac with \`claude\` signed in and a checkout of ouro-ui-apple:

\`\`\`sh
gh run download $RUN_ID -R $GH_REPO -n '$artifact' -D now
python3 -I scripts/feel-too-much.py now --read
\`\`\`
ASK
