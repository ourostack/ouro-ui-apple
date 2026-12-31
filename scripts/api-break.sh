#!/bin/bash
# api-break.sh: compare this checkout's public API with the last release tag (README, "Source stability").
#
# Runs `swift package diagnose-api-breaking-changes` over every library product against the newest vX.Y.Z tag the
# checkout contains. A break fails from 0.9.0 on, unless a commit since that tag starts "Breaking:"
# (a merge takes its pull request's title); before 0.9.0 it is reported only. A new token in one of core's OuroExtra… lists
# (OuroTokens.swift) isn't a break, though Swift's tool counts any new enum case as one; a token taken away is.
# `api-break.sh <folder>` builds in that folder instead of .build, which a hung `swift` command can hold locked (#916).
# Exit 0 when nothing public changed that a caller would notice.
set -uo pipefail
base=$(git tag --merged HEAD --list 'v[0-9]*.[0-9]*.[0-9]*' --sort=-v:refname | head -1)
if [ -z "$base" ]; then echo "No release tag in this checkout's history; fetch with tags (fetch-depth: 0)."; exit 1; fi
version=${base#v}; major=${version%%.*}; rest=${version#*.}; minor=${rest%%.*}
enforced=0; if [ "$major" -ge 1 ] || [ "$minor" -ge 9 ]; then enforced=1; fi
echo "Comparing the public API with $base (breaks $( [ $enforced = 1 ] && echo fail || echo 'are reported only, before 0.9.0'))."
out=$(swift package --scratch-path "${1:-.build}" diagnose-api-breaking-changes "$base" 2>&1); status=$?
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
breaks=$(printf '%s\n' "$found" | grep -vE 'enumelement OuroExtra[A-Za-z]+\.[A-Za-z0-9]+ has been added as a new enum case( \[#[a-z-]+\])?$' || true)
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
