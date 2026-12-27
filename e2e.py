src=open("probe.py").read().split("rt=[r for r")[0]
exec(src.replace('open("labels.txt").read().split()','[l for l in open("quiet-sim.labels").read().splitlines() if l[:1]!="#"]'))
rt=[r for r in json.loads(sc("list","runtimes","-j").stdout)["runtimes"] if r["platform"]=="iOS" and r["isAvailable"]][-1]
ty=[d for d in rt["supportedDeviceTypes"] if "iPhone 17" in d["name"]][0]
A=sc("create","A",ty["identifier"],rt["identifier"]).stdout.strip()
say(f"{rt['name']}, {ty['name']}, {len(L)} services in our list")
say("| start | waiting-thread-seconds in 240 s | peak | processes | listed services running |");say("|---|---|---|---|---|")
LOGF=os.path.expanduser("~/.local/state/ouro-team/sim-boot.log")
def go(name,*lab):
    env={**os.environ,"SIM_BOOT_KEEP":"30"}
    t=last=time.time();p=subprocess.Popen(["./sim-boot",A,*lab,"--","sh","-c",f"sleep 240; xcrun simctl launch {A} com.apple.Preferences; xcrun simctl spawn {A} launchctl list > list.txt"],env=env)
    tot=peak=n=procs=0
    while p.poll() is None:
        n,procs,_=simthreads();now=time.time();tot+=n*(now-last);last=now;peak=max(peak,n);time.sleep(1)
        if procs: keepprocs=procs
    run={l.split("\t")[-1].strip() for l in open("list.txt") if l[:1].isdigit()}
    say(f"| {name} (exit {p.returncode}) | {tot:.0f} | {peak} | {keepprocs} | {len(run&set(L))} |")
    up=lambda: f"{A}) (Booted)" in sc("list","devices").stdout
    a=up();w=time.time()
    while up() and time.time()-w<240: time.sleep(2)
    out.write(f"\n<!-- up after the command: {a}; down {time.time()-w:.0f} s later -->\n");print("up after",a,"down after",round(time.time()-w));time.sleep(20)
W=sc("create","W",ty["identifier"],rt["identifier"]).stdout.strip();sc("boot",W);sc("bootstatus",W);time.sleep(120);sc("shutdown",W);time.sleep(20)
say("\n| start | waiting-thread-seconds in 240 s | peak | processes | listed services running |");say("|---|---|---|---|---|")
go("1st, new phone");go("2nd");go("3rd, everything on","/dev/null");go("4th, default list again")
sc("boot",A);sc("bootstatus",A)
off=lambda: len(re.findall(r"=> (?:disabled|true)",sc("spawn",A,"launchctl","print-disabled","system").stdout))
f="/private/var/tmp/com.apple.CoreSimulator.SimDevice."+A+"/disabled.plist";x=off();open(f,"wb").write(plistlib.dumps({}))
say(f"\nPhone started with plain simctl after that: {x} off. File emptied while it is up: it says {off()} off");sc("shutdown",A)
print(open(LOGF).read())
