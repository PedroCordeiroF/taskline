import os, sys, time, glob, subprocess
src = open(".github/perf/measure.py").read().split("\napps =")[0]
exec(src)

ARGS = "-prefersDemo YES -aelira.onboarded YES -smokeMode YES -smokeWindow YES -sidebarCollapsed NO "
DOC = "projects/perf/{}.md"
BASE = vault

def seed(notes, tasks):
    BASE("Estudio-demo", notes)
    d = os.path.join(SUPPORT, "Estudio-demo", "tasks"); os.makedirs(d, exist_ok=True)
    for i in range(tasks):
        uid = f"00000000-0000-4000-8000-{i:012d}"
        open(os.path.join(d, uid + ".md"), "w").write(f"---\nid: {uid}\ntitle: Tarefa {i}\nstatus: todo\nproject: perf\n---\n\nVer [[Nota {i % 40}]].\n")

def foot(pid):
    out = sh(f"vmmap --summary {pid}")
    def get(label):
        m = re.search(label + r":\s*([\d.]+)([KMG])", out)
        return float(m.group(1)) * {"K": 1 / 1024, "M": 1, "G": 1024}[m.group(2)] if m else -1
    return get(r"Physical footprint"), get(r"Physical footprint \(peak\)"), out

def row(v, stage, pid, dump=None):
    now, peak, out = foot(pid)
    print(f"RESULTADO {v} {stage}: {now:.0f} MB (pico {peak:.0f} MB)", flush=True)
    if dump:
        open(f"{OUT}/{v}-{dump}.vmmap.txt", "w").write(out)
        print("\n".join(f"VMMAP {v} {dump} {l}" for l in out.split("REGION TYPE")[-1].splitlines()[:60]), flush=True)
        print("\n".join(f"HEAP {v} {dump} {l}" for l in sh(f"heap {pid} | head -60").splitlines()), flush=True)

def type_keys(n):
    sh("osascript -e 'tell application \"System Events\"' -e 'repeat %d times' -e 'keystroke \"a\"' -e 'delay 0.04' -e 'end repeat' -e 'end tell'" % n)

def switch(n):
    sh("osascript -e 'tell application \"System Events\"' -e 'repeat %d times' -e 'key code 30 using {command down, shift down}' -e 'delay 0.4' -e 'end repeat' -e 'end tell'" % n)

apps = {v: glob.glob(f"/tmp/apps/{v}/**/Kuroe.app", recursive=True)[0] for v in sys.argv[1:]}
for v, app in apps.items():
    sh(f"xattr -dr com.apple.quarantine '{app}'")
    for notes, tasks in ((40, 0), (500, 1000)):
        seed(notes, tasks)
        pid = launch(app, ARGS + f"-smokeTabs {DOC.format('pequena')},{DOC.format('grande')} -smokeDoc {DOC.format('grande')} -smokeCursor FIM")
        time.sleep(15); sh("osascript -e 'tell application \"Kuroe\" to activate'"); time.sleep(3)
        s = f"{notes}n/{tasks}t"
        big = notes > 40
        row(v, f"{s} 1-aberto", pid, "aberto" if not big else None)
        type_keys(600); time.sleep(5); row(v, f"{s} 2-apos 600 teclas", pid)
        type_keys(1200); time.sleep(5); row(v, f"{s} 3-apos 1800 teclas", pid, "digitado" if not big else None)
        switch(60); time.sleep(5); row(v, f"{s} 4-apos 60 trocas", pid)
        switch(120); time.sleep(5); row(v, f"{s} 5-apos 180 trocas", pid, "trocas" if not big else None)
        a = cpu(pid); time.sleep(150); print(f"RESULTADO {v} {s} cpu parado 150s: {(cpu(pid) - a) / 150 * 100:.1f}%", flush=True)
        row(v, f"{s} 6-apos 150s parado", pid)
sh("pkill -x taskline")
