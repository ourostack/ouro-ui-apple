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
git fetch -q origin app-pictures
[ "$(git rev-parse "$first^{tree}")" = "$(git rev-parse 'FETCH_HEAD^{tree}')" ] || no "the same pictures came out different"

echo spare > ../shots/spare.png
echo "the wheel's new colours" > ../shots/wheel.png
[ "$(sh "$script" publish ../shots app-pictures ccc)" = changed=true ] || no "a new picture wasn't published"
git fetch -q origin app-pictures
[ "$(git rev-list --count FETCH_HEAD)" = 1 ] || no "old pictures piled up"
[ -z "$(git diff --cached --name-only)" ] || no "the checkout's own index was touched"

mkdir -p com/img/app && echo stale > com/img/app/gone.webp
sh "$script" fetch app-pictures com > ../said
grep -q ccc ../said || no "fetch doesn't say which app the pictures are of"
[ "$(ls com/img/app | tr '\n' ' ')" = "wheel-night.webp wheel.webp " ] || no "the site got: $(ls com/img/app)"
grep -q "new colours" com/img/app/wheel.webp || no "the site got an old picture"
if sh "$script" fetch app-pictures org > /dev/null 2> ../why; then no "passed a site that names no picture"; fi
grep -q 'org' ../why || no "the site that names no picture isn't named"

# Astro and Vite keep pages in src, beside the public folder.
mkdir -p astro/public astro/src/pages
echo '<img src="/img/app/wheel.webp">' > astro/src/pages/index.astro
sh "$script" fetch app-pictures astro/public > /dev/null || no "a page in src wasn't read"
[ "$(ls astro/public/img/app)" = wheel.webp ] || no "the site with its pages in src got: $(ls astro/public/img/app)"
# Vite keeps index.html beside the public folder, and a page several sites share is in neither.
mkdir -p shared
echo '<img src="/img/app/wheel-night.webp">' > shared/header.astro
echo '<a style="background: url(&quot;/img/app/wheel.webp&quot;)">' > astro/index.html
rm astro/src/pages/index.astro
OURO_SITE_SHARED=shared sh "$script" fetch app-pictures astro/public > /dev/null || no "index.html or a shared page wasn't read"
[ "$(echo $(ls astro/public/img/app))" = "wheel-night.webp wheel.webp" ] || no "with index.html and a shared page, the site got: $(ls astro/public/img/app)"
echo '<img src="/img/app/wheel.webp">' > astro/about.html
echo '<p>The wheel is at /img/app/wheel.webp.</p>' > astro/index.html
printf '/img/app/*\n  Cache-Control: no-cache\n' > astro/public/_headers
OURO_SITE_SHARED=shared sh "$script" fetch app-pictures astro/public > /dev/null || no "a host's rule or a full stop was read as a picture's name"
echo '<img src="/img/app/nope.webp">' > astro/about.html
! OURO_SITE_SHARED=shared sh "$script" fetch app-pictures astro/public 2> /dev/null || no "a missing picture on a second page beside public passed"
mkdir -p first/public && echo '<img src="/img/app/wheel.webp">' > first/index.html
! OURO_SITE_SHARED=shared sh "$script" fetch app-pictures first/public astro/public 2> /dev/null || no "the second site's pages beside public weren't read"
rm astro/about.html
echo '<img src="/img/app/nope.webp">' > extra.txt
! OURO_SITE_SHARED="shared extra.txt" sh "$script" fetch app-pictures astro/public 2> /dev/null || no "a file named in OURO_SITE_SHARED wasn't read"
! OURO_SITE_SHARED=nowhere sh "$script" fetch app-pictures astro/public 2> /dev/null || no "a shared folder that isn't there passed"
# A name put together from a folder can't be read, so it's an error and not a hole.
echo 'const from = "/img/app"; const wheel = `${from}/wheel.webp`' > astro/src/pages/wheel.js
! sh "$script" fetch app-pictures astro/public 2> /dev/null || no "a name put together from a folder passed"
# The src folder beside a site that isn't called public is somebody else's.
mkdir -p plain src
echo '<img src="/img/app/wheel.webp"><img src="/img/app-icon.webp">' > plain/index.html
echo '/img/app/old.webp' > src/notes.md
sh "$script" fetch app-pictures plain > /dev/null || no "the repository's own src folder was read as the site's"
rm -r src

echo '<img src="/img/app/pals.webp">' >> com/index.html
if sh "$script" fetch app-pictures com > /dev/null 2> ../why; then no "a page went out with a picture missing"; fi
grep -q 'pals.webp' ../why || no "the missing picture isn't named"

# A name in the wrong form is an error, not a hole in the page.
for bad in pals_night.webp Wheel.webp wheel.png '${name}.webp' ''; do
  mkdir -p bad && echo "<img src=\"/img/app/$bad\">" > bad/index.html
  if sh "$script" fetch app-pictures bad > /dev/null 2>&1; then no "passed over /img/app/$bad"; fi
done
echo '{"a": "https://example.com/img/app/wheel.webp?v=1"} url(../img/app/wheel-night.webp)' > bad/index.html
sh "$script" fetch app-pictures bad > /dev/null || no "a full address, a query or a relative one wasn't read"
[ "$(ls bad/img/app | tr '\n' ' ')" = "wheel-night.webp wheel.webp " ] || no "the site got: $(ls bad/img/app)"
if sh "$script" fetch app-pictures nowhere > /dev/null 2>&1; then no "passed a folder that isn't there"; fi

# An old job run again doesn't put old pictures back, even when the newer app's looked the same as the ones before.
save() { git -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m "$1"; git rev-parse --short=9 HEAD; }
older="$(save older)" newer="$(save newer)"
[ "$(sh "$script" publish ../shots app-pictures "$newer")" = changed=false ] || no "the same pictures counted as new"
echo "the old wheel" > ../shots/wheel.png
[ "$(sh "$script" publish ../shots app-pictures "$older" 2> ../why)" = changed=false ] || no "an older app's pictures replaced a newer one's"
grep -q "$newer" ../why || no "it doesn't say which app is newer"
[ "$(sh "$script" publish ../shots app-pictures "$newer")" = changed=true ] || no "the same app couldn't be photographed again"

if sh "$script" publish ../nothing app-pictures ddd 2> /dev/null; then no "published nothing"; fi
git remote set-url origin ../nowhere.git
if sh "$script" publish ../shots app-pictures eee 2> /dev/null; then no "published to a remote that can't be read"; fi
if sh "$script" 2> /dev/null; then no "ran with nothing asked"; fi
echo "site-pictures: all good"
