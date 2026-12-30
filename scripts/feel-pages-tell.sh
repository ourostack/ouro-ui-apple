#!/bin/sh
# feel-pages-tell.sh <file>: puts what grew in an app's pages (feel-pages-report.sh's GREW) on the app's open issue TITLE.
#
# The review sits in the summary of a run that ends green, which nobody opens. So when a build asks more of people than the
# last one did, or leaves a button covered or a page that jumps, the app gets one issue saying so; later builds add to
# it while it's open. It blocks nothing. READ is the record of the lines a reader has been stopped by (feel-pages-read.py): it is
# deleted when nobody could be told, so the next build tells them.
set -eu
if [ ! -e "$1" ]; then echo "The review of this build's pages didn't finish, so nothing says whether it asks more of people."; exit 0; fi
if [ ! -s "$1" ]; then echo "Nothing new to tell: this build asks no more of people than the last one, or there was none to compare with."; exit 0; fi
run="https://github.com/$GH_REPO/actions/runs/$RUN_ID"
body="$(mktemp)"
{ printf 'In the build of %s ([every page, before and now](%s)):\n\n' "$APP_REF" "$run"; cat "$1"; echo; } > "$body"
write() {
  issues="$(gh issue list --state open --limit 500 --json number,title)" || return 1
  issue="$(printf '%s' "$issues" | jq -r --arg title "$TITLE" 'map(select(.title == $title))[0].number // empty')" || return 1
  if [ -n "$issue" ]; then gh issue comment "$issue" --body-file "$body"; return; fi
  cat >> "$body" <<ASK

**Is each of these worth it?** Take out what people don't need, or say here why it stays. A covered button or a jump is a fault to fix, unless the pictures say otherwise. Then close this. It blocks no build.

The end of that run's page says how to ask three fresh readers which pages people would only tap through.
ASK
  gh issue create --title "$TITLE" --body-file "$body"
}
if ! write; then
  if [ -n "${READ:-}" ]; then rm -f "$READ"; fi
  echo "::warning title=Nobody was told what grew::Could not write to $GH_REPO's issues, and the next build says again only the lines a reader couldn't make sense of. The job that calls feel-phones.yml needs issues: write. What it would have said:"
  cat "$body"
fi
