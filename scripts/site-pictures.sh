#!/bin/sh
# Keeps an app's pictures on its website the same as the app, with nobody taking them. A UI test takes them on CI, a branch
# that only CI writes keeps them, and the site fetches them from there when it's checked and deployed.
#
#   sh scripts/site-pictures.sh pick <result bundle> <folder>            on a Mac, after the test
#   sh scripts/site-pictures.sh publish <folder> <branch> <app commit>   on Linux or a Mac with cwebp, in the site's repository
#   sh scripts/site-pictures.sh fetch <branch> <public folder>...        anywhere, in the site's repository
#
# - `pick` saves each picture the test attached as `site-<name>` to <folder>/<name>.png.
# - `publish` makes each one a WebP 750 pixels wide (OURO_SITE_PICTURE_WIDTH) and makes them the branch's only commit, so old
#   pictures don't pile up in the repository. It prints changed=true, or changed=false when the branch already holds these, or
#   holds a newer app's: run an old job again and it can't put old pictures back. That needs the checkout's whole history.
# - `fetch` puts the pictures a site's files name, as /img/app/<name>.webp, in <public folder>/img/app, and no others. It
#   reads that folder and, when it's called public, the src folder and .html files beside it, where Astro and Vite keep pages.
#   Name any other folder or file with pages in it, such as one several sites share, in OURO_SITE_SHARED, with spaces between.
#   It fails when they name none, when the branch lacks one or when a name isn't written out in that form, so a page never goes
#   out with a hole in it. Have git ignore <public folder>/img/app.
#
# A picture only changes when the app does if the test holds the clock, the people in it, the status bar and anything that
# moves or lands at random. Poopalz is the example: .github/workflows/site-pictures.yml and PoopalzUITests/SitePicturesUITests.swift in
# ourostack/poopalz.
set -eu

fail() { echo "site-pictures: $1" >&2; exit 1; }
usage() { sed -n '5,7s/^# *//p' "$0" >&2; exit 2; }

pick() {
  [ $# = 2 ] || usage
  all="$(mktemp -d)"
  trap 'rm -rf "$all"' EXIT
  xcrun xcresulttool export attachments --path "$1" --output-path "$all" > /dev/null
  mkdir -p "$2"
  # xcresulttool adds "_<number>_<id>.png" to the name the test gave.
  jq -r '.[].attachments[] | (.suggestedHumanReadableName | sub("_[0-9]+_[0-9A-Fa-f-]+\\.png$"; "")) as $name
    | select((.exportedFileName | endswith(".png")) and ($name | test("^site-[a-z0-9-]+$")))
    | "\(.exportedFileName) \($name | ltrimstr("site-"))"' "$all/manifest.json" > "$all/names"
  [ -s "$all/names" ] || fail "the test attached no picture named site-<name>"
  while read -r file name; do cp "$all/$file" "$2/$name.png"; done < "$all/names"
}

publish() {
  [ $# = 3 ] || usage
  folder="$1" branch="$2" commit="$3"
  work="$(mktemp -d)"
  trap 'rm -rf "$work"' EXIT
  mkdir "$work/new"
  for png in "$folder"/*.png; do
    [ -f "$png" ] || fail "there are no pictures in $folder"
    cwebp -quiet -q 82 -resize "${OURO_SITE_PICTURE_WIDTH:-750}" 0 "$png" -o "$work/new/$(basename "$png" .png).webp"
  done
  tree="$(tree_of "$work/new")"
  changed=true
  # Asked apart from the fetch: a branch that isn't there yet is fine, and a remote that can't be read isn't.
  old="$(git ls-remote origin "refs/heads/$branch" | cut -f1)"
  if [ -n "$old" ]; then
    git fetch -q --depth 1 origin "refs/heads/$branch"
    held="$(git log -1 --format=%s FETCH_HEAD | sed -n 's/^The app.s pictures at \([^ ]*\)$/\1/p')"
    if [ -n "$held" ] && [ "$held" != "$commit" ] && git merge-base --is-ancestor "$commit" "$held" 2> /dev/null; then
      echo "site-pictures: $branch has the app at $held, which is newer than $commit" >&2
      echo changed=false; return
    fi
    [ "$(git rev-parse 'FETCH_HEAD^{tree}')" != "$tree" ] || changed=false
  fi
  new="$(git -c user.name=site-pictures -c user.email=site-pictures@users.noreply.github.com commit-tree "$tree" -m "The app's pictures at $commit")"
  # The same pictures are pushed too, so the branch says the newest app they're of. The lease holds the push to the branch as it was read, so two runs can't cross.
  git push -q --force-with-lease="refs/heads/$branch:$old" origin "$new:refs/heads/$branch"
  echo "changed=$changed"
}

# Writes a folder's files as a git tree, away from the checkout's own index.
tree_of() {
  index="$work/index"
  for file in "$1"/*; do
    GIT_INDEX_FILE="$index" git update-index --add --cacheinfo "100644,$(git hash-object -w --no-filters "$file"),$(basename "$file")"
  done
  GIT_INDEX_FILE="$index" git write-tree
}

# Where the pages that go with a public folder are, one path a line.
sources() {
  echo "$1"
  if [ "$(basename "$1")" = public ]; then
    for beside in "$(dirname "$1")/src" "$(dirname "$1")"/*.html; do [ ! -e "$beside" ] || echo "$beside"; done
  fi
  for shared in ${OURO_SITE_SHARED:-}; do echo "$shared"; done
}

fetch() {
  [ $# -ge 2 ] || usage
  branch="$1"; shift
  for shared in ${OURO_SITE_SHARED:-}; do [ -e "$shared" ] || fail "OURO_SITE_SHARED names $shared, and it isn't there"; done
  git fetch -q --depth 1 origin "refs/heads/$branch" || fail "there's no branch $branch to fetch the app's pictures from"
  from="$(git rev-parse FETCH_HEAD)"
  git log -1 --format=%s "$from"
  for public; do
    [ -d "$public" ] || fail "there's no folder $public"
    rm -rf "$public/img/app"
    # Anything after img/app/, or a quote straight after img/app, so a name in the wrong form is an error here and not a hole in the page.
    # _headers and _redirects are the host's rules, where /img/app/* is a pattern. A full stop at the end is a sentence's.
    names="$(sources "$public" | tr '\n' '\0' | xargs -0 grep -rhoIE --exclude=_headers --exclude=_redirects "img/app(/[^][:space:]\"'\`()<>,;?#&\\\\]*|[\"'\`&])" | sed "s|^img/app/\{0,1\}||; s|^[\"'\`&]\$||; s|\.\$||; s|^\$|(nothing)|" | sort -u)"
    [ -n "$names" ] || fail "nothing in $public, or in the pages beside it, names a picture as /img/app/<name>.webp"
    mkdir -p "$public/img/app"
    set -f
    for name in $names; do
      case "$name" in *.webp) ;; *) fail "$public names img/app/$name, and an app's picture is /img/app/<name>.webp" ;; esac
      case "${name%.webp}" in "" | *[!a-z0-9-]*) fail "$public names img/app/$name, and a picture's name is small letters, digits and dashes" ;; esac
      git cat-file -e "$from:$name" 2> /dev/null || fail "$public names /img/app/$name, and the app's pictures on $branch have none. Take it in the UI test first, merge that, then name it on the page."
      git cat-file blob "$from:$name" > "$public/img/app/$name"
    done
    set +f
    echo "$public: $(echo "$names" | wc -l | tr -d ' ') pictures"
  done
}

[ $# -ge 1 ] || usage
command="$1"; shift
case "$command" in
  pick) pick "$@" ;;
  publish) publish "$@" ;;
  fetch) fetch "$@" ;;
  *) usage ;;
esac
