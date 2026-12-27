#!/bin/sh
# feel-pages-tell.sh <file>: puts what grew in an app's pages (feel-pages-report.sh's GREW) on the app's open issue TITLE.
#
# The review sits in the summary of a run that ends green, which nobody opens. So when a build asks more of people than the
# last one did, the app gets one issue asking whether it's worth it; later builds add to it while it's open. It blocks nothing.
set -eu
if [ ! -s "$1" ]; then echo "This build asks no more of people than the last one, or there was none to compare with."; exit 0; fi
run="https://github.com/$GH_REPO/actions/runs/$RUN_ID"
body="$(mktemp)"
{ printf 'In the build of %s ([every page, before and now](%s)):\n\n' "$APP_REF" "$run"; cat "$1"; echo; } > "$body"
write() {
  issues="$(gh issue list --state open --limit 500 --json number,title)" || return 1
  issue="$(printf '%s' "$issues" | jq -r --arg title "$TITLE" 'map(select(.title == $title))[0].number // empty')" || return 1
  if [ -n "$issue" ]; then gh issue comment "$issue" --body-file "$body"; return; fi
  cat >> "$body" <<ASK

**Is each of these worth it?** Take out what people don't need, or say here why it stays. Then close this. It blocks no build.

The end of that run's page says how to ask three fresh readers which pages people would only tap through.
ASK
  gh issue create --title "$TITLE" --body-file "$body"
}
write || echo "::warning title=What grew, which nobody will see::Could not write to $GH_REPO's issues. Give the job that calls feel-phones.yml \`issues: write\`."
