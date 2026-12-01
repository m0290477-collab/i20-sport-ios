#!/usr/bin/env python3
"""Build 25c speed table (SHOTS=31, CI host side). One launch of the app straight onto a screen:

    speed_sampler.py <udid> <out.jsonl> <name> <build> <screen> <cold|warm> <seconds> -- <launch args…>

Measures what the host can see for ANY build (so Build 24 and the new build are measured the same way):
  * visual_ms      launch → the screen is 90 % like its settled state (screenshots ~every 0.3–0.5 s, status bar
                   excluded, 48×104 grey, a pixel "matches" within 20/255). Settled = the frame at 9 s.
  * rss_peak_mb    host-side RSS peak of the app process (simulator apps are host processes), sampled ~every 0.3 s
  * cfn_req / cfn_kb  requests and response bytes from CFNetwork's own per-task summary log lines
                   ("summary for task success|failure {… response_bytes=…}") while this launch ran
  * in-app PERF speed_* lines (new build only) are merged from the launch's stdout file
Writes one JSON line to <out.jsonl>.
"""
import json, os, re, subprocess, sys, time

from PIL import Image  # pip install pillow (done by the workflow)

udid, out, name, build, screen, kind, secs = sys.argv[1:8]
secs = float(secs)
args = sys.argv[sys.argv.index("--") + 1:]
odir = os.path.dirname(out)
stdout_f = os.path.join(odir, f"speed_stdout_{name}.log")
cfn_f = os.path.join(odir, f"speed_cfn_{name}.log")
shot = f"/tmp/speed_{os.getpid()}.png"

subprocess.run(["xcrun", "simctl", "terminate", udid, "com.i20i.sport"], capture_output=True)
time.sleep(1.0)
cf = subprocess.Popen(["xcrun", "simctl", "spawn", udid, "log", "stream", "--style", "compact", "--level", "debug",
                       "--predicate", 'process == "I20Sport" AND subsystem == "com.apple.CFNetwork"'],
                      stdout=open(cfn_f, "w"), stderr=subprocess.STDOUT)
time.sleep(1.5)
t0 = time.time()
subprocess.run(["xcrun", "simctl", "launch", f"--stdout={stdout_f}", f"--stderr={stdout_f}.err", udid, "com.i20i.sport", "-speed", "YES"] + args,
               capture_output=True)
pid = None
frames, rss = [], []
while time.time() - t0 < secs:
    if pid is None:
        r = subprocess.run(["pgrep", "-n", "-f", "I20Sport.app/I20Sport"], capture_output=True, text=True)
        pid = r.stdout.strip() or None
    if pid:
        r = subprocess.run(["ps", "-o", "rss=", "-p", pid], capture_output=True, text=True)
        if r.stdout.strip().isdigit(): rss.append(int(r.stdout.strip()) / 1024)
    t = time.time() - t0
    if t < 10.5:
        if subprocess.run(["xcrun", "simctl", "io", udid, "screenshot", shot], capture_output=True).returncode == 0:
            try:
                im = Image.open(shot).convert("L")
                w, h = im.size
                im = im.crop((0, int(h * 0.065), w, h)).resize((48, 104))
                frames.append((t, list(im.getdata())))
            except Exception:
                pass
    else:
        time.sleep(0.3)
cf.terminate()
time.sleep(0.5)

def sim(a, b):
    return sum(1 for x, y in zip(a, b) if abs(x - y) <= 20) / len(a)

visual = None
settled = [f for f in frames if f[0] <= 9.2]
if settled:
    ref = settled[-1][1]
    for t, px in frames:
        if sim(px, ref) >= 0.90:
            visual = int(t * 1000); break

req = 0; kb = 0.0; tasks = set()
try:
    for line in open(cfn_f, errors="ignore"):
        m = re.search(r"Task <([0-9A-F-]+)>\.<(\d+)> summary for task (success|failure)", line)
        if m:
            tasks.add(m.group(1) + m.group(2))
            b = re.search(r"response_bytes=(\d+)", line)
            if b: kb += int(b.group(1)) / 1024
    if not tasks:   # older log format: count resumed tasks
        for line in open(cfn_f, errors="ignore"):
            m = re.search(r"Task <([0-9A-F-]+)>\.<(\d+)> resuming", line)
            if m: tasks.add(m.group(1) + m.group(2))
    req = len(tasks)
except FileNotFoundError:
    pass

app = {}
try:
    for line in open(stdout_f, errors="ignore"):
        m = re.match(r"PERF speed_(\w+)=(\S+)", line.strip())
        if m:
            v = m.group(2)
            app[m.group(1)] = int(v) if re.fullmatch(r"-?\d+", v) else v
        m = re.match(r"PERF launch_first_frame_ms=(\d+)", line.strip())
        if m: app.setdefault("first_frame_ms", int(m.group(1)))
except FileNotFoundError:
    pass

rec = {"name": name, "build": build, "screen": screen, "kind": kind, "visual_ms": visual, "frames": len(frames),
       "rss_peak_mb": round(max(rss)) if rss else None, "cfn_req": req, "cfn_kb": round(kb), **{"app_" + k: v for k, v in app.items()}}
with open(out, "a") as f:
    f.write(json.dumps(rec) + "\n")
print(json.dumps(rec))
