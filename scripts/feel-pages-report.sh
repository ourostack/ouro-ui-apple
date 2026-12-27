#!/bin/sh
# feel-pages-report.sh <folder>: the review of the pages an app's Feel tests saved, as Markdown, for a run's summary (#578).
#
# <folder> holds one folder for each phone, named feel-pages-<app>--<phone>, as download-artifact leaves them. One phone's
# pages are enough. They are compared with the last ones an earlier run than this (RUN_ID) saved on this branch or on
# main (BRANCH, MAIN), never a fork's. It blocks nothing: with no pages, or nothing to compare, it says so and ends well.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
now="$(find "$1" -mindepth 1 -maxdepth 1 -type d -name 'feel-pages-*' 2>/dev/null | sort | head -1)"
if [ -z "$now" ]; then
  echo "**This run saved no pages.** So nothing here says what grew since the last build, or how many taps the app's main job takes. Look at the phone's job first: its simulator may not have started, or the app may not have built. If the tests did run, none of them saves a page: [how to save them](https://github.com/ourostack/ouro-ui-apple/blob/main/docs/ouro-feel/README.md#an-app-saves-its-pages)."
  exit 0
fi
artifact="$(basename "$now")"
echo "Seen on ${artifact##*--}."
echo
before="$(mktemp -d)"
listed="$(gh api -X GET "repos/$GH_REPO/actions/artifacts" -f "name=$artifact" -F per_page=100)" || listed=""
last="$(printf '%s' "$listed" | jq -r --arg branch "$BRANCH" --arg main "$MAIN" --argjson run "$RUN_ID" \
  '[.artifacts[] | select(.expired | not) | select(.workflow_run.id < $run and .workflow_run.head_repository_id == .workflow_run.repository_id) | select(.workflow_run.head_branch == $branch or .workflow_run.head_branch == $main)] | sort_by(.workflow_run.id) | last | .workflow_run.id // empty')" || last=""
if [ -n "$last" ] && gh run download "$last" --name "$artifact" --dir "$before" >&2 && [ -f "$before/manifest.json" ]; then
  echo "Compared with the pages [this earlier run](https://github.com/$GH_REPO/actions/runs/$last) saved."
  echo
  set -- "$before"
elif [ -z "$listed" ]; then
  echo "GitHub wouldn't list the earlier runs' pages, so nothing here is compared. Give the job that calls feel-phones.yml \`actions: read\`."
  echo
  set --
else
  echo "No earlier build's pages to compare with, so these are the counts by themselves."
  echo
  set --
fi
python3 -I "$here/feel-too-much.py" "$now" "$@"
cat <<ASK

**Which page do people only tap through?** Three fresh readers can say, from a Mac with \`claude\` signed in and a checkout of ouro-ui-apple:

\`\`\`sh
gh run download $RUN_ID -R $GH_REPO -n '$artifact' -D now
python3 -I scripts/feel-too-much.py now --read
\`\`\`
ASK
