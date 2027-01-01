"""Recorta capturas PNG lado a lado, com legenda.

Uso: recortar.py <plano.json> <saida.png>
plano.json: [{"imagem": "caminho.png", "caixa": [x0, y0, x1, y1], "largura": 340, "legenda": "texto"}]
`caixa` em pixels da imagem original; `largura` é a largura exibida do recorte.
Navegador: variável CHROME, Chrome/Chromium no PATH ou o do Playwright.
"""
import glob, html, json, os, pathlib, shutil, struct, subprocess, sys, tempfile

if len(sys.argv) != 3:
    sys.exit(__doc__)
plan = json.loads(pathlib.Path(sys.argv[1]).read_text())
out = pathlib.Path(sys.argv[2]).resolve()
chrome = os.environ.get("CHROME") or shutil.which("chromium") or shutil.which("google-chrome") or next(iter(glob.glob(
    os.path.expanduser("~/.cache/ms-playwright/chromium_headless_shell-*/*/chrome-headless-shell"))), None)
if not chrome:
    sys.exit("Chrome não encontrado; defina CHROME")
figures, widths, heights = [], [], []
for item in plan:
    path = pathlib.Path(item["imagem"]).resolve()
    head = path.read_bytes()[:24]
    if head[:8] != b"\x89PNG\r\n\x1a\n":
        sys.exit(f"não é PNG: {path}")
    W, H = struct.unpack(">II", head[16:24])
    x0, y0, x1, y1 = item["caixa"]
    if not (0 <= x0 < x1 <= W and 0 <= y0 < y1 <= H):
        sys.exit(f"caixa fora da imagem ({W}x{H}): {path}")
    width = item.get("largura", 340)
    s = width / (x1 - x0)
    height = round((y1 - y0) * s)
    widths.append(width)
    heights.append(height)
    figures.append(
        f'<figure style="width:{width}px"><div style="height:{height}px;border-radius:10px;background:url(\'{html.escape(path.as_uri())}\')'
        f' no-repeat {-x0*s:.0f}px {-y0*s:.0f}px/{W*s:.0f}px {H*s:.0f}px"></div>'
        f'<figcaption>{html.escape(item.get("legenda", ""))}</figcaption></figure>')
with tempfile.TemporaryDirectory() as tmp:
    page = pathlib.Path(tmp) / "f.html"
    page.write_text('<meta charset="utf-8"><style>body{margin:0;padding:16px;background:#fff;font:12px/1.35 sans-serif;'
                    'color:#5d5f68;display:flex;gap:16px;align-items:flex-start}figure{margin:0}figcaption{margin-top:6px}</style>'
                    + "".join(figures))
    size = f"{sum(widths) + 16 * (len(widths) - 1) + 32},{max(heights) + 72}"
    subprocess.run([chrome, "--headless", "--hide-scrollbars", "--allow-file-access-from-files", "--force-device-scale-factor=2",
                    f"--window-size={size}", f"--screenshot={out}", page.as_uri()], check=True, capture_output=True)
print(out)
