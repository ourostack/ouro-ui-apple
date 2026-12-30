#!/bin/sh
# scripts/site-pictures.sh, against a repository made here. cwebp and xcrun are stand-ins, so it runs on any machine.
set -eu

script="$(cd "$(dirname "$0")" && pwd)/site-pictures.sh"
dir="$(mktemp -d)"
trap 'rm -rf "$dir"' EXIT
cd "$dir"
no() { echo "FAIL: $1" >&2; exit 1; }

mkdir bin
cat > bin/cwebp <<'FAKE'
#!/bin/sh
while [ $# -gt 0 ]; do case "$1" in -o) out="$2"; shift ;; *.png) in="$1" ;; esac; shift; done
{ echo webp; cat "$in"; } > "$out"
FAKE
cat > bin/xcrun <<'FAKE'
#!/bin/sh
while [ $# -gt 0 ]; do [ "$1" = --output-path ] && out="$2"; shift; done
echo wheel > "$out/1.png"; echo other > "$out/2.png"; echo night > "$out/3.png"
cat > "$out/manifest.json" <<'JSON'
[{"attachments": [
  {"exportedFileName": "1.png", "suggestedHumanReadableName": "site-wheel_0_8A1B2C3D-0000-4000-8000-0123456789AB.png"},
  {"exportedFileName": "2.png", "suggestedHumanReadableName": "celebration_0_8A1B2C3D-0000-4000-8000-0123456789AB.png"},
  {"exportedFileName": "3.png", "suggestedHumanReadableName": "site-wheel-night_1_8A1B2C3D-0000-4000-8000-0123456789AB.png"}]}]
JSON
FAKE
chmod +x bin/*
PATH="$dir/bin:$PATH"

git init -q --bare remote.git
git init -q site
cd site
git remote add origin ../remote.git
mkdir -p com/img org
echo '<img src="/img/app/wheel.webp"><source srcset="/img/app/wheel-night.webp">' > com/index.html
echo '<p>No pictures of the app.</p>' > org/index.html

# Only the pictures meant for the site, under the names the test gave.
sh "$script" pick Test.xcresult ../shots
[ "$(ls ../shots | tr '\n' ' ')" = "wheel-night.png wheel.png " ] || no "pick saved: $(ls ../shots)"

# No branch yet: a site can't be checked without its pictures.
if sh "$script" fetch app-pictures com 2> /dev/null; then no "fetched from a branch that isn't there"; fi

[ "$(sh "$script" publish ../shots app-pictures aaa)" = changed=true ] || no "the first pictures weren't published"
first="$(git ls-remote origin refs/heads/app-pictures | cut -f1)"
[ "$(sh "$script" publish ../shots app-pictures bbb)" = changed=false ] || no "the same pictures were published again"
[ "$(git ls-remote origin refs/heads/app-pictures | cut -f1)" = "$first" ] || no "the same pictures moved the branch"

echo spare > ../shots/spare.png
echo "the wheel's new colours" > ../shots/wheel.png
[ "$(sh "$script" publish ../shots app-pictures ccc)" = changed=true ] || no "a new picture wasn't published"
git fetch -q origin app-pictures
[ "$(git rev-list --count FETCH_HEAD)" = 1 ] || no "old pictures piled up"
[ -z "$(git diff --cached --name-only)" ] || no "the checkout's own index was touched"

mkdir -p com/img/app && echo stale > com/img/app/gone.webp
sh "$script" fetch app-pictures com org > ../said
grep -q ccc ../said || no "fetch doesn't say which app the pictures are of"
[ "$(ls com/img/app | tr '\n' ' ')" = "wheel-night.webp wheel.webp " ] || no "the site got: $(ls com/img/app)"
grep -q "new colours" com/img/app/wheel.webp || no "the site got an old picture"
[ ! -e org/img ] || no "a site with no pictures got some"

echo '<img src="/img/app/pals.webp">' >> com/index.html
if sh "$script" fetch app-pictures com > /dev/null 2> ../why; then no "a page went out with a picture missing"; fi
grep -q 'pals.webp' ../why || no "the missing picture isn't named"

if sh "$script" publish ../nothing app-pictures ddd 2> /dev/null; then no "published nothing"; fi
git remote set-url origin ../nowhere.git
if sh "$script" publish ../shots app-pictures eee 2> /dev/null; then no "published to a remote that can't be read"; fi
if sh "$script" 2> /dev/null; then no "ran with nothing asked"; fi
echo "site-pictures: all good"
