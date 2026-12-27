#!/bin/sh
# feel-pages-save.sh <results> <pages>: puts the pages an app's Feel tests saved into <pages>, for the review of them
# (scripts/feel-pages-report.sh, #578). <results> is where feel-phones.yml keeps its .xcresults. The tests' step can stop
# before it has read them, when the machine stalls, so this reads any it left. A second go skips what passed, so each page
# is its newest go's. Unless <results>/whole says every test passed, <pages>/partial says that pages may be missing.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
for result in "$1"/feel-attempt-*.xcresult "$1/feel.xcresult"; do
  [ -e "$result" ] || continue
  shots="$1/shots$(basename "$result" .xcresult | sed 's/^feel//')"
  if [ ! -d "$shots" ]; then
    mkdir -p "$shots"
    xcrun xcresulttool export attachments --path "$result" --output-path "$shots" >/dev/null 2>&1 || true
  fi
  python3 -I "$here/feel-too-much.py" --pages "$shots" "$2" || true
done
if [ -d "$2" ] && [ ! -e "$1/whole" ]; then echo "The tests stopped early or failed, so pages may be missing." > "$2/partial"; fi
