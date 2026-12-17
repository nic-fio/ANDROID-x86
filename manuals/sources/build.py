"""Generator of AOSP Live's manuals, in the common style of the manuals of nic-fio's projects
(AMS, EFI_PARTITION_MANAGER, HOSTER, MTERM, NESH, PHONESTRA, SCRAPER, REMOTIX): build.py taken from
REMOTIX (debian13) on 17 Dec 2026, adapted to this repository.

It produces self-contained HTML files (no external files), in English:
  manuals/Technical Manual — AOSP Live.html   from the chapters in technical/chNN_*.py
  manuals/User Manual — AOSP Live.html        from the chapters in user/chNN_*.py
A chapter directory that is still empty is skipped: what exists is built.

Each chapter exposes CHAPTER = (title, [(section_title, html), ...]).
The placeholders «FIG» and «TAB» in the captions become «Figure N.M» and
«Table N.M», numbered per chapter; rif("Title of a section or of a chapter") becomes the
link to it. The style is style.css and the script (search in the sidebar, Copy button on
command blocks) is manual.js: they are the common canon, identical byte for byte in all the
manuals, and are not modified here; this project's only additions live in EXTRA_CSS, below.
The file map and the numbers table are counted from the sources at every generation.

    python3 manuals/sources/build.py [tecnico|utente]          regenerates the manuals (default: both)
    python3 manuals/sources/build.py --check [tecnico|utente]  checks that they are aligned with the repository

Optional libraries: pygments (python3-pygments, colours in code blocks; without it code is plain)
and Pillow (python3-pil, only for a logo in design/logo/logo.png, which does not exist yet).
"""
import html
import importlib.util
import math
import pathlib
import re
import subprocess
import sys
import tempfile

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
DATE = "December 2026"
PRODUCT = "AOSP Live"
# The release: the default of script/prepara-tablet.sh (VERSIONE=${CHUWI_VERSIONE:-1.0}).
VERSION = re.search(r"CHUWI_VERSIONE:-([0-9.]+)", (ROOT / "script" / "prepara-tablet.sh").read_text()).group(1)

MANUALS = {
    "tecnico": dict(dir="technical", file="Technical Manual — AOSP Live.html",
                    title="Technical Manual — AOSP Live", h1="Technical Manual — AOSP Live"),
    "utente": dict(dir="user", file="User Manual — AOSP Live.html",
                  title="User Manual — AOSP Live", h1="User Manual — AOSP Live"),
}

# After the canon (style.css), only the rules for elements that exist only in this project's manuals
EXTRA_CSS = """
/* AOSP Live only (same as REMOTIX): terminals (title, prompt, program lines, errors), commands inside procedures,
   folder tree, status pills, glossary, group rows in tables */
.steps .code-w{margin:10px 0 4px}
.code .pr{color:#93c5fd} .code .cmd{color:#fff;font-weight:700} .code .am{color:#fdba74;font-weight:600}
.code .er{color:#fca5a5} .code .dim{color:#94a3b8}
.code-t{display:block;font-family:Outfit,Segoe UI,Arial,sans-serif;font-size:11px;font-weight:700;letter-spacing:.12em;text-transform:uppercase;color:#64748b;margin:16px 0 -8px}
.tree{background:transparent;border:0;padding:4px 8px;font-family:ui-monospace,Menlo,Consolas,monospace;font-size:13px;line-height:1.6;color:#0f172a;overflow-x:auto;margin:0;text-align:left}
.tree .d{color:#0050C0;font-weight:700} .tree .m{color:#64748b}
.pill{display:inline-block;font-size:12px;font-weight:700;border-radius:999px;padding:.1em .65em;white-space:nowrap}
.p-ok{background:#dcfce7;color:#166534} .p-wait{background:#dbeafe;color:#1e40af} .p-snooze{background:#fef3c7;color:#92400e}
.p-off{background:#e2e8f0;color:#475569} .p-info{background:#f1f5f9;color:#334155;border:1px solid #cbd5e1}
.gloss{margin:12px 0} .gloss dt{font-weight:700;color:#003a90;font-size:15px;margin-top:12px} .gloss dd{margin:2px 0 0;color:#334155;font-size:14px}
.tbl-group td{background:#eef2f7 !important;font-weight:700;color:#003a90}
"""

# ── Testo ───────────────────────────────────────────────────────────────
def esc(t):
    return html.escape(t, quote=False)


def c(t):
    return f"<code>{esc(t)}</code>"


def sysf(t):
    """A file or unit of the machine, not of the repository (org.gnome.Shell@wayland.service, lxqt.conf):
    shown as code, but the check does not look for it in git."""
    return f'<code class="sys">{esc(t)}</code>'


def ui(label):
    """Exact label of a window or a button. Long labels (whole messages) wrap,
    so as not to overflow the tables."""
    stile = ' style="white-space:normal"' if len(label) > 40 else ""
    return f'<span class="ui"{stile}>{esc(label)}</span>'


def key(*keys):
    return "+".join(f"<kbd>{esc(k)}</kbd>" for k in keys)


def pill(text, kind):
    return f'<span class="pill p-{kind}">{esc(text)}</span>'


def p(t, lead=False):
    return f'<p class="lead">{t}</p>' if lead else f"<p>{t}</p>"


def h4(t):
    return f"<h4>{t}</h4>"


def ul(items):
    return '<ul class="ul">' + "".join(f"<li>{i}</li>" for i in items) + "</ul>"


def ol(items):
    return '<ol class="ol">' + "".join(f"<li>{i}</li>" for i in items) + "</ol>"


def steps(items):
    return '<ol class="steps">' + "".join(f"<li>{i}</li>" for i in items) + "</ol>"


def note(t, title="Note."):
    return f'<div class="callout c-info"><div class="callout-i">i</div><div><b>{title}</b> {t}</div></div>'


def warn(t, title="Warning."):
    return f'<div class="callout c-warn"><div class="callout-i">!</div><div><b>{title}</b> {t}</div></div>'


def tip(t, title="Tip."):
    return f'<div class="callout c-ok"><div class="callout-i">+</div><div><b>{title}</b> {t}</div></div>'


def rif(titolo):
    """Link to a section of the manual, by title; number() resolves it."""
    return f"«RIF:{titolo}»"


def table(head, rows, cap, tid=None):
    """rows: lists of cells; a single string acts as a group row across the full width."""
    th = "".join(f"<th>{h}</th>" for h in head)
    tr = []
    for r in rows:
        if isinstance(r, str):
            tr.append(f'<tr class="tbl-group"><td colspan="{len(head)}">{r}</td></tr>')
        else:
            tr.append("<tr>" + "".join(f"<td>{x}</td>" for x in r) + "</tr>")
    idattr = f' id="{tid}"' if tid else ""
    return (f'<figure class="tbl-wrap"><table class="tbl"{idattr}><thead><tr>{th}</tr></thead>'
            f'<tbody>{"".join(tr)}</tbody></table><figcaption class="cap">{cap}</figcaption></figure>')


def dl(pairs, cls="deflist"):
    return f'<dl class="{cls}">' + "".join(f"<dt>{a}</dt><dd>{b}</dd>" for a, b in pairs) + "</dl>"


def code(text, lang="bash", title=""):
    try:
        from pygments import lex
        from pygments.lexers import (BashLexer, CppLexer, JavaLexer, KotlinLexer, PythonLexer, TextLexer)
        from pygments.token import Comment, Keyword, String
    except ImportError:
        lex = None
    head = f'<span class="code-t">{esc(title)}</span>' if title else ""
    if lex is None:
        return head + '<pre class="code"><code>' + html.escape(text.strip("\n"), quote=True) + "</code></pre>"
    lx = {"bash": BashLexer, "c": CppLexer, "cpp": CppLexer, "java": JavaLexer, "kotlin": KotlinLexer,
          "python": PythonLexer, "text": TextLexer}[lang]()
    out = []
    for tok, val in lex(text.strip("\n"), lx):
        e = html.escape(val, quote=True)
        cls = "cm" if tok in Comment else "st" if tok in String else "k" if tok in Keyword else None
        if cls and val.strip():
            e = "\n".join(f'<span class="{cls}">{x}</span>' if x else x for x in e.split("\n"))
        out.append(e)
    return head + '<pre class="code"><code>' + "".join(out).rstrip("\n") + "</code></pre>"


PROMPT = re.compile(r"^([$#](?: |$))(.*)$")


def term(text, title=""):
    """A terminal session: prompts and commands, program lines, errors, comments."""
    lines = []
    for line in text.strip("\n").split("\n"):
        m = PROMPT.match(line)
        if m:
            cmd, _, comment = m.group(2).partition("   #")
            lines.append(f'<span class="pr">{esc(m.group(1))}</span><span class="cmd">{esc(cmd)}</span>'
                         + (f'<span class="dim">   #{esc(comment)}</span>' if comment else ""))
        elif line.startswith("error") or line.startswith("Error"):
            lines.append(f'<span class="er">{esc(line)}</span>')
        elif line.startswith("["):
            lines.append(f'<span class="am">{esc(line)}</span>')
        else:
            lines.append(esc(line))
    head = f'<span class="code-t">{esc(title)}</span>' if title else ""
    return head + '<pre class="code"><code>' + "\n".join(lines) + "</code></pre>"


def tree(lines, cap):
    """Folder tree: lines 'path  # comment'."""
    out = []
    for line in lines:
        path, _, comment = line.partition("  #")
        m = re.match(r"^([\s│├└─]*)(.*)$", path)
        pre, name = m.group(1), m.group(2)
        cls = "d" if name.rstrip().endswith("/") else ""
        out.append(esc(pre) + (f'<span class="{cls}">{esc(name)}</span>' if cls else esc(name))
                   + (f'<span class="m">  #{esc(comment)}</span>' if comment else ""))
    return f'<figure class="fig"><pre class="tree">' + "\n".join(out) + f'</pre><figcaption class="cap">{cap}</figcaption></figure>'


# ── SVG figures in the style of IR_Service ─────────────────────────────
COL = {"dark": "#475569", "blue": "#0050C0", "light": "#3b82f6", "navy": "#003a90", "soft": "#eef2f7",
       "green": "#16a34a", "amber": "#d97706", "grey": "#94a3b8", "white": "#ffffff"}
FONT = 'font-family="Outfit,Segoe UI,Arial,sans-serif"'


def box(x, y, w, h, title, sub="", color="blue", size=13):
    fill = COL[color]
    light = color in ("soft", "white")
    fg = "#334155" if light else "#fff"
    stroke = ' stroke="#cbd5e1"' if light else ""
    cy = y + h / 2
    s = f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="9" fill="{fill}"{stroke}/>'
    if sub:
        s += (f'<text x="{x + w / 2}" y="{cy - 7}" text-anchor="middle" dominant-baseline="middle" '
              f'font-size="{size}" font-weight="700" fill="{fg}">{esc(title)}</text>'
              f'<text x="{x + w / 2}" y="{cy + 12}" text-anchor="middle" font-size="10.5" fill="{fg}" opacity="0.88">{esc(sub)}</text>')
    else:
        s += (f'<text x="{x + w / 2}" y="{cy}" text-anchor="middle" dominant-baseline="middle" '
              f'font-size="{size}" font-weight="700" fill="{fg}">{esc(title)}</text>')
    return s


def diamond(cx, cy, w, h, text, color="amber"):
    pts = f"{cx},{cy - h / 2} {cx + w / 2},{cy} {cx},{cy + h / 2} {cx - w / 2},{cy}"
    return (f'<polygon points="{pts}" fill="{COL[color]}"/>'
            f'<text x="{cx}" y="{cy}" text-anchor="middle" dominant-baseline="middle" font-size="12.5" '
            f'font-weight="700" fill="#fff">{esc(text)}</text>')


def _head(x2, y2, ang, color):
    a1 = (x2 - 8 * math.cos(ang) + 5 * math.sin(ang), y2 - 8 * math.sin(ang) - 5 * math.cos(ang))
    a2 = (x2 - 8 * math.cos(ang) - 5 * math.sin(ang), y2 - 8 * math.sin(ang) + 5 * math.cos(ang))
    return f'<path d="M{a1[0]:.1f} {a1[1]:.1f} L{x2} {y2} L{a2[0]:.1f} {a2[1]:.1f} Z" fill="{color}"/>'


def arrow(x1, y1, x2, y2, color="#0050C0", dash=False, label="", lx=None, ly=None):
    ang = math.atan2(y2 - y1, x2 - x1)
    d = ' stroke-dasharray="5 4"' if dash else ""
    s = (f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="{color}" stroke-width="2.2"{d}/>'
         + _head(x2, y2, ang, color))
    if label:
        s += text((x1 + x2) / 2 if lx is None else lx, (y1 + y2) / 2 - 7 if ly is None else ly, label, 11, "#334155")
    return s


def path(points, color="#0050C0", dash=False, label="", lx=0, ly=0):
    """Polyline with a final arrow: points = [(x, y), ...]."""
    d = " ".join(("M" if i == 0 else "L") + f"{x} {y}" for i, (x, y) in enumerate(points))
    dd = ' stroke-dasharray="5 4"' if dash else ""
    (xa, ya), (xb, yb) = points[-2], points[-1]
    s = (f'<path d="{d}" fill="none" stroke="{color}" stroke-width="2.2"{dd}/>'
         + _head(xb, yb, math.atan2(yb - ya, xb - xa), color))
    if label:
        s += text(lx, ly, label, 11, "#334155")
    return s


def text(x, y, t, size=12, color="#334155", weight="400", anchor="middle", halo=True):
    """Label; the light outline sets it apart from the lines it crosses."""
    h = ' stroke="#f8fafc" stroke-width="4" stroke-linejoin="round" paint-order="stroke"' if halo else ""
    return (f'<text x="{x}" y="{y}" text-anchor="{anchor}" font-size="{size}" font-weight="{weight}" '
            f'fill="{color}"{h}>{esc(t)}</text>')


def zone(x, y, w, h, title, color="#e8eef7"):
    return (f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="12" fill="{color}" stroke="#d5deea"/>'
            + text(x + 14, y + 20, title, 11.5, "#003a90", "700", "start", False))


def fig(body, width, height, cap, title=""):
    """SVG figure; as in IR's manuals, the caption is inside the drawing, at the bottom."""
    t = text(20, 28, title, 12, "#003a90", "700", "start") if title else ""
    didascalia = html.unescape(re.sub(r"<[^>]+>", "", cap))
    height += 30
    c = text(width / 2, height - 16, didascalia, 12, "#475569", "400", "middle", False)
    return (f'<figure class="fig"><svg viewBox="0 0 {width} {height}" xmlns="http://www.w3.org/2000/svg" {FONT} '
            f'role="img"><rect width="{width}" height="{height}" fill="#f8fafc" rx="12"/>{t}{body}{c}</svg></figure>')


def flow(nodes, cap, title="", width=900):
    """Horizontal flow: nodes = [(title, subtitle, colour)]."""
    n = len(nodes)
    gap = 36
    w = (width - 40 - gap * (n - 1)) / n
    top = 50 if title else 26
    h = 64
    s = []
    for i, (t, sub, col) in enumerate(nodes):
        x = 20 + i * (w + gap)
        s.append(box(x, top, w, h, t, sub, col))
        if i < n - 1:
            s.append(arrow(x + w + 2, top + h / 2, x + w + gap - 2, top + h / 2))
    return fig("".join(s), width, top + h + 26, cap, title)


def seq(actors, events, cap, title="", width=900):
    """Sequence diagram.
    actors = [(name, subtitle, colour)];
    events = (from, to, text[, dashed]) for a message, ("note", i, text) for a note,
             ("sep", text) for a separator with text."""
    n = len(actors)
    top = 50 if title else 22
    colw = (width - 40) / n
    xs = [20 + colw * i + colw / 2 for i in range(n)]
    bw, bh = min(colw - 24, 190), 50
    y = top + bh + 34
    body = []
    for ev in events:
        if ev[0] == "note":
            _, i, t = ev
            tw = max(len(t) * 6.6 + 24, 90)
            body.append(f'<rect x="{xs[i] - tw / 2}" y="{y - 15}" width="{tw}" height="26" rx="6" fill="#fff7ed" stroke="#fdba74"/>')
            body.append(text(xs[i], y + 3, t, 11, "#9a3412", "600", "middle", False))
            y += 40
        elif ev[0] == "sep":
            body.append(f'<line x1="24" y1="{y - 4}" x2="{width - 24}" y2="{y - 4}" stroke="#cbd5e1" stroke-dasharray="2 4"/>')
            tw = len(ev[1]) * 6.4 + 22
            body.append(f'<rect x="{width / 2 - tw / 2}" y="{y - 15}" width="{tw}" height="22" rx="11" fill="#f8fafc" stroke="#cbd5e1"/>')
            body.append(text(width / 2, y + 0, ev[1], 11, "#475569", "600", "middle", False))
            y += 36
        else:
            a, b, t = ev[0], ev[1], ev[2]
            dash = len(ev) > 3 and ev[3]
            color = "#475569" if dash else "#0050C0"
            if a == b:
                x = xs[a]
                body.append(f'<path d="M{x} {y - 8} h34 v18 h-30" fill="none" stroke="{color}" stroke-width="2"/>'
                            + _head(x + 2, y + 10, math.pi, color))
                body.append(text(x + 42, y + 5, t, 11, "#334155", "400", "start"))
                y += 42
            else:
                x1, x2 = xs[a], xs[b]
                off = 5 if x2 > x1 else -5
                body.append(arrow(x1 + off, y, x2 - off, y, color, dash))
                body.append(text((x1 + x2) / 2, y - 8, t, 11, "#334155"))
                y += 42
    height = y + 10
    head = []
    for i, (name, sub, color) in enumerate(actors):
        head.append(f'<line x1="{xs[i]}" y1="{top + bh}" x2="{xs[i]}" y2="{height - 14}" stroke="#94a3b8" stroke-width="1.5" stroke-dasharray="4 4"/>')
        head.append(box(xs[i] - bw / 2, top, bw, bh, name, sub, color))
    return fig("".join(head + body), width, height, cap, title)




# ── Sources: file map and numbers ────────────────────────────────────────
def git_files():
    return subprocess.run(["git", "-C", str(ROOT), "ls-files"], capture_output=True, text=True,
                          check=True).stdout.splitlines()


BINARY = (".png", ".jpg", ".jpeg", ".webp", ".ogg", ".wav", ".mp4", ".bin", ".ttf", ".otf", ".apk", ".jar",
          ".gz", ".xz", ".zip", ".img", ".ico")


def sorgenti():
    """The files the manual describes, with their line counts: every file tracked by git (no binary files),
    plus the manuals' own sources not yet committed. The generated HTML manuals are left out."""
    tenuti = [f for f in git_files() if not f.lower().endswith(BINARY) and not f.startswith("manuals/")
              and "/__pycache__/" not in f]
    tenuti += [q.relative_to(ROOT).as_posix() for q in HERE.rglob("*") if q.is_file()
               and q.suffix in (".py", ".css", ".js") and "__pycache__" not in q.parts]
    return {f: (ROOT / f).read_bytes().count(b"\n") for f in dict.fromkeys(tenuti) if (ROOT / f).is_file()}


def righe(n):
    return f"{n:,}"


def file_map(groups, cap):
    """File map: groups = [(group, [(path, role)])]. A path ending in «/» stands for every file under that
    folder that is not cited on its own row. Fails if a source is not covered by the map or if the map
    cites a file or folder that no longer exists."""
    tutti = sorgenti()
    citati = [f for _, rows in groups for f, _ in rows]
    singoli = {f for f in citati if not f.endswith("/")}
    cartelle = [f for f in citati if f.endswith("/")]
    coperti = {}
    for f in tutti:
        if f in singoli:
            continue
        sopra = [d for d in cartelle if f.startswith(d)]
        if sopra:
            coperti.setdefault(max(sopra, key=len), []).append(f)
    mancano = sorted(f for f in tutti if f not in singoli and not any(f.startswith(d) for d in cartelle))
    in_excess = sorted([f for f in singoli if f not in tutti] + [d for d in cartelle if d not in coperti])
    if mancano or in_excess:
        raise SystemExit("the manual's file map needs updating (technical/ch*_map.py):"
                         + "".join(f"\n  missing {f}" for f in mancano)
                         + "".join(f"\n  no longer exists {f}" for f in in_excess))
    out = []
    for gruppo, rows in groups:
        out.append(gruppo)
        for f, role in rows:
            if f.endswith("/"):
                n = coperti[f]
                out.append([c(f) + f" <span class=\"m\">({len(n)} files)</span>", righe(sum(tutti[x] for x in n)), role])
            else:
                out.append([c(f), righe(tutti[f]), role])
    return table(["File", "Lines", "Role"], out, cap, "file-map")


def numeri(parti, cap):
    """Table «the project in numbers»: parti = [(name, where, contents, rule)];
    each file goes into the first part whose rule accepts it."""
    conti = [0] * len(parti)
    for f, n in sorgenti().items():
        for i, (_, _, _, regola) in enumerate(parti):
            if regola(f):
                conti[i] += n
                break
    rows = [[nome, dove, righe(conti[i]), cont] for i, (nome, dove, cont, _) in enumerate(parti)]
    rows.append(["<b>Total</b>", "", f"<b>{righe(sum(conti))}</b>", ""])
    return table(["Part", "Where", "Lines", "Contents"], rows, cap)


def conta(estensione):
    """Lines of all the files of one type."""
    return sum(n for f, n in sorgenti().items() if f.endswith(estensione))


# ── Cover ──────────────────────────────────────────────────────────────
def logo():
    """The project's logo (design/logo/logo.png, if present), embedded in the page: without the white
    margins, 700 px wide and in 256 colours, so it stays sharp and the file stays light."""
    src = ROOT / "design" / "logo" / "logo.png"
    if not src.exists():
        return ""  # no logo yet: the cover shows the title only
    import base64
    import io
    from PIL import Image, ImageChops
    im = Image.open(src).convert("RGB")
    fondo = Image.new("RGB", im.size, im.getpixel((0, 0)))
    im = im.crop(ImageChops.difference(im, fondo).point(lambda v: 255 if v > 12 else 0).getbbox())
    largo = 700
    im = im.resize((largo, round(im.height * largo / im.width)), Image.LANCZOS)
    im = im.quantize(256, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE)
    buf = io.BytesIO()
    im.save(buf, "PNG", optimize=True)
    dati = base64.b64encode(buf.getvalue()).decode()
    return f'<div class="cover-logo"><img src="data:image/png;base64,{dati}" alt="{PRODUCT}"></div>'


SEARCH = ('<div class="srch" id="srch" hidden><label class="toc-head" for="srch-q">Search</label><input type="search" '
          'id="srch-q" class="srch-q" placeholder="A word, an option…  ( / )" autocomplete="off" spellcheck="false">'
          '<div class="srch-info" id="srch-info" aria-live="polite"></div><ol class="srch-res" id="srch-res"></ol></div>')


# ── Assembly ─────────────────────────────────────────────────────────────
def load_chapters(kind):
    chapters = []
    sys.path.insert(0, str(HERE))
    for f in sorted((HERE / MANUALS[kind]["dir"]).glob("ch[0-9][0-9]_*.py")):
        spec = importlib.util.spec_from_file_location(f"{kind}_{f.stem}", f)
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        chapters.append(mod.CHAPTER)
    return chapters


def number(doc, sezioni):
    out, counters, cur = [], {}, 0
    for part in re.split(r'(<section class="chapter" id="ch\d+">)', doc):
        m = re.match(r'<section class="chapter" id="ch(\d+)">', part)
        if m:
            cur = int(m.group(1))
            counters = {"FIG": 0, "TAB": 0}
            out.append(part)
            continue

        def num(mm):
            k = mm.group(1)
            counters[k] += 1
            return f'{"Figure" if k == "FIG" else "Table"} {cur}.{counters[k]}'
        out.append(re.sub(r"«(FIG|TAB)»", num, part) if counters else part)

    def collega(mm):
        titolo = mm.group(1)
        if titolo not in sezioni:
            raise SystemExit(f"rif(«{titolo}»): no section has this title")
        sid, numero = sezioni[titolo]
        return f'<a href="#{sid}">{numero} “{esc(titolo)}”</a>'
    return re.sub(r"«RIF:([^»]+)»", collega, "".join(out))


def build(kind, outdir=ROOT / "manuals"):
    meta = MANUALS[kind]
    css = (HERE / "style.css").read_text() + EXTRA_CSS
    js = (HERE / "manual.js").read_text()
    toc, body, sezioni = [], [], {}
    for ci, (ctitle, sections) in enumerate(load_chapters(kind), 1):
        toc.append(f'<li class="toc-ch"><a href="#ch{ci}"><span class="toc-n">{ci}</span><span class="toc-t">{esc(ctitle)}</span></a></li>')
        body.append(f'<section class="chapter" id="ch{ci}"><div class="ch-head"><span class="ch-kick">Chapter {ci}</span>'
                    f'<h2 class="h-ch">{esc(ctitle)}</h2></div>')
        sezioni[ctitle] = (f"ch{ci}", f"ch. {ci}")
        for si, (stitle, shtml) in enumerate(sections, 1):
            sid = f"ch{ci}s{si}"
            if stitle in sezioni:
                raise SystemExit(f"two sections are called «{stitle}»: rif() would not know which one to pick")
            sezioni[stitle] = (sid, f"{ci}.{si}")
            toc.append(f'<li class="toc-se"><a href="#{sid}"><span class="toc-n">{ci}.{si}</span><span class="toc-t">{esc(stitle)}</span></a></li>')
            body.append(f'<section class="sec" id="{sid}"><h3 class="h-sec">{ci}.{si} · {esc(stitle)}</h3>{shtml}</section>')
        body.append("</section>")
    doc = number("".join(body), sezioni)
    page = f"""<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>{meta["title"]}</title>
<style>{css}</style></head>
<body>
<div class="doc">
  <section class="cover cover-w">
    {logo()}
    <h1 class="cover-title">{meta["h1"]}</h1>
    <div class="cover-meta">
      <div><span>Version</span><b>{VERSION}</b></div>
      <div><span>Android</span><b>17 (AOSP)</b></div>
      <div><span>Date</span><b>{DATE}</b></div>
    </div>
  </section>
  <div class="with-side">
    <aside class="side"><div class="side-inner">{SEARCH}<h2 class="toc-head">Contents</h2><ul class="toc-list" id="toc">{"".join(toc)}</ul></div></aside>
    <main class="main">{doc}</main>
  </div>
  <footer class="doc-foot">{PRODUCT} · {meta["h1"]} · Version {VERSION} · {DATE} · © 2026 Nicola Fiorillo</footer>
</div>
<script>window.MANUAL_CODE_TERMS=[];</script>
<script>
{js}</script>
</body></html>
"""
    outfile = pathlib.Path(outdir) / meta["file"]
    outfile.write_text(page, encoding="utf-8")
    return outfile, len(page)


# ── Checks: the manual aligned with the repository ──────────────────────
# Words that do not appear in an English text: two different ones in the same sentence
# flag it as Italian. Only code, keys and <pre> blocks are left out (real names
# from the sources, which are in Italian). The manuals are entirely in English.
ITALIAN_WORDS = re.compile(
    r"\b(il|lo|gli|della|delle|degli|dello|nella|nelle|negli|sono|questo|questa|quando|perché|anche|però|oppure|"
    r"finché|ancora|sempre|niente|nessun|nessuna|dopo|ogni|tutti|tutte|viene|serve|deve|può|hanno|col|coi|dal|dai|"
    r"sul|sui|alla|alle|allo|che|non|una|del|con|si|è)\b", re.I)

ITALIAN_CHART_WORDS = re.compile(
    r"\b(il|lo|gli|della|delle|dello|nella|sono|questo|quando|perché|anche|ogni|che|una|è|di|chiavetta|avvio|"
    r"scheda|disco|prova|prove|compilazione|sorgenti|immagine|sistema|errore|riga|menu|scatola|nera|cartella)\b", re.I)


def italian_sentences(pagina):
    """The sentences of a manual's running text that still look Italian."""
    t = re.sub(r'<style.*?</style>|<script.*?</script>|<pre.*?</pre>|<code[^>]*>.*?</code>|<kbd>.*?</kbd>', " ",
               pagina, flags=re.S)
    frasi = [f.strip() for f in re.split(r"(?<=[.;:!?])\s+|\n", html.unescape(re.sub(r"<[^>]+>", "\n", t)))
             if len({w.lower() for w in ITALIAN_WORDS.findall(f)}) >= 2]
    for svg in re.findall(r"<svg.*?</svg>", t, flags=re.S):
        for x in re.findall(r"<text[^>]*>(.*?)</text>", svg, flags=re.S):
            x = html.unescape(x)
            # Options, paths and code names (--consegna, compila.sh, CHUWI_CONSEGNA) are real names, not Italian.
            parole = re.sub(r"(?<!\w)(--?[\w-]+|[\w./-]*[_/.][\w./-]*)", " ", x)
            if ITALIAN_CHART_WORDS.search(parole):
                frasi.append("diagram: " + x)
    return frasi


def repo_text():
    """The text of every tracked text file, to look up names cited in the manual."""
    out = []
    for f in sorgenti():
        if not f.startswith("manuals/"):
            out.append((ROOT / f).read_text(errors="replace"))
    return "\n".join(out)


# Extensions of the file names the check looks up in the repository when they are cited in <code>.
CITED_EXT = r"c|h|cc|cpp|sh|py|java|kt|mk|bp|rc|te|xml|md|conf|json|js|html|textproto|patch|aidl|config"


def controlla(kinds=tuple(MANUALS)):
    errori, pagine = [], []
    with tempfile.TemporaryDirectory() as tmp:
        for kind in kinds:
            meta = MANUALS[kind]
            if not load_chapters(kind):
                continue  # nothing written yet for this manual
            fresco, _ = build(kind, tmp)
            pagina = fresco.read_text()
            if "<style>" + (HERE / "style.css").read_text() not in pagina:
                errori.append(f"{meta['file']}: the style does not start with the common canon (style.css)")
            if (HERE / "manual.js").read_text() not in pagina:
                errori.append(f"{meta['file']}: the common script is missing (manual.js)")
            pagine.append(re.sub(r"<script.*?</script>", "", pagina, flags=re.S))
            pubblicato = ROOT / "manuals" / meta["file"]
            if not pubblicato.exists() or pubblicato.read_text() != pagina:
                errori.append(f"«manuals/{meta['file']}» does not match the sources: python3 manuals/sources/build.py")
            for frase in italian_sentences(pagina):
                errori.append(f"{meta['file']}: text still in Italian: {frase[:120]}")
            ids = set(re.findall(r'\bid="([^"]+)"', pagina))
            for a in sorted(set(re.findall(r'href="#([^"]+)"', pagina)) - ids):
                errori.append(f"{meta['file']}: internal link #{a} without a target")
    pagina = "\n".join(pagine)
    # Only plain <code>: <code class="sys"> (sysf) marks files of the running system or of AOSP, not of this repository.
    codici = [html.unescape(re.sub(r"<[^>]+>", "", x)) for x in re.findall(r"<code>(.*?)</code>", pagina, re.S)]

    # Cited files: they must exist in the repository (the name is compared, and the path if written in full).
    tenuti = set(sorgenti()) | set(git_files())
    nomi = {f.rsplit("/", 1)[-1] for f in tenuti}
    for x in codici:
        for f in re.findall(r"(?<![\w/.-])((?:[\w.]+[\w.-]*/)*[\w][\w.-]*\.(?:" + CITED_EXT + r"))\b", x):
            if f.startswith(("/", "~")):
                continue
            if "/" in f:
                if f not in tenuti and not any(t.endswith("/" + f) for t in tenuti):
                    errori.append(f"cited file that does not exist: {f}")
            elif f not in nomi:
                errori.append(f"cited file that does not exist: {f}")

    # Folders cited as «dir/»: they must exist in the repository.
    cartelle = {"/".join(f.split("/")[:i]) + "/" for f in tenuti for i in range(1, f.count("/") + 1)}
    for x in codici:
        x = x.strip()
        if re.fullmatch(r"[\w.-]+(/[\w.-]+)*/", x) and x not in cartelle and not any(d.endswith("/" + x) for d in cartelle):
            errori.append(f"cited folder that does not exist: {x}")

    # Build variables (CHUWI_*), kernel command-line options (chuwi.*), properties (ro.boot.chuwi_*) and
    # problem codes (GRA-07): every one cited must appear somewhere in the repository.
    testo = repo_text()
    for patt in (r"\bCHUWI_[A-Z0-9_]+\b", r"\bchuwi\.[a-z0-9_]+\b", r"\bro\.[a-z0-9_.]*chuwi[a-z0-9_.]*\b",
                 r"\b[A-Z]{3}-\d{2}\b"):
        presenti = set(re.findall(patt, testo))
        for v in sorted(set(re.findall(patt, pagina)) - presenti):
            errori.append(f"cited name that does not exist in the repository: {v}")
    return list(dict.fromkeys(errori))


if __name__ == "__main__":
    scelti = [a for a in sys.argv[1:] if a in MANUALS] or list(MANUALS)
    if "--check" in sys.argv[1:]:
        errori = controlla(scelti)
        for e in errori:
            print("manual:", e)
        if errori:
            sys.exit(1)
        print("manual aligned with the repository")
    else:
        for kind in scelti:
            if not load_chapters(kind):
                print("no chapters yet:", MANUALS[kind]["dir"])
                continue
            f, n = build(kind)
            print("written", f.relative_to(ROOT), n, "bytes")
