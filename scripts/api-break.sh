#!/bin/bash
# api-break.sh: compare this checkout's public API with the last release tag (README, "Source stability").
#
# Runs `swift package diagnose-api-breaking-changes` over every library product against the newest vX.Y.Z tag the
# checkout contains. A break fails from 0.9.0 on, unless a commit since that tag starts "Breaking:"
# (a merge takes its pull request's title); before 0.9.0 it is reported only. A new token in one of core's OuroExtra… lists
# (OuroTokens.swift) isn't a break, though Swift's tool counts any new enum case as one; a token taken away is.
# OuroApp is a preview, which the README leaves out of source stability, so its breaks are printed and pass.
# So are those in a type the release declares `package`: no app can use it, though Swift's tool compares it too.
# Exit 0 when nothing public changed that a caller would notice.
set -uo pipefail
base=$(git tag --merged HEAD --list 'v[0-9]*.[0-9]*.[0-9]*' --sort=-v:refname | head -1)
if [ -z "$base" ]; then echo "No release tag in this checkout's history; fetch with tags (fetch-depth: 0)."; exit 1; fi
version=${base#v}; major=${version%%.*}; rest=${version#*.}; minor=${rest%%.*}
enforced=0; if [ "$major" -ge 1 ] || [ "$minor" -ge 9 ]; then enforced=1; fi
echo "Comparing the public API with $base (breaks $( [ $enforced = 1 ] && echo fail || echo 'are reported only, before 0.9.0'))."
out=$(swift package diagnose-api-breaking-changes "$base" 2>&1); status=$?
echo "$out"
# Swift prints a break as "API breakage: ..."; an error of its own can leave a module unread beside other modules' breaks.
failed=$(printf '%s\n' "$out" | grep -E '^([^ ]+:[0-9]+(:[0-9]+)?: )?error: ' | grep -v 'API breakage:' || true)
if [ "$status" -ne 0 ] && [ -n "$failed" ]; then
  echo "The comparison itself failed (exit $status), not a break: read the log above."
  if [[ "$out" == *"error: invalid absolute path "* ]]; then
    echo "On Xcode 27, try Xcode 26 by setting DEVELOPER_DIR to its Contents/Developer directory and running scripts/api-break.sh again."
  fi
  exit "$status"
fi
found=$(printf '%s\n' "$out" | grep -E 'API breakage:' || true)
# Swift lists each module's breaks under its name, and may say each one before that too, as a warning without the module.
covered=$(printf '%s\n' "$out" | awk -v preview=OuroApp '
  function said(line) { sub(/.*API breakage: /, "", line); sub(/ \[#[a-z-]+\]$/, "", line); return line }
  / detected in [A-Za-z0-9_]+:?$/ { module = $NF; sub(/:$/, "", module); next }
  /^$/ { module = ""; next }
  /API breakage:/ {
    listed = /^[ \t]/ && module != ""
    if (listed && module == preview) { previews[said($0)] = 1; next }
    lines[++count] = $0; named[count] = listed
  }
  END { for (i = 1; i <= count; i++) if (named[i] || !(said(lines[i]) in previews)) print lines[i] }')
# A break names its type but not always its module, so a name on any public, open or extension line stays covered.
words() { grep -oE '[A-Za-z0-9_]+' | sort -u; }
shown=$(git grep -hE '(^|[^A-Za-z0-9_])(public|open|extension) ' "$base" -- '*.swift' | words)
inside=$(git grep -hE '^package ' "$base" -- '*.swift' |
  sed -nE 's/^package ((final|indirect) )?(enum|struct|class|actor|protocol) ([A-Za-z0-9_]+).*/\4/p' | words | comm -23 - <(printf '%s\n' "$shown") | tr '\n' ' ')
covered=$(printf '%s\n' "$covered" | awk -v inside="$inside" '
  BEGIN { split(inside, names, " "); for (i in names) hidden[names[i]] = 1 }
  { type = $0; sub(/.*API breakage: [a-z]+ /, "", type); sub(/[^A-Za-z0-9_].*/, "", type); if (!(type in hidden)) print }')
breaks=$(printf '%s\n' "$covered" | grep -vE 'enumelement OuroExtra[A-Za-z]+\.[A-Za-z0-9]+ has been added as a new enum case( \[#[a-z-]+\])?$' || true)
summary=${GITHUB_STEP_SUMMARY:-/dev/null}
if [ -z "$breaks" ] && { [ $status -eq 0 ] || [ -n "$found" ]; }; then
  echo "### Public API: no break since $base" >> "$summary"; exit 0
fi
if [ -z "$breaks" ]; then echo "The comparison itself failed (exit $status), not a break: read the log above."; exit $status; fi
{ echo "### Public API: breaks since $base"; echo; printf '%s\n' "$breaks" | sed 's/^/- /'; } >> "$summary"
if [ $enforced = 0 ]; then echo "Reported only: the gate fails from 0.9.0."; exit 0; fi
if meant=$(git log --format=%s "$base..HEAD" | grep '^Breaking:'); then echo "Meant, so it waits for the next major: $meant"; exit 0; fi
echo "This breaks the public API. Put the old declaration back (deprecate it), or revert it and merge it again titled \"Breaking: ...\", for 2.0."
exit 1
