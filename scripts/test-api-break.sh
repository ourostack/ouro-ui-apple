#!/bin/bash
# Checks scripts/api-break.sh's verdicts against a fake `swift` and a small repository, offline: bash scripts/test-api-break.sh
set -eu
script="$(cd "$(dirname "$0")" && pwd)/api-break.sh"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
mkdir "$work/bin" "$work/repo"
printf '#!/bin/sh\n[ "$1" != build ] || { echo "/the build"; exit "${FAKE_BUILD:-0}"; }\necho "$FAKE_OUT"\nexit "$FAKE_STATUS"\n' > "$work/bin/swift"; chmod +x "$work/bin/swift"
cd "$work/repo"; git init -q
commit() { git -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -q --allow-empty -m "$1"; }
failures=0
check() { # what, wanted exit, swift's exit, swift's words
  got=0; FAKE_OUT="$4" FAKE_STATUS="$3" PATH="$work/bin:$PATH" GITHUB_STEP_SUMMARY=/dev/null bash "$script" > /dev/null || got=$?
  [ "$got" = "$2" ] || { echo "FAIL: $1: exit $got, wanted $2"; failures=$((failures + 1)); }
}
broke="  API breakage: func gone() has been removed"
printf '%s\n' 'package enum Inside { // not a struct View' 'package struct Both {' 'package struct Style {' > Inside.swift
printf '%s\n' 'public indirect enum Both { // a class above' 'extension Style {' > Both.swift; git add .
commit "Breaking: an old one"; git tag v1.2.0; commit "Not Breaking: words (#1)"
check "no break" 0 0 ""
check "a break nobody meant, though one before the release was" 1 1 "$broke"
token="  API breakage: enumelement OuroExtraColor.sjFoldShade has been added as a new enum case"
check "a new token from core" 0 1 "$token"
check "a new token, as Xcode 27's Swift also says it" 0 1 "$token [#api-digester-breaking-change]"
check "a new token beside a break" 1 1 "$token
$broke"
check "a token taken away" 1 1 "  API breakage: enumelement OuroExtraColor.sjBone has been removed"
check "a new case in any other enum" 1 1 "  API breakage: enumelement OuroThemeName.night has been added as a new enum case"
check "a comparison that failed" 3 3 "error: no such module"
diagnostic="error: invalid absolute path 'OuroHX.OuroBadge.init'"
check "an invalid symbol path is a tool failure even beside a new token" 1 1 "$token
$diagnostic"
unread="error: failed to read API digester output for OuroHX"
check "a module left unread is a tool failure even beside a new token" 1 1 "$token
$unread"
output=$(FAKE_OUT="$diagnostic" FAKE_STATUS=1 PATH="$work/bin:$PATH" GITHUB_STEP_SUMMARY=/dev/null bash "$script" || true)
case "$output" in
  *"Xcode 26"*"DEVELOPER_DIR"*) ;;
  *) echo "FAIL: invalid symbol path should suggest an Xcode 26 retry"; failures=$((failures + 1));;
esac
preview="<unknown>:0: warning: API breakage: func gone() has been removed [#api-digester-breaking-change]

No breaking changes detected in OuroAX

1 breaking change detected in OuroApp:
  💔 API breakage: func gone() has been removed
"
check "a break in OuroApp, a preview" 0 1 "$preview"
check "the same words in a covered module beside it" 1 1 "$preview
1 breaking change detected in OuroHX:
  💔 API breakage: func gone() has been removed"
check "a break that names no module beside OuroApp's" 1 1 "$preview
<unknown>:0: warning: API breakage: func other() has been removed"
check "a tool failure beside OuroApp's" 1 1 "$preview
$unread"
changed="has return type change from Swift.Int to Swift.String"
inside="  💔 API breakage: func Inside.read(_:) $changed"
check "a break in a type only the package can use" 0 1 "$inside"
check "that type taken away" 0 1 "  💔 API breakage: enum Inside has been removed"
check "a break beside one only the package can use" 1 1 "$inside
$broke"
check "a break in a type whose name starts the same" 1 1 "  💔 API breakage: func InsideOut.read(_:) $changed"
check "a break in a public type with a package one's name" 1 1 "  💔 API breakage: func Both.read(_:) $changed"
check "a break in an extension of Apple's type with a package one's name" 1 1 "  💔 API breakage: func Style.read() has been removed"
check "a break in a type a package one's comment names" 1 1 "  💔 API breakage: func View.read() has been removed"
printf '#!/bin/sh\ncase "$*" in *"(public"*) exit 2;; esac\nexec /usr/bin/git "$@"\n' > "$work/bin/git"; chmod +x "$work/bin/git"
check "a break in a public type when its name can't be read" 1 1 "  💔 API breakage: func Both.read(_:) $changed"; rm "$work/bin/git"
check "a comparison killed after it printed a break that would pass" 137 137 "$token"

# Calls that still work (scripts/api-calls). The script looks beside itself, so these run a copy.
cp "$script" "$work/api-break.sh"; script="$work/api-break.sh"; mkdir -p "$work/api-calls/v1.2.0" "$work/api-calls/v1.1.0"
printf '#!/bin/sh\nfor last; do :; done\ncase "$*" in *"-I /the build/Modules -I /the build "*) ! grep -q "not Swift" "$last";; *) exit 1;; esac\n' > "$work/bin/swiftc"; chmod +x "$work/bin/swiftc"
echo '    platforms: [.macOS(.v15)],' > Package.swift
words="  💔 API breakage: func a(_:b:) has removed default argument from parameter 1"
lost="1 breaking change detected in OuroHX:
$words"
works="// Still works in OuroHX: func a(_:b:) has removed default argument from parameter 1"
echo "$works" > "$work/api-calls/v1.1.0/a.swift"
check "a break that only calls for an older release name" 1 1 "$lost"
echo "$works" > "$work/api-calls/v1.2.0/a.swift"
check "a break whose calls still compile" 0 1 "$lost"
check "the same, as Xcode 27's Swift also says it" 0 1 "$lost [#api-digester-breaking-change]"
check "the same, said first as a warning without its module" 0 1 "<unknown>:0: warning: API breakage: ${words#*breakage: }

$lost"
check "the same words in another module" 1 1 "$lost

1 breaking change detected in OuroAX:
$words"
check "the same words with no module named" 1 1 "$words"
export FAKE_BUILD=1; check "a build folder that can't be found" 1 1 "$lost"; unset FAKE_BUILD
check "a break beside it that no calls name" 1 1 "$lost
$broke"
check "the same function losing another default" 1 1 "${lost/parameter 1/parameter 0}"
check "a tool failure beside it" 1 1 "$lost
$unread"
check "an error beside it, in a folder with a space" 1 1 "$lost
/work tree/A.swift:12:5: error: failed to build module"
for tool in awk grep; do
  printf '#!/bin/sh\ncase "$*" in *preview*|*OuroExtra*) exit 2;; esac\nexec /usr/bin/%s "$@"\n' $tool > "$work/bin/$tool"; chmod +x "$work/bin/$tool"
  check "a break when $tool fails" 1 1 "$broke"; rm "$work/bin/$tool"
done
echo "not Swift" >> "$work/api-calls/v1.2.0/a.swift"
check "a break whose calls no longer compile" 1 1 "$lost"
commit "Breaking: drop gone() (#2)"; commit "Fix a button (#3)"
check "a break an earlier merge since the release meant" 0 1 "$broke"
check "a tool failure cannot be approved by a Breaking commit" 1 1 "$broke
$diagnostic"
check "nor can a module left unread" 1 1 "$broke
$unread"
[ "$failures" = 0 ] && echo "api-break.sh: 41 cases pass"
