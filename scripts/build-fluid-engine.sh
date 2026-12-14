#!/bin/sh
# Rebuilds Sources/OuroA2UI/Resources/ouro-fluid.js, Ouro Fluid's engine as one plain script for JavaScriptCore, from an
# ouro-ui-core checkout at the commit core-provenance.json's "bundles" pins. It runs core's own maker (fluidScript in
# scripts/fluid-conformance.mts, Node's type stripping, which scripts/build.mts runs for dist/composed/ouro-fluid.js) with
# the version core's package.json gives, as build.mts does. It reads the checkout, writes only the script, and installs
# nothing in either repository. Then compare the script's SHA-256 with the pinned one.
#
#   sh scripts/build-fluid-engine.sh /path/to/ouro-ui-core
#
# Until a core release carries dist/composed/ouro-fluid.js, this is how the vendored file is made; from then it is copied
# from the release, as OuroTokens.swift is.
set -eu
core="${1:?usage: sh scripts/build-fluid-engine.sh <ouro-ui-core checkout at the pinned commit>}"
root="$(cd "$(dirname "$0")/.." && pwd)"
path="Sources/OuroA2UI/Resources/ouro-fluid.js"
want="$(python3 -I -c 'import json, sys; print(json.load(open(sys.argv[1]))["bundles"][sys.argv[2]]["coreTag"])' "$root/core-provenance.json" "$path")"
have="$(git -C "$core" rev-parse HEAD)"
if [ "$have" != "$want" ]; then
  echo "build-fluid-engine: $core is at $have, not the pinned $want. Fix: check out $want there." >&2
  exit 1
fi
cd "$core"
OURO_FLUID_OUT="$root/$path" node --no-warnings --input-type=module -e '
import { readFileSync, writeFileSync } from "node:fs";
import { pathToFileURL } from "node:url";
const { fluidScript } = await import(pathToFileURL(`${process.cwd()}/scripts/fluid-conformance.mts`).href);
const { version } = JSON.parse(readFileSync("package.json", "utf8"));
writeFileSync(process.env.OURO_FLUID_OUT, fluidScript(`v${version}`));
'
shasum -a 256 "$root/$path"
