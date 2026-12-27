src=open("probe.py").read().split("rt=[r for r")[0]
exec(src.replace('open("labels.txt").read().split()','[l for l in open("quiet-sim.labels").read().splitlines() if l[:1]!="#"]'))
rt=[r for r in json.loads(sc("list","runtimes","-j").stdout)["runtimes"] if r["platform"]=="iOS" and r["isAvailable"]][-1]
ty=[d for d in rt["supportedDeviceTypes"] if "iPhone 17" in d["name"]][0]
mk=lambda n: sc("create",n,ty["identifier"],rt["identifier"]).stdout.strip()
def write(u,names):
    d=pathlib.Path("/private/var/tmp/com.apple.CoreSimulator.SimDevice."+u);new=not d.exists()
    d.mkdir(mode=0o755,exist_ok=True);(d/"disabled.plist").write_bytes(plistlib.dumps({n:True for n in names}));return new
def show(u):
    d=pathlib.Path("/private/var/tmp/com.apple.CoreSimulator.SimDevice."+u)
    p=d/"disabled.plist"
    say(f"\\n<!-- {sh('ls','-la',str(d)).stdout[:900]} file: {len(plistlib.loads(p.read_bytes())) if p.exists() else 'gone'}; print-disabled {len(re.findall(r'=> (?:disabled|true)',sc('spawn',u,'launchctl','print-disabled','system').stdout))} -->\\n")
say(f"{rt['name']}, {ty['name']}, {os.cpu_count()} processors, {len(L)} services; each start is of the phone named")
say("| start | ready s | waiting-thread-seconds in 240 s | peak | under 10 from s | processes | listed services running | Settings launch s | load | busiest |")
say("|---|---|---|---|---|---|---|---|---|---|")
W=mk("W");boot("warm-up phone, first start, plain",W)
A=mk("A");write(A,L);boot("new phone A, file written before its first start",A)
B=mk("B");boot("new phone B, first start, plain",B)
C=mk("C");write(C,L);boot("new phone C, file written before its first start",C)
write(C,[]);boot("C again, file emptied",C)
write(C,L);sc("boot",C);sc("bootstatus",C);show(C);sc("shutdown",C)
