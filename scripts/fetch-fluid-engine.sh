#!/bin/sh
# Vendors Ouro Fluid's engine, Sources/OuroA2UI/Resources/ouro-fluid.js, from the ouro-ui-core release that
# core-provenance.json's "assets" pins: it downloads the release asset by its tag and keeps it only when its SHA-256 is the
# pinned one. To move to a newer release, first set the tag and the asset's hash from that release's dist-manifest.json
# (dist/composed/ouro-fluid.js) in core-provenance.json.
#
#   sh scripts/fetch-fluid-engine.sh
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
path="Sources/OuroA2UI/Resources/ouro-fluid.js"
pin="$(python3 -I -c 'import json, sys; p = json.load(open(sys.argv[1]))["assets"][sys.argv[2]]; print(p["coreTag"], p["asset"], p["sha256"])' "$root/core-provenance.json" "$path")"
set -- $pin
tag="$1" asset="$2" want="$3"
download="$root/$path.download"
gh release download "$tag" -R ourostack/ouro-ui-core -p "$asset" -O "$download" --clobber
have="$(shasum -a 256 "$download" | cut -d ' ' -f 1)"
if [ "$have" != "$want" ]; then
  rm -f "$download"
  echo "fetch-fluid-engine: ouro-ui-core $tag's $asset hashes to $have, not the pinned $want. Fix: pin the hash its dist-manifest.json gives, or report it on ourostack/ouro-ui-core." >&2
  exit 3
fi
mv "$download" "$root/$path"
echo "ok    $path is ouro-ui-core $tag's $asset ($want)"
