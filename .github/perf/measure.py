import os, re, subprocess, sys, time, shutil, collections, glob

SUPPORT = os.path.expanduser("~/Library/Application Support/taskline")
OUT = "/tmp/perf"
os.makedirs(OUT, exist_ok=True)

def sh(cmd, check=False):
    return subprocess.run(cmd, shell=True, capture_output=True, text=True, check=check).stdout

def note(title, text):
    print(text, flush=True)
    enc = text.replace("%", "%25").replace("\n", "%0A")
    print(f"::notice title={title}::{enc[:3800]}", flush=True)

def body(sections):
    lines = ["# Nota grande", ""]
    for i in range(sections):
        lines += [f"## Parte {i}", "", "Um texto corrido com **negrito**, *italico*, =={w}marcado== e [[Nota 1]] para pesar.",
                  "- [ ] revisar item", "- [x] item feito", "- outro item da lista", ""]
    lines += ["FIM"]
    return "\n".join(lines) + "\n"

def vault(root, notes):
    shutil.rmtree(SUPPORT, ignore_errors=True)
    base = os.path.join(SUPPORT, root, "projects", "perf")
    os.makedirs(base)
    open(os.path.join(base, "project.md"), "w").write("---\ntype: project\ntitle: Perf\n---\n\n# Perf\n")
    for i in range(notes):
        open(os.path.join(base, f"nota-{i}.md"), "w").write(f"---\ntype: note\ntitle: Nota {i}\n---\n\n# Nota {i}\n\nTexto da nota {i}.\n")
    for name, n in (("pequena", 2), ("grande", 60)):
        open(os.path.join(base, f"{name}.md"), "w").write(f"---\ntype: note\ntitle: {name}\n---\n\n" + body(n))

def cpu(pid):
    t = sh(f"ps -o cputime= -p {pid}").strip()
    if not t:
        return float("nan")
    parts = [float(x) for x in t.replace("-", ":").split(":")]
    s = 0
    for p in parts:
        s = s * 60 + p
    return s

def mem(pid):
    out = sh(f"footprint {pid}")
    m = re.search(r"Footprint:\s*([\d.]+)\s*(KB|MB|GB)", out)
    if not m:
        out = sh(f"vmmap --summary {pid}")
        m = re.search(r"Physical footprint:\s*([\d.]+)\s*([KMG])", out)
    rss = int(sh(f"ps -o rss= -p {pid}").strip() or 0) / 1024
    foot = float(m.group(1)) * {"K": 1 / 1024, "M": 1, "G": 1024}[m.group(2)[0]] if m else -1
    return f"footprint {foot:.0f} MB, rss {rss:.0f} MB"

def launch(app, args):
    sh("pkill -x taskline"); time.sleep(1)
    sh(f"open -n '{app}' --args {args}")
    for _ in range(100):
        pid = sh("pgrep -x taskline").strip()
        if pid:
            return pid.split()[0]
        time.sleep(0.2)
    raise SystemExit("app nao abriu")

def top(path):
    best = collections.Counter()
    for line in open(path, errors="replace"):
        m = re.match(r"^[\s+!:|]*(\d+)\s+(.*?)\s+\(in ([^)]+)\)", line)
        if m and m.group(3) == "taskline":
            sym = m.group(2)[:120]
            best[sym] = max(best[sym], int(m.group(1)))
    return best

def demangle(items):
    p = subprocess.run(["xcrun", "swift-demangle", "--simplified"], input="\n".join(items), capture_output=True, text=True)
    return p.stdout.split("\n") if p.returncode == 0 else items

def typing(version, app, doc):
    vault("Estudio-demo", 40)
    pid = launch(app, "-prefersDemo YES -aelira.onboarded YES -smokeMode YES -smokeWindow YES -sidebarCollapsed NO "
                      f"-smokeDoc projects/perf/{doc}.md -smokeCursor FIM")
    time.sleep(7)
    sh("osascript -e 'tell application \"Kuroe\" to activate'")
    time.sleep(2)
    a = cpu(pid); time.sleep(6); idle = (cpu(pid) - a) / 6 * 100
    before = mem(pid)
    path = f"{OUT}/{version}-{doc}.sample.txt"
    sampler = subprocess.Popen(["sample", pid, "12", "-file", path], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    a = cpu(pid); start = time.time()
    script = 'tell application "System Events"\nrepeat 200 times\nkeystroke "a"\ndelay 0.04\nend repeat\nend tell'
    r = subprocess.run(["osascript", "-e", script], capture_output=True, text=True)
    elapsed = time.time() - start
    used = cpu(pid) - a
    time.sleep(3)
    sampler.wait(timeout=60)
    after = mem(pid)
    target = os.path.join(SUPPORT, "Estudio-demo/projects/perf", doc + ".md")
    size0 = len(body(2 if doc == "pequena" else 60))
    t0 = time.time()
    while time.time() - t0 < 30 and "aaaaaaaaaa" not in open(target).read():
        time.sleep(1)
    waited = time.time() - t0
    saved = open(target).read()
    front = sh("osascript -e 'tell application \"System Events\" to get name of first process whose frontmost is true'").strip()
    typed = len(max(re.findall(r"a{2,}", saved) or [""], key=len))
    sh(f"screencapture -x {OUT}/{version}-{doc}.png")
    sh(f"footprint {pid} > {OUT}/{version}-{doc}.footprint.txt")
    note(f"{version} digitar {doc}",
         f"cpu parado {idle:.0f}% | 200 teclas em {elapsed:.1f}s, cpu {used:.2f}s ({used * 5:.1f} ms/tecla) | gravadas {typed} (espera {waited:.0f}s, arquivo {len(saved) - size0:+d} car., frente {front}) | antes {before} | depois {after} | erro {r.stderr.strip()[:200]}")
    if os.path.exists(path):
        best = top(path).most_common(30)
        names = demangle([s for s, _ in best])
        print(f"{version} pilha {doc}", "\n".join(f"{n} {name[:110]}" for (_, n), name in zip(best, names)))

def memory(version, app, notes):
    vault("Estudio", notes)
    pid = launch(app, "-prefersDemo NO -aelira.onboarded YES")
    peak = 0
    for _ in range(40):
        peak = max(peak, int(sh(f"ps -o rss= -p {pid}").strip() or 0) / 1024)
        time.sleep(0.25)
    time.sleep(10)
    a = cpu(pid); time.sleep(6); idle = (cpu(pid) - a) / 6 * 100
    note(f"{version} memoria {notes} notas", f"cpu parado {idle:.0f}% | pico rss inicial {peak:.0f} MB | {mem(pid)}")

apps = {v: glob.glob(f"/tmp/apps/{v}/**/Kuroe.app", recursive=True)[0] for v in sys.argv[1:]}
for v, app in apps.items():
    sh(f"xattr -dr com.apple.quarantine '{app}'")
# versoes alternadas rodada a rodada: a maquina virtual oscila com o tempo
for i in range(5):
    for doc in ("pequena", "grande"):
        for v, app in (list(apps.items()) if i % 2 == 0 else list(apps.items())[::-1]):
            typing(v, app, doc)
sh("pkill -x taskline")
