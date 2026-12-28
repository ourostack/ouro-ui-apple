#!/bin/bash
# Bundles page.tsx with Ouro HX for web's own hook and rule into the gallery's resources.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
git clone --quiet --depth 1 --branch arimendelow/fold-segments-3591 --filter=blob:none --sparse https://github.com/ourostack/ouro-ui "$work/web"
git -C "$work/web" sparse-checkout set registry/ouro/lib/ouro
echo "web: $(git -C "$work/web" rev-parse HEAD)"
cd "$work"
npm init -y >/dev/null
npm install --silent --no-audit --no-fund react@19.3.0 react-dom@19.3.0 esbuild
NODE_PATH="$work/node_modules" npx esbuild "$here/page.tsx" --bundle --minify --format=iife --jsx=automatic --alias:@="$work/web" '--define:process.env.NODE_ENV="production"' --outfile="$work/page.js"
{
  echo '<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover"><title>Fold</title><body style="margin:0"><div id="root"></div><script>'
  sed 's#</script#<\\/script#g' "$work/page.js"
  echo '</script></body></html>'
} > "$here/../OuroHXGallery/Sources/fold-hook.html"
ls -l "$here/../OuroHXGallery/Sources/fold-hook.html"
