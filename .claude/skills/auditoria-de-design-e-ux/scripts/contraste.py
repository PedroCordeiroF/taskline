"""Razão de contraste WCAG. Uso: contraste.py '#frente' '#fundo' ['#frente2' '#fundo2' ...]"""
import sys


def lum(color):
    h = color.lstrip("#")
    if len(h) != 6:
        sys.exit(f"cor inválida: {color} (use #rrggbb, sem transparência)")
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    c = [v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in c]
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]


args = sys.argv[1:]
if not args or len(args) % 2:
    sys.exit(__doc__)
for fg, bg in zip(args[::2], args[1::2]):
    hi, lo = sorted((lum(fg), lum(bg)), reverse=True)
    r = (hi + 0.05) / (lo + 0.05)
    print(f"{fg} em {bg}: {r:.2f}:1  texto {'ok' if r >= 4.5 else 'falha'}, controle {'ok' if r >= 3 else 'falha'}")
