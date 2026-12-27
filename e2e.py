import collections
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
    t=last=time.time();p=subprocess.Popen(["./sim-boot",A,*lab,"--","sh","-c",f"sleep 300; xcrun simctl launch {A} com.apple.Preferences; xcrun simctl spawn {A} launchctl list > list.txt"],env=env)
    tot=peak=n=procs=late=0;t0=time.time()
    while p.poll() is None:
        n,procs,_=simthreads();now=time.time();tot+=n*(now-last);late+=n*(now-last) if now-t0>200 else 0;last=now;peak=max(peak,n);time.sleep(1)
        if procs: keepprocs=procs
    run={l.split("\t")[-1].strip() for l in open("list.txt") if l[:1].isdigit()}
    say(f"| {name} (exit {p.returncode}) | {tot:.0f} (after 200 s: {late:.0f}) | {peak} | {keepprocs} | {len(run&set(L))} |")
    up=lambda: f"{A}) (Booted)" in sc("list","devices").stdout
    a=up();w=time.time()
    while up() and time.time()-w<240: time.sleep(2)
    out.write(f"\n<!-- up after the command: {a}; down {time.time()-w:.0f} s later -->\n");print("up after",a,"down after",round(time.time()-w));time.sleep(20)
base=[l for l in open("quiet-sim.labels").read().split("\n") if l.strip() not in ("com.apple.geod","com.apple.navd")]
open("maps.labels","w").write("\n".join(base));open("more.labels","w").write("\n".join(base)+"\n"+open("extra.txt").read())
E=set(open("extra.txt").read().split())
W=sc("create","W",ty["identifier"],rt["identifier"]).stdout.strip();sc("boot",W);sc("bootstatus",W);time.sleep(120);sc("shutdown",W);sc("delete",W);time.sleep(20)
def fresh(name,*lab):
    global A
    A=sc("create",name.replace(" ","-"),ty["identifier"],rt["identifier"]).stdout.strip()
    go(name,*lab)
    t=open("/private/var/tmp/com.apple.CoreSimulator.SimDevice."+A+"/launchd.log",errors="replace").read()
    c=collections.Counter(re.findall(r"\(user/\d+/([^ )]+)[^)]*\) <Notice>: Successfully spawned",t))
    print(name,"failed lookups",collections.Counter(re.findall(r"failed lookup: name = ([^,]+), requestor = ([^\\[]+)",t)).most_common(5));print(name,"spawned",sum(c.values()),"extras",{k:v for k,v in c.items() if k in E},c.most_common(12));sc("shutdown",A);sc("delete",A);time.sleep(15)
k=int(os.environ.get("FLIP","0"));order=[("58 off",),("56 off Maps on","maps.labels"),("89 off Maps on","more.labels")];order=order[k:]+order[:k]
for r in (1,2):
    for o in order: fresh(f"{o[0]} new {r}",*o[1:])
print(open(LOGF).read())
