"""Gera kuroe.tokens.json (formato DTCG, importável no Penpot) a partir de ThemeData.swift.

Uso: python3 -I docs/design-tokens/gerar.py TasklineKit/Sources/TasklineCore/ThemeData.swift docs/design-tokens
Falha se algum par de cor ficar abaixo do contraste mínimo.
"""
import json, pathlib, re, sys

FIELDS = ("bg side s1 s2 s3 tx tx2 tx3 acc onAcc accText accEdge accSoft line line2 amb1 amb2 "
          "ok warn bad info ai hlA hlAE hlW hlWE hlP hlPE hlN hlNE").split()
PROJECT = {"blue": "#A9CCFF", "lilac": "#C9BBFF", "pink": "#FFB2DF", "mint": "#AEEAC6", "peach": "#FFC4A3",
           "aqua": "#9FE6E6", "coral": "#FFAAA5", "lime": "#D6E89A", "slate": "#D3D6E4"}

src = pathlib.Path(sys.argv[1]).read_text()
out_dir = pathlib.Path(sys.argv[2])
themes = re.findall(r'AeliraTheme\(id: "(\w+)".*?dark: ThemePalette\("([0-9A-F ]+)"\),\s*light: ThemePalette\("([0-9A-F ]+)"\)',
                    src, re.S)
assert len(themes) == len(re.findall(r'AeliraTheme\(id:', src)) and themes, "não li todos os temas"


def rgba(h):
    return [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)] + [int(h[6:8] or "FF", 16) / 255]


def hexa(c):
    s = "#" + "".join(f"{round(v * 255):02X}" for v in c[:3])
    return s if c[3] >= 0.999 else s + f"{round(c[3] * 255):02X}"


def over(top, base):
    return [top[i] * top[3] + base[i] * (1 - top[3]) for i in range(3)] + [1]


def lum(c):
    f = [v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in c[:3]]
    return 0.2126 * f[0] + 0.7152 * f[1] + 0.0722 * f[2]


def ratio(a, b):
    x, y = sorted((lum(a), lum(b)), reverse=True)
    return (x + 0.05) / (y + 0.05)


adjusted = {}


def ensure(color, bases, minimum, name):
    """Aproxima do preto ou do branco até passar sobre todos os fundos (mesma ideia de RGBA.readable)."""
    worst = lambda c: min(ratio(c, b) for b in bases)
    if worst(color) >= minimum:
        return color
    target = 1.0 if min(ratio([1, 1, 1, 1], b) for b in bases) > min(ratio([0, 0, 0, 1], b) for b in bases) else 0.0
    c = list(color)
    for _ in range(80):
        c[:3] = [v + (target - v) * 0.05 for v in c[:3]]
        rounded = rgba(hexa(c)[1:7])
        if worst(rounded) >= minimum:
            adjusted[name] = adjusted.get(name, 0) + 1
            return rounded
    sys.exit(f"sem contraste possível: {name}")


def t(kind, value, desc=None):
    d = {"$type": kind, "$value": value}
    if desc:
        d["$description"] = desc
    return d


def nest(flat):
    root = {}
    for name, token in flat.items():
        node = root
        *path, leaf = name.split(".")
        for part in path:
            node = node.setdefault(part, {})
        node[leaf] = token
    return root


sets = {}
core = {}
for k, v in {"1": 4, "2": 8, "3": 12, "4": 16, "6": 24, "8": 32}.items():
    core[f"space.{k}"] = t("spacing", str(v), "Único espaçamento permitido junto com os outros da escala.")
for k, v, d in [("field", 8, "Campo e linha"), ("card", 12, "Cartão e menu"), ("modal", 24, "Modal e folha"),
                ("capsule", 999, "Botão e chip")]:
    core[f"radius.{k}"] = t("borderRadius", str(v), d)
core["stroke.hairline"] = t("borderWidth", "1", "Fio e borda de controle")
core["stroke.focus"] = t("borderWidth", "2", "Só foco de teclado")
core["stroke.project"] = t("borderWidth", "3", "Barra da cor do projeto ou da tarefa. Nunca 4 ou 6.")
for k, v in {"sm": 12, "md": 16, "lg": 20}.items():
    core[f"icon.{k}"] = t("sizing", str(v))
core["opacity.disabled"] = t("opacity", "0.45", "Estado desligado")
core["opacity.scrim"] = t("opacity", "0.4", "Fundo atrás de modal")
core["motion.duration.fast"] = t("number", "150", "ms. Hover, foco, aparecer")
core["motion.duration.spring"] = t("number", "300", "ms. Resposta da única mola. Respeitar Reduzir Movimento")
core["motion.duration.toast"] = t("number", "8000", "ms. Aviso com Desfazer (hoje 5000)")
core["font.family.ui"] = t("fontFamilies", ["Inter"], "No app é a fonte do sistema (SF). Inter é o substituto no Penpot.")
core["font.family.title"] = t("fontFamilies", ["Source Serif 4"], "No app é a serifa do sistema (New York).")
for k, v in {"regular": "400", "semibold": "600"}.items():
    core[f"font.weight.{k}"] = t("fontWeights", v)
for name, value in PROJECT.items():
    core[f"project.{name}"] = t("color", value, "Cor de projeto. Só em ponto e barra, nunca preenchendo a linha.")
sets["core"] = core

for platform, control, hit, row, margin, sizes in [
        ("mac", (28, 32, 40), 32, 32, 24, (26, 13, 13, 11, 10)),
        ("iphone", (32, 44, 50), 44, 44, 16, (34, 17, 17, 15, 12))]:
    s = {f"size.control.{k}": t("sizing", str(v)) for k, v in zip(("sm", "md", "lg"), control)}
    s["size.hit"] = t("sizing", str(hit), "Área mínima de clique ou toque, mesmo quando o desenho é menor.")
    s["size.row"] = t("sizing", str(row))
    s["layout.screen-margin"] = t("spacing", str(margin), "Toda tela começa aqui.")
    for k, v in zip(("page", "section", "body", "secondary", "caption"), sizes):
        s[f"font.size.{k}"] = t("fontSizes", str(v), "Estilo de texto do sistema; cresce com o Dynamic Type.")
    sets[f"platform/{platform}"] = s

sets["typography"] = {f"type.{name}": t("typography", {
    "fontFamilies": [f"{{font.family.{family}}}"], "fontSizes": f"{{font.size.{name}}}",
    "fontWeights": f"{{font.weight.{weight}}}", "lineHeight": str(line)})
    for name, family, weight, line in [("page", "title", "semibold", 1.2), ("section", "ui", "semibold", 1.3),
                                       ("body", "ui", "regular", 1.4), ("secondary", "ui", "regular", 1.4),
                                       ("caption", "ui", "regular", 1.3)]}

report = []
for theme_id, *modes in themes:
    for mode, text in zip(("dark", "light"), modes):
        p = dict(zip(FIELDS, map(rgba, text.split())))
        assert len(text.split()) == len(FIELDS)
        n = lambda role: role
        surfaces = [p["bg"], p["side"], p["s1"], p["s2"]]
        soft = over(p["accSoft"], p["s1"])
        tx = ensure(p["tx"], surfaces + [p["s3"], soft], 4.5, n("text.primary"))
        tx2 = ensure(p["tx2"], surfaces + [soft], 4.5, n("text.secondary"))
        tx3 = ensure(p["tx3"], surfaces, 4.5, n("text.tertiary"))
        on_acc = ensure(p["onAcc"], [p["acc"]], 4.5, n("accent.on"))
        acc_text = ensure(p["accText"], surfaces + [soft], 4.5, n("accent.text"))
        ui = ensure(p["accEdge"], surfaces, 3.0, n("accent.ui"))
        border = ensure(over(p["line2"], p["s1"]), surfaces + [p["s3"]], 3.0, n("border.control"))
        status = {k: ensure(p[k], surfaces, 4.5, n(f"status.{k}")) for k in ("ok", "warn", "bad", "info", "ai")}
        colors = {
            "color.bg.app": p["bg"], "color.bg.sidebar": p["side"], "color.surface.1": p["s1"],
            "color.surface.2": p["s2"], "color.surface.3": p["s3"],
            "color.text.primary": tx, "color.text.secondary": tx2, "color.text.tertiary": tx3,
            "color.accent.fill": p["acc"], "color.accent.on": on_acc, "color.accent.text": acc_text,
            "color.accent.ui": ui, "color.accent.soft": p["accSoft"],
            "color.border.subtle": p["line"], "color.border.strong": p["line2"], "color.border.control": border,
            **{f"color.status.{k}": v for k, v in status.items()},
            "color.danger.fill": rgba("C0362C"), "color.danger.on": rgba("FFFFFF"),
            "color.highlight.focus": p["hlA"], "color.highlight.attention": p["hlW"],
            "color.highlight.positive": p["hlP"], "color.highlight.note": p["hlN"],
        }
        sets[f"color/{theme_id}-{mode}"] = {k: t("color", hexa(v)) for k, v in colors.items()}
        # conferência com os valores já arredondados
        c = {k: rgba(hexa(v)[1:]) for k, v in colors.items()}
        for fg, bg, minimum in [("text.primary", "surface.3", 4.5), ("text.secondary", "surface.2", 4.5),
                                ("text.tertiary", "surface.2", 4.5), ("accent.on", "accent.fill", 4.5),
                                ("accent.ui", "surface.2", 3), ("border.control", "surface.3", 3),
                                ("status.bad", "surface.1", 4.5), ("danger.on", "danger.fill", 4.5)]:
            r = ratio(c[f"color.{fg}"], c[f"color.{bg}"])
            assert r >= minimum, (theme_id, mode, fg, bg, round(r, 2))
            report.append(r)

ref = lambda name: "{" + name + "}"
component = {}
for name, kind, target, desc in [
    ("button.primary.bg", "color", "color.accent.fill", "Uma ação principal por tela"),
    ("button.primary.text", "color", "color.accent.on", None),
    ("button.secondary.bg", "color", "color.surface.2", None),
    ("button.secondary.text", "color", "color.text.primary", None),
    ("button.secondary.border", "color", "color.border.control", None),
    ("button.ghost.text", "color", "color.text.secondary", "Fundo só no hover"),
    ("button.danger.text", "color", "color.status.bad", "Sem fundo. Sólido só na confirmação (danger.fill)"),
    ("button.radius", "borderRadius", "radius.capsule", None),
    ("button.height", "sizing", "size.control.md", None),
    ("button.padding-x", "spacing", "space.4", None),
    ("field.bg", "color", "color.surface.2", "Campo sempre com rótulo visível"),
    ("field.border", "color", "color.border.control", None),
    ("field.text", "color", "color.text.primary", None),
    ("field.placeholder", "color", "color.text.tertiary", "Placeholder não substitui rótulo"),
    ("field.label", "color", "color.text.secondary", None),
    ("field.error", "color", "color.status.bad", "Com texto, nunca só a cor"),
    ("field.radius", "borderRadius", "radius.field", None),
    ("field.height", "sizing", "size.control.md", None),
    ("field.padding-x", "spacing", "space.3", None),
    ("state.hover.bg", "color", "color.surface.3", None),
    ("state.selected.bg", "color", "color.accent.soft", "Um desenho só para selecionado"),
    ("state.selected.text", "color", "color.text.primary", None),
    ("state.focus.ring", "color", "color.accent.ui", "Contorno é só foco de teclado"),
    ("switch.on", "color", "color.accent.ui", "Liga e desliga é sempre interruptor"),
    ("switch.off", "color", "color.border.control", None),
    ("card.bg", "color", "color.surface.1", "Sem cartão dentro de cartão"),
    ("card.border", "color", "color.border.subtle", None),
    ("card.radius", "borderRadius", "radius.card", None),
    ("card.padding", "spacing", "space.4", None),
    ("modal.bg", "color", "color.surface.1", "Cabeçalho neutro"),
    ("modal.radius", "borderRadius", "radius.modal", None),
    ("modal.padding", "spacing", "space.6", None),
    ("row.height", "sizing", "size.row", None),
    ("row.divider", "color", "color.border.subtle", None),
    ("row.project-bar", "borderWidth", "stroke.project", "Cor própria só na barra e no ponto"),
    ("toast.bg", "color", "color.surface.3", "Diz o nome do item e oferece Desfazer"),
    ("toast.radius", "borderRadius", "radius.card", None),
]:
    component[name] = t(kind, ref(target), desc)
sets["component"] = component

order = list(sets)
themes_meta = []


def theme(group, name, set_name):
    themes_meta.append({"id": f"{group}-{name}", "name": name, "group": group, "description": "", "isSource": False,
                        "selectedTokenSets": {set_name: "enabled"}})


for platform in ("mac", "iphone"):
    theme("plataforma", platform, f"platform/{platform}")
for theme_id, *_ in themes:
    for mode in ("dark", "light"):
        theme("cor", f"{theme_id}-{mode}", f"color/{theme_id}-{mode}")

doc = {name: nest(tokens) for name, tokens in sets.items()}
doc["$themes"] = themes_meta
doc["$metadata"] = {"tokenSetOrder": order, "activeThemes": ["plataforma/mac", "cor/blue-dark"],
                    "activeSets": ["core", "platform/mac", "color/blue-dark", "typography", "component"]}
(out_dir / "kuroe.tokens.json").write_text(json.dumps(doc, ensure_ascii=False, indent=1) + "\n")

# toda referência precisa existir
names = {k for s in sets.values() for k in s}
for s in sets.values():
    for token in s.values():
        for m in re.findall(r"\{([a-z0-9.\-]+)\}", json.dumps(token["$value"])):
            assert m in names, m
print(f"{len(themes)} temas, {len(order)} conjuntos, {sum(map(len, sets.values()))} tokens, {len(report)} pares conferidos")
print("ajustes de contraste (nº de tema/modo em que a cor difere do código):", dict(sorted(adjusted.items())))
