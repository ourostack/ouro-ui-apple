set -u
cd app; bad=0
go() { export OURO="$1" OURO_RULE=exactVersion FLAGS="$2"; rm -rf Throwaway.xcodeproj; xcodegen generate -q
  xcodebuild build-for-testing -project Throwaway.xcodeproj -scheme Throwaway -destination 'generic/platform=iOS Simulator' -derivedDataPath "$RUNNER_TEMP/$1" CODE_SIGNING_ALLOWED=NO > "$1.log" 2>&1 || { bad=1; echo "== $1 failed"; grep -E "error:" "$1.log" | sort -u | head -30; return; }
  mkdir -p "$RUNNER_TEMP/p/$1"; cp Throwaway.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved "$RUNNER_TEMP/p/$1/"
  tar -czf "$RUNNER_TEMP/p/$1/products.tgz" -C "$RUNNER_TEMP/$1/Build" Products; echo "SEE| $1 built"; }
go 1.21.2 "HAS_SENT HAS_UNASKED"; [ $bad = 0 ] || exit 1
go 1.19.0 HAS_SENT; go 1.18.0 HAS_SENT; go 1.16.0 ""
exit $bad
