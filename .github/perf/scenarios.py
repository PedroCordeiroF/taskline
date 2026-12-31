import os, sys, time, glob, statistics, subprocess
src = open(".github/perf/measure.py").read().split("\napps =")[0]
exec(src)

BASE = vault
def seed(root, notes, tasks):
    BASE(root, notes)
    d = os.path.join(SUPPORT, root, "tasks"); os.makedirs(d, exist_ok=True)
    for i in range(tasks):
        uid = f"00000000-0000-4000-8000-{i:012d}"
        extra = f"external_ref: perf-{i}\n" if i % 2 else ""
        open(os.path.join(d, uid + ".md"), "w").write(
            f"---\nid: {uid}\ntitle: Tarefa {i}\nstatus: todo\nproject: perf\n{extra}---\n\nVer [[Nota {i % 40}]].\n")

ARGS = "-prefersDemo YES -aelira.onboarded YES -smokeMode YES -smokeWindow YES -sidebarCollapsed NO "
DOC = "projects/perf/{}.md"

def settle(pid, start):
    last, quiet, at = cpu(pid), 0, time.time()
    while time.time() - start < 90:
        time.sleep(0.5); now = cpu(pid)
        if now - last < 0.03:
            quiet += 1
            if quiet >= 4: break
        else:
            quiet, at = 0, time.time()
        last = now
    return at - start, cpu(pid)

def front():
    sh("osascript -e 'tell application \"Kuroe\" to activate'"); time.sleep(2)

def key(code, mods, times):
    sh("osascript -e 'tell application \"System Events\"' -e 'repeat %d times' -e 'key code %d using {%s}' -e 'delay 0.5' -e 'end repeat' -e 'end tell'" % (times, code, mods))

def shot(name):
    sh(f"screencapture -x {OUT}/{name}.png")
    return open(f"{OUT}/{name}.png", "rb").read()

SCROLL = r'''
import CoreGraphics
import Foundation
let a = CommandLine.arguments
let p = CGPoint(x: Double(a[1])!, y: Double(a[2])!)
CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
usleep(200000)
for _ in 0..<Int(a[4])! {
    CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(a[3])!, wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap)
    usleep(16000)
}
'''
open("/tmp/scroll.swift", "w").write(SCROLL)
sh("swiftc -O /tmp/scroll.swift -o /tmp/scroll", check=True)

def med(label, values, unit):
    print(f"RESULTADO {label}: mediana {statistics.median(values):.2f} {unit} | rodadas {', '.join(f'{v:.2f}' for v in values)}", flush=True)

apps = {v: glob.glob(f"/tmp/apps/{v}/**/Kuroe.app", recursive=True)[0] for v in sys.argv[1:]}
for v, app in apps.items():
    sh(f"xattr -dr com.apple.quarantine '{app}'")
    for notes, tasks in ((40, 0), (500, 1000)):
        wall, used = [], []
        for i in range(4):
            seed("Estudio-demo", notes, tasks)
            start = time.time()
            pid = launch(app, ARGS + "-smokeDoc " + DOC.format("grande"))
            w, c = settle(pid, start)
            if i: wall.append(w); used.append(c)
        med(f"{v} abrir {notes}n/{tasks}t tempo", wall, "s")
        med(f"{v} abrir {notes}n/{tasks}t cpu", used, "s")

    per, moved = [], []
    for i in range(3):
        seed("Estudio-demo", 40, 200)
        pid = launch(app, ARGS + f"-smokeTabs {DOC.format('pequena')},{DOC.format('grande')} -smokeDoc {DOC.format('pequena')}")
        time.sleep(8); front()
        before = shot(f"{v}-troca-antes"); key(30, "command down, shift down", 1); time.sleep(1)
        moved.append(shot(f"{v}-troca-depois") != before)
        a = cpu(pid); key(30, "command down, shift down", 20); time.sleep(3)
        per.append((cpu(pid) - a) / 20 * 1000)
    med(f"{v} troca de nota cpu (tela mudou {sum(moved)}/3)", per, "ms/troca")

    total, moved = [], []
    for i in range(3):
        seed("Estudio-demo", 40, 0)
        pid = launch(app, ARGS + "-smokeDoc " + DOC.format("grande"))
        time.sleep(8); front()
        pos = sh("osascript -e 'tell application \"System Events\" to tell process \"taskline\" to get {position, size} of window 1'").strip()
        x, y, w, h = [float(n) for n in pos.split(",")]
        cx, cy = x + w * 0.55, y + h * 0.55
        before = shot(f"{v}-rola-antes")
        sampler = subprocess.Popen(["sample", pid, "8", "-file", f"{OUT}/{v}-rolagem.sample.txt"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        a = cpu(pid)
        sh(f"/tmp/scroll {cx} {cy} -20 150"); time.sleep(1)
        moved.append(shot(f"{v}-rola-depois") != before)
        sh(f"/tmp/scroll {cx} {cy} 20 150"); time.sleep(2)
        total.append((cpu(pid) - a) / 300 * 1000)
        sampler.wait(timeout=60)
    med(f"{v} rolagem cpu (tela mudou {sum(moved)}/3)", total, "ms/passo")
    best = top(f"{OUT}/{v}-rolagem.sample.txt").most_common(12)
    print(f"{v} pilha rolagem", "\n".join(f"{n} {s[:110]}" for (_, n), s in zip(best, demangle([s for s, _ in best]))), flush=True)

    g = globals()
    for doc in ("pequena", "grande"):
        for i in range(3):
            g["vault"] = lambda root, notes: seed(root, 500, 1000)
            SUMMARY.clear()
            typing(v + "-muitas-tarefas", app, doc)
            g["vault"] = BASE
sh("pkill -x taskline")
