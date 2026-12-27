import subprocess,time,collections,plistlib,os,sys,json,pathlib,re
exec(open("threads.py").read())
L=open("labels.txt").read().split()
def sh(*a,t=300):
    try: return subprocess.run(a,capture_output=True,text=True,timeout=t)
    except subprocess.TimeoutExpired: return subprocess.CompletedProcess(a,99,"","timeout")
sc=lambda *a,**k: sh("xcrun","simctl",*a,**k)
def simthreads():
    o=snap();n=0;procs=0;c=collections.Counter()
    for p,(pp,cm,r) in o.items():
        x=p;k=0
        while x in o and x>1 and k<30:
            if o[x][1]=="launchd_sim": n+=max(r,0);procs+=1;c[cm]+=max(r,0);break
            x=o[x][0];k+=1
    return n,procs,c
out=open("result.md","a")
def say(s): print(s,flush=True);out.write(s+"\n");out.flush()
def boot(name,udid,secs=240,after=None):
    t=time.time();sc("boot",udid);extra=after() if after else "";b=sc("bootstatus",udid,t=400).returncode;ready=time.time()-t
    tot=0;peak=0;last=t;quiet=None;c=collections.Counter();n=procs=0;first60=0
    while time.time()-t<secs:
        n,procs,x=simthreads();now=time.time();tot+=n*(now-last);last=now;peak=max(peak,n);c+=x
        if n<10 and quiet is None: quiet=now-t
        if n>=20: quiet=None
        time.sleep(1)
    st=sc("spawn",udid,"launchctl","list",t=60).stdout
    run={l.split("\t")[-1] for l in st.splitlines() if l[:1].isdigit()}
    a=time.time();lr=sc("launch",udid,"com.apple.Preferences",t=120);la=time.time()-a
    load=sh("sysctl","-n","vm.loadavg").stdout.split()[1:4]
    say(f"| {name} | {ready:.0f} | {tot:.0f} | {peak} | {('%.0f'%quiet) if quiet else 'no'} | {procs} | {len(run&set(L))} | {la:.1f} (exit {lr.returncode}) | {'/'.join(load)} | {extra} {', '.join(k for k,_ in c.most_common(6))} |")
    sc("shutdown",udid);time.sleep(25)
rt=[r for r in json.loads(sc("list","runtimes","-j").stdout)["runtimes"] if r["platform"]=="iOS" and r["isAvailable"]][-1]
ty=[d for d in rt["supportedDeviceTypes"] if "iPhone-17" in d["identifier"] or "iPhone 17" in d["name"]] or rt["supportedDeviceTypes"]
say(f"{rt['name']} ({rt['buildversion']}), {ty[0]['name']}, {os.cpu_count()} processors, {len(L)} services")
say("| boot | ready s | waiting-thread-seconds in 240 s | peak | under 10 from s | processes | listed services running | Settings launch s | load | busiest |")
say("|---|---|---|---|---|---|---|---|---|---|")
mk=lambda n: sc("create",n,ty[0]["identifier"],rt["identifier"]).stdout.strip()
data=lambda u: pathlib.Path.home()/f"Library/Developer/CoreSimulator/Devices/{u}/data"
def disable(u):
    def f():
        t=time.time();bad=0
        for l in L:
            r=sc("spawn",u,"launchctl","disable","system/"+l,t=60)
            if r.returncode: bad+=1;err=r.stderr[:80]
        return f"disable took {time.time()-t:.0f}s, {bad} failed;"
    return f
A=mk("A")
boot("A first, plain",A)
boot("A again, plain",A)
boot("A again, plain",A)
boot("A, services disabled inside it",A,120,disable(A))
found=[str(p.relative_to(data(A))) for p in data(A).rglob("disabled*.plist")]
say(f"\nfiles: {found}\n")
boot("A after disabling",A)
boot("A after disabling, again",A)
r=sc("boot",A);sc("bootstatus",A);say("\nprint-disabled lines: "+str(sc("spawn",A,"launchctl","print-disabled","system").stdout.count("=>")));sc("shutdown",A)
B=mk("B")
if found:
    src=data(A)/found[0];say("plist: "+str(plistlib.loads(src.read_bytes()))[:300]+"\n")
    dst=data(B)/found[0];dst.parent.mkdir(parents=True,exist_ok=True);dst.write_bytes(plistlib.dumps({l:True for l in L}))
    boot("B first, file written before boot",B)
    boot("B again",B)
