set -u
cd app; export OURO=1.21.0 OURO_RULE=minorVersion FLAGS=
R=Throwaway.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved
fresh() { rm -rf Throwaway.xcodeproj; xcodegen generate > /dev/null; }
build() { xcodebuild build -project Throwaway.xcodeproj -scheme Throwaway -destination 'generic/platform=iOS Simulator' -derivedDataPath "$RUNNER_TEMP/$1" -clonedSourcePackagesDirPath "$RUNNER_TEMP/$1-p" CODE_SIGNING_ALLOWED=NO $2 > "$1.log" 2>&1; echo "SEE| $1: build exit $?"; grep -E "ouro-ui-apple.* @ |error:" "$1.log" | sort -u | head -5; }
echo "== without the list"; fresh; build without ""; grep '"version"' "$R"; sh "$TESTED_PACKAGES" check Throwaway.xcodeproj; echo "SEE| without: check exit $?"
echo "== with the list"; fresh; sh "$TESTED_PACKAGES" use Throwaway.xcodeproj; echo "SEE| with: use exit $?"; build with -onlyUsePackageVersionsFromResolvedFile; grep '"version"' "$R"; sh "$TESTED_PACKAGES" check Throwaway.xcodeproj; echo "SEE| with: check exit $?"
echo "== a list that does not fit"; export OURO=1.20.0; fresh; sh "$TESTED_PACKAGES" use Throwaway.xcodeproj; echo "SEE| unfit: use exit $?"; build unfit -onlyUsePackageVersionsFromResolvedFile
grep '"version"' "$R"; sh "$TESTED_PACKAGES" check Throwaway.xcodeproj; echo "SEE| unfit: check exit $?"
exit 0
