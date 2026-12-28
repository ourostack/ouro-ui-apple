set -eu
here="$(cd "$(dirname "$0")" && pwd)"
pin() { perl -0pi -e 's#(url: https://github.com/ourostack/ouro-ui-apple\n\s+)(?:exactVersion|revision): \S+#$1branch: slugger-mini/feel-words-change-unasked#' "$1"; grep "branch: slugger-mini" "$1"; }
case "$1" in
broken|fixed)
  pin app/project.yml
  cp "$here/KnownTests-housesitter.swift" app/UITests/KnownTests.swift
  # The app at its old commit, with the sample that can hold a Mac's answer.
  [ "$1" = fixed ] || cp "$here/page-sample.py" scripts/page-sample.py
  cd app && xcodegen -q ;;
poopalz)
  pin project.yml
  cp "$here/KnownTests-poopalz.swift" PoopalzUITests/KnownTests.swift
  f=Packages/PoopalzCore/Sources/PoopalzCore/FakePoopalzService.swift
  perl -pi -e 's#^(    private func check\(signedIn: Bool = true\) throws \{)$#$1\n        while FileManager.default.fileExists(atPath: "/tmp/ouro-hold") { Thread.sleep(forTimeInterval: 0.1) }#' $f
  grep -n ouro-hold $f
  # The fake keeps its account only in memory, so a second launch would be signed out by its first answer.
  m=Poopalz/App/AppModel.swift
  perl -pi -e 's#FakePoopalzService\(seed: seed\)#FakePoopalzService(seed: seed, account: defaults.data(forKey: Keys.account).flatMap { try? JSONDecoder.poopalz.decode(Account.self, from: \$0) })#' $m
  grep -n 'FakePoopalzService(seed: seed, account' $m
  xcodegen -q ;;
anyhoo)
  xcodebuild -downloadComponent MetalToolchain
  pin project.yml
  cp "$here/KnownTests-anyhoo.swift" GatefoldUITests/KnownTests.swift
  f=Gatefold/Sync/FakeSyncService.swift
  perl -pi -e 's#^(\s+)(if latency > \.zero \{ try await Task\.sleep\(for: latency\) \})$#$1while FileManager.default.fileExists(atPath: "/tmp/ouro-hold") { try await Task.sleep(for: .milliseconds(100)) }\n$1$2#' $f
  grep -n ouro-hold $f
  xcodegen -q ;;
esac
