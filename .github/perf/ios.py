import os, re, subprocess, time, shutil, statistics, plistlib

OUT = "/tmp/perf"; os.makedirs(OUT, exist_ok=True)
APP = "app.taskline.ios"; FLOOR_ID = "perf.floor"

def sh(cmd, check=False):
    return subprocess.run(cmd, shell=True, capture_output=True, text=True, check=check).stdout

def body(sections):
    lines = ["# Nota grande", ""]
    for i in range(sections):
        lines += [f"## Parte {i}", "", "Um texto corrido com **negrito**, *italico*, =={w}marcado== e [[Nota 1]] para pesar.",
                  "- [ ] revisar item", "- [x] item feito", "- outro item da lista", ""]
    lines += ["FIM"]
    return "\n".join(lines) + "\n"

def cpu(pid):
    s = 0
    for p in sh(f"ps -o cputime= -p {pid}").strip().replace("-", ":").split(":"):
        s = s * 60 + float(p or "nan")
    return s

def med(label, values, unit):
    print(f"RESULTADO {label}: mediana {statistics.median(values):.2f} {unit} | rodadas {', '.join(f'{v:.2f}' for v in values)}", flush=True)

FLOOR = r"""
import UIKit
@main final class D: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    var saved = ""
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("floor.md")
        let view = UITextView()
        view.text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        view.font = .preferredFont(forTextStyle: .body)
        let root = UIViewController(); root.view = view
        window = UIWindow(frame: UIScreen.main.bounds)
        window?.rootViewController = root
        window?.makeKeyAndVisible()
        saved = view.text
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            view.becomeFirstResponder()
            view.selectedRange = NSRange(location: (view.text as NSString).length, length: 0)
        }
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [self] _ in
            if view.text != saved { saved = view.text; try? saved.write(to: file, atomically: true, encoding: .utf8) }
        }
        return true
    }
}
"""

device = re.search(r"[0-9A-F-]{36}", [l for l in sh("xcrun simctl list devices available").splitlines() if re.search(r"iPhone 1[567]", l)][0]).group(0)
sh(f"xcrun simctl boot {device}"); sh(f"xcrun simctl bootstatus {device} -b")
sh("open -a Simulator"); time.sleep(15)

# piso
os.makedirs("/tmp/Floor.app", exist_ok=True)
open("/tmp/floor.swift", "w").write(FLOOR)
sdk = sh("xcrun --sdk iphonesimulator --show-sdk-path").strip()
arch = sh("uname -m").strip()
sh(f"xcrun -sdk iphonesimulator swiftc -O -parse-as-library -sdk '{sdk}' -target {arch}-apple-ios17.0-simulator /tmp/floor.swift -o /tmp/Floor.app/Floor", check=True)
plistlib.dump({"CFBundleIdentifier": FLOOR_ID, "CFBundleExecutable": "Floor", "CFBundleName": "Floor", "CFBundlePackageType": "APPL",
               "CFBundleVersion": "1", "CFBundleShortVersionString": "1", "UILaunchScreen": {}}, open("/tmp/Floor.app/Info.plist", "wb"))
sh("codesign -s - -f /tmp/Floor.app")
sh(f"xcrun simctl install {device} /tmp/Floor.app", check=True)

def launch(app, args=""):
    sh(f"xcrun simctl terminate {device} {APP}"); sh(f"xcrun simctl terminate {device} {FLOOR_ID}"); time.sleep(1)
    out = sh(f"xcrun simctl launch {device} {app} {args}", check=True)
    return out.strip().split()[-1]

def container(app):
    return sh(f"xcrun simctl get_app_container {device} {app} data", check=True).strip()

def typing(label, pid, target, size0, rounds, sample=None):
    time.sleep(8)
    sh("osascript -e 'tell application \"Simulator\" to activate'"); time.sleep(2)
    if sample:
        subprocess.Popen(["sample", pid, "10", "-file", sample], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    a = cpu(pid)
    script = 'tell application "System Events"\nrepeat 200 times\nkeystroke "a"\ndelay 0.04\nend repeat\nend tell'
    r = subprocess.run(["osascript", "-e", script], capture_output=True, text=True)
    time.sleep(4)
    used = cpu(pid) - a
    saved = open(target).read()
    typed = len(max(re.findall(r"a{2,}", saved) or [""], key=len))
    print(f"{label}: gravou {typed}, arquivo {len(saved) - size0:+d}, erro {r.stderr.strip()[:120]}", flush=True)
    rounds.append(used * 5)
    print(f"RESULTADO {label} memoria: {int(sh(f'ps -o rss= -p {pid}').strip() or 0) / 1024:.0f} MB rss", flush=True)

def pilha(label, path):
    if not os.path.exists(path): return
    best = {}
    for line in open(path, errors="replace"):
        m = re.match(r"^[\s+!:|]*(\d+)\s+(.*?)\s+\(in ([^)]+)\)", line)
        if m and m.group(3).startswith("TasklineIOS"):
            best[m.group(2)[:200]] = max(best.get(m.group(2)[:200], 0), int(m.group(1)))
    items = sorted(best.items(), key=lambda x: -x[1])[:25]
    names = subprocess.run(["xcrun", "swift-demangle", "--simplified"], input="\n".join(s for s, _ in items), capture_output=True, text=True).stdout.split("\n")
    print(f"PILHA {label}\n" + "\n".join(f"PILHA {c} {n[:110]}" for (_, c), n in zip(items, names)), flush=True)

for name, n in (("pequena", 2), ("grande", 60)):
    res = []
    for i in range(3):
        path = os.path.join(container(FLOOR_ID), "Documents", "floor.md")
        os.makedirs(os.path.dirname(path), exist_ok=True); open(path, "w").write(body(n))
        typing(f"piso ios {name} {i}", launch(FLOOR_ID), path, len(body(n)), res)
    med(f"piso UITextView puro {name} digitar (simulador)", res, "ms/tecla")

apps = {}
for v in ("v0.7.2", "correcao"):
    found = sh(f"find /tmp/apps/{v} -name '*.app' -maxdepth 4").split()
    if found: apps[v] = found[0]
for v, app in apps.items():
    for name, n in (("pequena", 2), ("grande", 60)):
        res = []
        for i in range(3):
            sh(f"xcrun simctl uninstall {device} {APP}")
            sh(f"xcrun simctl install {device} '{app}'", check=True)
            base = os.path.join(container(APP), "Documents", "Estudio-demo", "projects", "perf")
            os.makedirs(base)
            open(os.path.join(base, "project.md"), "w").write("---\ntype: project\ntitle: Perf\n---\n\n# Perf\n")
            for k in range(40):
                open(os.path.join(base, f"nota-{k}.md"), "w").write(f"---\ntype: note\ntitle: Nota {k}\n---\n\n# Nota {k}\n\nTexto.\n")
            path = os.path.join(base, name + ".md")
            text = f"---\ntype: note\ntitle: {name}\n---\n\n" + body(n)
            open(path, "w").write(text)
            pid = launch(APP, f"-prefersDemo YES -aelira.onboarded YES -smokeMode YES -smokeDoc projects/perf/{name}.md -smokeCursor FIM")
            typing(f"{v} ios {name} {i}", pid, path, len(text), res, f"{OUT}/ios-{v}-{name}.sample.txt" if i == 2 else None)
        time.sleep(8); pilha(f"{v} {name}", f"{OUT}/ios-{v}-{name}.sample.txt")
        sh(f"xcrun simctl io {device} screenshot {OUT}/ios-{v}-{name}.png")
        med(f"{v} ios {name} digitar (simulador)", res, "ms/tecla")
