"""PROBE: times each screen read in an app's own log ("Evaluating query" to "Replying to query"), and sums up load.txt."""
import datetime, pathlib, re, statistics, sys
stamp = re.compile(rb"(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d{3})")
for folder in map(pathlib.Path, sys.argv[1:]):
    for file in sorted(p for p in folder.rglob("*") if p.is_file()):
        data = file.read_bytes()
        if data.count(b"Evaluating query") < 5:
            continue
        began, first, reads = None, None, []
        for line in data.splitlines():
            ask, answer = b"Evaluating query" in line, b"Replying to query" in line
            if not (ask or answer):
                continue
            at = stamp.search(line)
            if not at:
                continue
            at = datetime.datetime.fromisoformat(at[1].decode())
            first = first or at
            if ask:
                began = at
            elif began:
                reads.append(((at - began).total_seconds(), (began - first).total_seconds() / 60)); began = None
        if not reads:
            print(f"{file.name}: {len(data)} bytes, queries but no timed reads. Sample:"); print(data[data.find(b'Evaluating query') - 200:][:500]); continue
        slow = sorted((r for r in reads if r[0] > 10), reverse=True)
        print(f"READS {file.name}: {len(data)} bytes, {len(reads)} reads, median {statistics.median(r[0] for r in reads):.2f} s, over 2 s {sum(r[0] > 2 for r in reads)}, "
              f"over 10 s {len(slow)}, slowest {max(reads)[0]:.1f} s; slow ones at " + ", ".join(f"{s:.1f} s ({m:.1f} min)" for s, m in slow))
