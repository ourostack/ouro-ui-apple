#!/bin/sh
# Prints the newest commit before $GITHUB_SHA whose CI run on main finished, passed or failed. A run that a newer push
# replaced was cancelled and tested nothing, so its commit doesn't count. Exits 1 when there is none or it can't be read.
set -u
shas="$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/ci.yml/runs?branch=main&event=push&status=completed&per_page=50" \
  --jq '.workflow_runs[] | select(.conclusion == "success" or .conclusion == "failure") | .head_sha')" || exit 1
for sha in $shas; do
  [ "$sha" = "$GITHUB_SHA" ] && continue
  if git merge-base --is-ancestor "$sha" "$GITHUB_SHA" 2>/dev/null; then echo "$sha"; exit 0; fi
done
exit 1
