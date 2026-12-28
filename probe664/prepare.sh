set -eu
here="$(cd "$(dirname "$0")" && pwd)"
perl -0pi -e 's#(url: https://github.com/ourostack/ouro-ui-apple\n\s+)(?:exactVersion|revision): \S+#$1branch: slugger-mini/feel-taps-notification#' app/project.yml
grep "branch: slugger-mini" app/project.yml
cp "$here/TapTests.swift" app/UITests/TapTests.swift
if [ "$1" = fixed ]; then
python3 - <<'PY'
p='app/HousesitterKit/Sources/HousesitterKit/Alerts.swift'
t=open(p).read()
a='''willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        await talking ? [] : [.banner, .list, .sound]
    }'''
b='''willPresent notification: UNNotification, withCompletionHandler done: @escaping @Sendable (UNNotificationPresentationOptions) -> Void) {
        Task { @MainActor in done(talking ? [] : [.banner, .list, .sound]) }
    }'''
c='''didReceive response: UNNotificationResponse) async {'''
d='''didReceive response: UNNotificationResponse, withCompletionHandler done: @escaping @Sendable () -> Void) {'''
e='''        await MainActor.run { (self.turn, tapped) = (kind == .leave ? nil : turn, kind ?? .answer) }'''
f='''        Task { @MainActor in
            (self.turn, tapped) = (kind == .leave ? nil : turn, kind ?? .answer)
            done()
        }'''
for x,y in ((a,b),(c,d),(e,f)):
    assert t.count(x)==1,x
    t=t.replace(x,y)
open(p,'w').write(t)
PY
fi
cd app && xcodegen -q
