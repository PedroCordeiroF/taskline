"""Conta valores de design escritos à mão. Ordem de grandeza: conferir antes de citar."""
import collections, pathlib, re, sys

NUM = r"(\d+(?:\.\d+)?)"
RULES = {
    "raio": [rf"cornerRadius[:(]\s*{NUM}", rf"border-radius:\s*{NUM}px", rf"borderRadius:\s*['\"]?{NUM}"],
    "espaçamento": [rf"\bspacing:\s*{NUM}", rf"\bgap:\s*{NUM}px"],
    "margem interna": [rf"\.padding\((?:[^()]*?,\s*)?{NUM}\)", rf"\bpadding(?:-\w+)?:\s*{NUM}px"],
    "fonte fixa": [rf"\.system\(size:\s*{NUM}", rf"font-size:\s*{NUM}px"],
    "altura/largura": [rf"\b(?:width|height|minHeight|minWidth):\s*{NUM}"],
    "opacidade": [rf"opacity[(:]\s*(0?\.\d+)"],
}
EXT = {".swift", ".css", ".scss", ".tsx", ".jsx", ".ts", ".vue", ".html"}
SKIP = {"node_modules", ".git", ".build", "dist", "build", "Tests"}

if len(sys.argv) != 2 or not pathlib.Path(sys.argv[1]).is_dir():
    sys.exit("uso: medidas.py <pasta do código>")
root = pathlib.Path(sys.argv[1])
found = {k: collections.Counter() for k in RULES}
files = 0
for f in root.rglob("*"):
    if f.suffix not in EXT or f.is_symlink() or not f.is_file() or SKIP & set(f.relative_to(root).parts):
        continue
    files += 1
    text = f.read_text(errors="ignore")
    for name, patterns in RULES.items():
        for pattern in patterns:
            found[name].update(float(v) for v in re.findall(pattern, text))
print(f"{files} arquivos")
for name, values in found.items():
    print(f"{name}: {len(values)} valores distintos, {sum(values.values())} usos")
    print("  " + ", ".join(f"{v:g}×{n}" for v, n in sorted(values.items())))
