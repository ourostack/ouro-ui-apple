#!/bin/sh
set -eu

if [ -z "$1" ] || [ -z "$2" ]; then exit 2; fi

if git diff --quiet --no-renames "$1...$2" -- \
    Examples/OuroHXGallery Sources/OuroHX Sources/OuroFeel Sources/OuroFeelCore Sources/OuroFeelLaunch \
    Package.swift Package.resolved scripts/install-xcodegen.sh scripts/mac-gallery-paths.sh \
    scripts/test-mac-gallery-paths.sh .github/workflows/gallery-mac-presses.yml; then
    echo changed=false
else
    status=$?
    if [ "$status" -ne 1 ]; then exit "$status"; fi
    echo changed=true
fi
