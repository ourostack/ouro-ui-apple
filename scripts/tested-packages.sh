#!/bin/sh
# Builds for TestFlight with the package versions Ouro Feel tested (#548). Feel and the upload are separate jobs, so an app
# that asks for a range could get a newer Ouro UI in the second one.
#
#   tested-packages.sh save  <project or workspace> <folder>   in Feel's job, after its build: writes the list
#   tested-packages.sh use   <project or workspace> [folder]   in the publish job, after the project is generated; then
#                                                              archive with -onlyUsePackageVersionsFromResolvedFile
#   tested-packages.sh check <project or workspace> [folder]   after the archive: stops when the versions aren't the tested ones
#
# In the publish job the list is beside this script (.github/actions/tested-packages puts both there).
set -eu
case "$2" in *.xcworkspace) inside="$2" ;; *) inside="$2/project.xcworkspace" ;; esac
used="$inside/xcshareddata/swiftpm/Package.resolved"
folder="${3:-$(dirname "$0")}"
tested="$folder/Package.resolved"
versions() {
  python3 -I -c 'import json, sys
for p in sorted(json.load(open(sys.argv[1]))["pins"], key=lambda p: p["identity"]):
    print(p["identity"], p["state"].get("version") or p["state"].get("branch") or "commit", p["state"].get("revision", ""))' "$1"
}
case "$1" in
  save)
    mkdir -p "$folder"
    # An app with no packages has no list.
    if [ -f "$used" ]; then cp "$used" "$tested"; else printf '{"pins": [], "version": 2}\n' > "$tested"; fi
    echo "Ouro Feel tested:"; versions "$tested" ;;
  use)
    [ -f "$tested" ] || { echo "::error::Ouro Feel's list of package versions is missing, so nothing was built."; exit 1; }
    mkdir -p "$(dirname "$used")"; cp "$tested" "$used" ;;
  check)
    want="$(versions "$tested")"; got="$(versions "$used")"
    if [ "$want" != "$got" ]; then
      printf '::error::This build has other package versions than Ouro Feel tested.\nTested:\n%s\nBuilt:\n%s\n' "$want" "$got"; exit 1
    fi
    printf 'Built with the versions Ouro Feel tested:\n%s\n' "$got" ;;
  *) echo "save, use or check" >&2; exit 2 ;;
esac
