#!/usr/bin/env python3
"""Génère l'énoncé LibreOffice Writer (.odt) d'un atelier depuis son Markdown, la source de vérité.

    python3 -I tools/md2odt.py <atelier> [-o sortie.odt] [--force]     (ou : make odt LAB=<atelier>)

Lit labs/<atelier>/enonce/enonce.md et écrit labs/<atelier>/enonce/Atelier_<NOM>_compte_partage.odt. La mise en page
(styles, en-tête, pied de page) vient de labs/<atelier>/archive/Atelier_<NOM>_original.odt ; pour un atelier sans
document d'origine, de celui d'un autre atelier, avec l'en-tête au nom de l'atelier.

Un .odt enregistré avec LibreOffice (retouché à la main) n'est pas écrasé sans --force (make : FORCE=1).
Seul le Markdown utilisé par les énoncés du dépôt est géré (titres, paragraphes, listes à un niveau, tableaux, blocs
de code, encadrés « > [!TYPE] », images PNG) : une autre construction arrête le script avec le numéro de ligne.
Bibliothèque standard seulement.
"""
import argparse
import re
import struct
import sys
import zipfile
from pathlib import Path
from xml.sax.saxutils import escape

ROOT = Path(__file__).resolve().parent.parent
GENERATEUR = "md2odt"  # écrit dans meta.xml ; LibreOffice le remplace par son nom quand on enregistre le fichier
TOTAL = 6.6931  # largeur utile en pouces


def stop(message):
    sys.exit("md2odt : " + message)


ap = argparse.ArgumentParser(description="Génère l'énoncé .odt d'un atelier depuis son Markdown.")
ap.add_argument("atelier", help="dossier de labs/ (iam, s3, ec2, vpc…)")
ap.add_argument("-o", "--sortie", type=Path, help="fichier .odt à écrire (défaut : dans enonce/)")
ap.add_argument("--force", action="store_true", help="écraser un .odt retouché avec LibreOffice")
args = ap.parse_args()

LAB = ROOT / "labs" / args.atelier
SRC = LAB / "enonce" / "enonce.md"
if not SRC.is_file() or not (LAB / "lab.sh").is_file():
    stop("atelier inconnu ou incomplet : %s (lab.sh et enonce/enonce.md attendus dans labs/%s/)" % (args.atelier, args.atelier))
m = re.search(r'^LAB_NAME="([A-Za-z0-9]+)"', (LAB / "lab.sh").read_text(encoding="utf-8"), re.M)
if not m:
    stop("LAB_NAME introuvable dans labs/%s/lab.sh" % args.atelier)
NOM = m.group(1)
BASE = SRC.parent
OUT = args.sortie or BASE / ("Atelier_%s_compte_partage.odt" % NOM)

ORIG = LAB / "archive" / ("Atelier_%s_original.odt" % NOM)
EMPRUNT = not ORIG.is_file()
if EMPRUNT:
    autres = sorted(ROOT.glob("labs/*/archive/Atelier_*_original.odt"))
    if not autres:
        stop("aucun document d'origine dans labs/*/archive/ pour la mise en page")
    ORIG = autres[0]

if OUT.exists() and not args.force:
    try:
        deja = zipfile.ZipFile(OUT).read("meta.xml").decode("utf-8")
    except (zipfile.BadZipFile, KeyError):
        deja = ""
    if "<meta:generator>%s</meta:generator>" % GENERATEUR not in deja:
        stop("%s existe et n'a pas été écrit par ce script (ou a été retouché avec LibreOffice) : "
             "rien n'est écrit. Pour l'écraser : --force (make odt LAB=%s FORCE=1)." % (OUT, args.atelier))

# ── Couleurs des encadrés : (fond, bordure, titre) ───────────────────────────
BOX = {
    "grey": ("#f3f5f8", "#c9d0da", "#5e6b80"),
    "blue": ("#ecf1fb", "#3b6fd4", "#3b6fd4"),
    "teal": ("#e7f4f1", "#14907f", "#14907f"),
    "red": ("#fcebec", "#d9434a", "#d9434a"),
    "amber": ("#fff6e5", "#b36b00", "#b36b00"),
}


# ── Inline ───────────────────────────────────────────────────────────────────
def sp(t):
    """Échappe le XML et conserve les espaces multiples."""
    t = escape(t)
    t = re.sub(r"^( +)", lambda m: '<text:s text:c="%d"/>' % len(m.group(1)), t)
    return re.sub(r"(?<=\S)( {2,})", lambda m: ' <text:s text:c="%d"/>' % (len(m.group(1)) - 1), t)


ECHAPPE = r"\\([\\`*_{}\[\]()#+\-.!$|<>~])"  # « \# » s'écrit « # » (hors du code)
TOKEN = re.compile(
    r"(?P<esc>" + ECHAPPE + ")|"
    r"(?P<code>`[^`]+`)"
    r"|(?P<bold>\*\*.+?\*\*)"
    r"|(?P<ital>(?<![\w*])\*(?=\S)(?:(?!\*).)+?(?<=\S)\*(?!\*))"
    r"|(?P<br><br>)"
    r"|(?P<link><https?://[^>\s]+>)"
)


def inl(text):
    out, pos = [], 0
    for m in TOKEN.finditer(text):
        out.append(sp(text[pos:m.start()]))
        kind = m.lastgroup
        g = m.group(kind)
        if kind == "esc":
            out.append(sp(g[1:]))
        elif kind == "code":
            out.append('<text:span text:style-name="TCODE">%s</text:span>' % sp(g[1:-1]))
        elif kind == "bold":
            out.append('<text:span text:style-name="TB">%s</text:span>' % inl(g[2:-2]))
        elif kind == "ital":
            out.append('<text:span text:style-name="TI">%s</text:span>' % inl(g[1:-1]))
        elif kind == "br":
            out.append("<text:line-break/>")
        else:
            url = g[1:-1]
            out.append('<text:a xlink:type="simple" xlink:href="%s"><text:span text:style-name="TLINK">%s</text:span></text:a>'
                       % (escape(url, {'"': "&quot;"}), escape(url)))
        pos = m.end()
    out.append(sp(text[pos:]))
    return "".join(out)


def plain(text):
    t = re.sub(r"<br>", " ", text)
    t = re.sub(ECHAPPE, r"\1", t)
    t = re.sub(r"[`*]", "", t)
    return t


# ── Blocs ────────────────────────────────────────────────────────────────────
def sans_commentaires(texte):
    """Vide les commentaires HTML hors des blocs de code, sans décaler les lignes."""
    morceaux = re.split(r"(?ms)(^```.*?^```[^\n]*$)", texte)
    for k in range(0, len(morceaux), 2):
        morceaux[k] = re.sub(r"(?s)<!--.*?-->", lambda m: "\n" * m.group(0).count("\n"), morceaux[k])
    return "".join(morceaux)


lines = sans_commentaires(SRC.read_text(encoding="utf-8")).split("\n")
blocks = []  # tuples (type, …)
i = 0
n = len(lines)


def is_special(l):
    return (l.startswith(("#", "```", "|", ">", "![")) or re.match(r"^(- |\* |\d+\. )", l) is not None)


while i < n:
    l = lines[i]
    if not l.strip():
        i += 1
        continue
    if re.match(r"^\s+([-*] |\d+\. |```)", l):
        stop("%s:%d : liste ou bloc de code indenté, non géré" % (SRC, i + 1))
    m = re.match(r"^(#{1,4}) (.*)$", l)
    if m:
        blocks.append(("h", len(m.group(1)), m.group(2).strip()))
        i += 1
        continue
    if l.startswith("```"):
        j = i + 1
        code = []
        while j < n and not lines[j].startswith("```"):
            code.append(lines[j])
            j += 1
        blocks.append(("code", code))
        i = j + 1
        continue
    if l.startswith("|"):
        j = i
        rows = []
        while j < n and lines[j].startswith("|"):
            rows.append(lines[j])
            j += 1
        cells = []
        for r in rows:
            r = r.strip()
            r = r[1:-1] if r.endswith("|") else r[1:]
            cells.append([c.strip() for c in re.split(r"(?<!\\)\|", r)])
        cells = [[c.replace("\\|", "|") for c in r] for r in cells]
        header, body = cells[0], cells[2:]  # cells[1] = séparateur
        blocks.append(("table", header, body))
        i = j
        continue
    if l.startswith(">"):
        j = i
        q = []
        while j < n and lines[j].startswith(">"):
            q.append(re.sub(r"^> ?", "", lines[j]))
            j += 1
        entete = re.match(r"\[!(NOTE|TIP|IMPORTANT|WARNING)\]", q[0])
        if not entete:
            stop("%s:%d : citation sans type, non gérée (> [!NOTE], [!TIP], [!IMPORTANT] ou [!WARNING])" % (SRC, i + 1))
        if any(x.startswith("```") for x in q):
            stop("%s:%d : bloc de code dans un encadré, non géré" % (SRC, i + 1))
        kind = entete.group(1)
        paras, cur = [], []
        for x in q[1:]:
            if x.startswith("- "):
                if cur:
                    paras.append(" ".join(cur))
                cur = ["• " + x[2:].strip()]
            elif x.strip():
                cur.append(x.strip())
            elif cur:
                paras.append(" ".join(cur))
                cur = []
        if cur:
            paras.append(" ".join(cur))
        title = None
        if paras and re.fullmatch(r"\*\*.+\*\*", paras[0]):
            title = paras.pop(0)[2:-2]
        blocks.append(("alert", kind, title, paras))
        i = j
        continue
    m = re.match(r"^!\[(.*)\]\((.*)\)\s*$", l)
    if m:
        if not m.group(2).endswith(".png") or not (BASE / m.group(2)).is_file():
            stop("%s:%d : image PNG introuvable : %s" % (SRC, i + 1, m.group(2)))
        blocks.append(("img", m.group(1), m.group(2)))
        i += 1
        continue
    if re.match(r"^(- |\* )", l):
        j = i
        items = []
        while j < n and re.match(r"^(- |\* )", lines[j]):
            items.append(lines[j][2:].strip())
            j += 1
        blocks.append(("ul", items))
        i = j
        continue
    if re.match(r"^\d+\. ", l):
        j = i
        items = []
        while j < n and re.match(r"^\d+\. ", lines[j]):
            items.append(re.sub(r"^\d+\. ", "", lines[j]).strip())
            j += 1
        blocks.append(("ol", items, int(l.split(".")[0])))
        i = j
        continue
    j = i
    para = []
    while j < n and lines[j].strip() and (j == i or not is_special(lines[j])):
        para.append(lines[j].strip())
        j += 1
    blocks.append(("p", " ".join(para)))
    i = j

# ── Génération du corps ──────────────────────────────────────────────────────
pictures = {}  # nom dans l'archive -> chemin source
tables_n = 0
img_n = 0
body = []
table_styles = []  # styles automatiques propres à chaque tableau


def png_size(path):
    with open(path, "rb") as f:
        head = f.read(24)
    return struct.unpack(">II", head[16:24])


def col_widths(header, rows):
    nc = len(header)
    fixed = {}
    weights = []
    for j in range(nc):
        col = [header[j]] + [r[j] if j < len(r) else "" for r in rows]
        body_cells = [r[j] if j < len(r) else "" for r in rows]
        lens = [len(plain(c)) for c in col]
        if all(len(plain(c)) <= 3 for c in col):
            fixed[j] = 0.42
        elif rows and all(not c.strip() for c in body_cells) and nc > 2:
            fixed[j] = 1.25
        weights.append(max(14, min(62, 0.35 * max(lens) + 0.65 * (sum(lens) / len(lens)))))
    rest = TOTAL - sum(fixed.values())
    free = [j for j in range(nc) if j not in fixed]
    wsum = sum(weights[j] for j in free)
    w = [fixed.get(j) or rest * weights[j] / wsum for j in range(nc)]
    if nc == 2 and 0 not in fixed:  # fiche : première colonne = étiquettes
        w = [1.55, TOTAL - 1.55]
    # largeur minimale : le plus long mot de la colonne (gras) ne doit pas être coupé
    for j in free:
        words = [len(x) for c in [header[j]] + [r[j] if j < len(r) else "" for r in rows] for x in plain(c).split()]
        minw = min(max(words) if words else 3, 18) * 0.092 + 0.22
        if w[j] < minw:
            donors = [x for x in free if x != j and w[x] - (minw - w[j]) > 0.9]
            if donors:
                donor = max(donors, key=lambda x: w[x])
                w[donor] -= minw - w[j]
                w[j] = minw
    scale = TOTAL / sum(w)
    w = [x * scale for x in w]
    return w


def open_table(widths):
    global tables_n
    tables_n += 1
    k = tables_n
    table_styles.append(
        '<style:style style:name="TB%d" style:family="table"><style:table-properties style:width="%.4fin" '
        'fo:margin-left="0.0049in" fo:margin-top="0in" fo:margin-bottom="0.125in" table:align="left" '
        'style:may-break-between-rows="%s" style:writing-mode="lr-tb"/></style:style>' % (k, TOTAL, "true")
    )
    cols = []
    for j, w in enumerate(widths):
        name = "TB%d.%s" % (k, chr(65 + j))
        table_styles.append(
            '<style:style style:name="%s" style:family="table-column"><style:table-column-properties '
            'style:column-width="%.4fin"/></style:style>' % (name, w)
        )
        cols.append('<table:table-column table:style-name="%s"/>' % name)
    return k, "".join(cols)


def cell(style, content, vtype="string"):
    return '<table:table-cell table:style-name="%s" office:value-type="%s">%s</table:table-cell>' % (style, vtype, content)


def table_xml(header, rows):
    widths = col_widths(header, rows)
    k, cols = open_table(widths)
    out = ['<table:table table:name="Table%d" table:style-name="TB%d">%s' % (k, k, cols)]
    out.append('<table:table-header-rows><table:table-row>')
    for h in header:
        txt = re.sub(r"\*\*|`", "", h)
        out.append(cell("CH", '<text:p text:style-name="PC">%s</text:p>' % (
            '<text:span text:style-name="THDR">%s</text:span>' % inl(txt) if txt else "")))
    out.append("</table:table-row></table:table-header-rows>")
    for ri, r in enumerate(rows):
        out.append('<table:table-row table:style-name="RK">')
        st = "CR1" if ri % 2 == 0 else "CR2"
        for c in r + [""] * (len(header) - len(r)):
            out.append(cell(st, '<text:p text:style-name="PC">%s</text:p>' % inl(c)))
        out.append("</table:table-row>")
    out.append("</table:table>")
    return "".join(out)


def box_xml(kind, title, paras):
    color = {"NOTE": "grey", "TIP": "amber", "IMPORTANT": "teal", "WARNING": "red"}[kind]
    if kind == "NOTE" and title and title.startswith("Pourquoi"):
        color = "blue"
    global tables_n
    tables_n += 1
    k = tables_n
    table_styles.append(
        '<style:style style:name="TB%d" style:family="table"><style:table-properties style:width="%.4fin" '
        'fo:margin-left="0.0049in" fo:margin-top="0in" fo:margin-bottom="0.125in" table:align="left" '
        'style:may-break-between-rows="false" style:writing-mode="lr-tb"/></style:style>' % (k, TOTAL)
    )
    table_styles.append(
        '<style:style style:name="TB%d.A" style:family="table-column"><style:table-column-properties '
        'style:column-width="%.4fin"/></style:style>' % (k, TOTAL)
    )
    ps = []
    if title:
        ps.append('<text:p text:style-name="PBOX"><text:span text:style-name="BT_%s">%s</text:span></text:p>' % (color, inl(title)))
    for p in paras:
        ps.append('<text:p text:style-name="PBOX">%s</text:p>' % inl(p))
    return ('<table:table table:name="Table%d" table:style-name="TB%d"><table:table-column table:style-name="TB%d.A"/>'
            '<table:table-row table:style-name="RK">%s</table:table-row></table:table>'
            % (k, k, k, cell("BX_" + color, "".join(ps))))


def code_xml(title, code):
    global tables_n
    tables_n += 1
    k = tables_n
    table_styles.append(
        '<style:style style:name="TB%d" style:family="table"><style:table-properties style:width="%.4fin" '
        'fo:margin-left="0.0049in" fo:margin-top="0in" fo:margin-bottom="0.125in" table:align="left" '
        'style:may-break-between-rows="%s" style:writing-mode="lr-tb"/></style:style>' % (k, TOTAL, "true" if len(code) > 30 else "false")
    )
    table_styles.append(
        '<style:style style:name="TB%d.A" style:family="table-column"><style:table-column-properties '
        'style:column-width="%.4fin"/></style:style>' % (k, TOTAL)
    )
    ps = []
    if title:
        ps.append('<text:p text:style-name="PCT"><text:span text:style-name="TCT">%s</text:span></text:p>' % sp(title))
    for l in code:
        ps.append('<text:p text:style-name="PCL"><text:span text:style-name="TCL">%s</text:span></text:p>' % sp(l))
    return ('<table:table table:name="Table%d" table:style-name="TB%d"><table:table-column table:style-name="TB%d.A"/>'
            '<table:table-row%s>%s</table:table-row></table:table>'
            % (k, k, k, "" if len(code) > 30 else ' table:style-name="RK"', cell("CCODE", "".join(ps))))


def image_xml(alt, src):
    global img_n
    img_n += 1
    path = (BASE / src).resolve()
    w, h = png_size(path)
    width = min(6.4583, w / 150.0)
    height = width * h / w
    arch = "Pictures/%s" % path.name
    pictures[arch] = path
    a = escape(alt, {'"': "&quot;"})
    return ('<text:p text:style-name="PIMG"><draw:frame draw:style-name="fr1" draw:name="Image%d" text:anchor-type="as-char" '
            'svg:width="%.4fin" svg:height="%.4fin" draw:z-index="0"><draw:image xlink:href="%s" xlink:type="simple" '
            'xlink:show="embed" xlink:actuate="onLoad" draw:mime-type="image/png"/><svg:title>%s</svg:title>'
            '<svg:desc>%s</svg:desc></draw:frame></text:p>' % (img_n, width, height, arch, a, a))


def next_is(idx, kind):
    return idx + 1 < len(blocks) and blocks[idx + 1][0] == kind


idx = 0
while idx < len(blocks):
    b = blocks[idx]
    t = b[0]
    if t == "h":
        level, text = b[1], b[2]
        if level == 1:
            # le bandeau « ATELIER PRATIQUE… » passe avant le titre, comme dans l'original
            kicker = None
            if idx + 1 < len(blocks) and blocks[idx + 1][0] == "p" and re.fullmatch(r"\*\*.+\*\*", blocks[idx + 1][1]):
                kicker = blocks[idx + 1][1][2:-2]
                blocks.pop(idx + 1)
            if kicker:
                body.append('<text:p text:style-name="PK"><text:span text:style-name="TK">%s</text:span></text:p>' % sp(kicker))
            body.append('<text:p text:style-name="Title">%s</text:p>' % inl(text))
        else:
            style = {2: "Heading_20_1", 3: "Heading_20_2", 4: "Heading_20_3"}[level]
            body.append('<text:h text:style-name="%s" text:outline-level="%d">%s</text:h>' % (style, level - 1, inl(text)))
    elif t == "p":
        text = b[1]
        m = re.fullmatch(r"\*(.+)\*", text)
        mc = re.match(r"^📸 \*\*CAPTURE\*\* — \*(.*)\*$", text)
        if mc:
            body.append('<text:p text:style-name="PCAP"><text:span text:style-name="TBADGE"><text:s/>CAPTURE<text:s/></text:span>'
                        '<text:span text:style-name="TCAP"><text:s/>%s</text:span></text:p>' % inl(mc.group(1)))
        elif m and not text.startswith("**"):
            body.append('<text:p text:style-name="PSUB"><text:span text:style-name="TSUB">%s</text:span></text:p>' % inl(m.group(1)))
        elif re.fullmatch(r"\*\*.+\*\*", text) and next_is(idx, "code"):
            blocks[idx + 1] = ("code", blocks[idx + 1][1], text[2:-2])
        else:
            keep = text.endswith(":") or next_is(idx, "img")
            body.append('<text:p text:style-name="%s">%s</text:p>' % ("PBODYK" if keep else "PBODY", inl(text)))
    elif t == "code":
        title = b[2] if len(b) > 2 else None
        body.append(code_xml(title, b[1]))
    elif t == "table":
        body.append(table_xml(b[1], b[2]))
    elif t == "alert":
        body.append(box_xml(b[1], b[2], b[3]))
    elif t == "img":
        body.append(image_xml(b[1], b[2]))
    elif t in ("ul", "ol"):
        sty, lst = ("LB", "WWNum2") if t == "ul" else ("LN", "WWNum4")
        items = "".join('<text:list-item><text:p text:style-name="%s">%s</text:p></text:list-item>' % (sty, inl(x)) for x in b[1])
        if t == "ol" and b[2] != 1:
            items = items.replace("<text:list-item>", '<text:list-item text:start-value="%d">' % b[2], 1)
        body.append('<text:list text:style-name="%s">%s</text:list>' % (lst, items))
    idx += 1

# ── Styles automatiques ──────────────────────────────────────────────────────
S = []
add = S.append
pp = lambda name, parent, props, extra="": add(
    '<style:style style:name="%s" style:family="paragraph" style:parent-style-name="%s"%s>%s</style:style>' % (name, parent, extra, props))
mb = lambda v, more="": '<style:paragraph-properties fo:margin-top="0in" fo:margin-bottom="%sin" style:contextual-spacing="false"%s/>' % (v, more)

pp("PK", "Standard", mb("0.0417"))
pp("PEND", "Standard", mb("0") + '<style:text-properties fo:font-size="2pt"/>')
if body and body[-1].endswith("</table:table>"):
    body.append('<text:p text:style-name="PEND"/>')
    debut = '<style:style style:name="TB%d" style:family="table">' % tables_n
    table_styles[:] = [x.replace('fo:margin-bottom="0.125in"', 'fo:margin-bottom="0in"') if x.startswith(debut) else x for x in table_styles]
pp("PSUB", "Standard", mb("0.1665"))
pp("PBODY", "Standard", mb("0.0835"))
pp("PBODYK", "Standard", mb("0.0835", ' fo:keep-with-next="always"'))
pp("PIMG", "Standard", mb("0.111", ' fo:text-align="center" style:justify-single-word="false"'))
pp("PCAP", "Standard", mb("0.0972"))
pp("PC", "Standard", mb("0.028", ' fo:orphans="0" fo:widows="0"'))
pp("PBOX", "Standard", mb("0.0417", ' fo:orphans="0" fo:widows="0"'))
pp("PCT", "Standard", mb("0.0555", ' fo:orphans="0" fo:widows="0"'))
add('<style:style style:name="PCL" style:family="paragraph" style:parent-style-name="Standard"><style:paragraph-properties '
    'fo:margin-top="0in" fo:margin-bottom="0in" style:contextual-spacing="false" fo:line-height="0.1807in" '
    'fo:orphans="0" fo:widows="0"/></style:style>')
pp("LB", "List_20_Paragraph", mb("0.0417"), ' style:list-style-name="WWNum2"')
pp("LN", "List_20_Paragraph", mb("0.0555"), ' style:list-style-name="WWNum4"')

tp = lambda name, props: add('<style:style style:name="%s" style:family="text"><style:text-properties %s/></style:style>' % (name, props))
tp("TK", 'fo:color="#b36b00" fo:font-size="10pt" fo:letter-spacing="0.0138in" fo:font-weight="bold" style:font-size-asian="10pt" style:font-weight-asian="bold" style:font-size-complex="10pt" style:font-weight-complex="bold"')
tp("TSUB", 'fo:color="#5e6b80" fo:font-size="12pt" style:font-size-asian="12pt" style:font-size-complex="12pt"')
tp("TB", 'fo:font-weight="bold" style:font-weight-asian="bold" style:font-weight-complex="bold"')
tp("TI", 'fo:font-style="italic" style:font-style-asian="italic" style:font-style-complex="italic"')
tp("TCODE", 'style:font-name="Courier New" fo:font-size="9.5pt" fo:background-color="#e9ecf1" loext:char-shading-value="0" style:font-name-asian="Courier New1" style:font-size-asian="9.5pt" style:font-name-complex="Courier New1" style:font-size-complex="9.5pt"')
tp("TLINK", 'fo:color="#3b6fd4" style:text-underline-style="solid" style:text-underline-width="auto" style:text-underline-color="font-color"')
tp("THDR", 'fo:color="#ffffff" fo:font-weight="bold" style:font-weight-asian="bold" style:font-weight-complex="bold"')
tp("TBADGE", 'fo:color="#ffffff" fo:font-size="9pt" fo:font-weight="bold" fo:background-color="#7c5cd1" loext:char-shading-value="0" style:font-size-asian="9pt" style:font-weight-asian="bold" style:font-size-complex="9pt" style:font-weight-complex="bold"')
tp("TCAP", 'fo:color="#5e6b80" fo:font-style="italic" style:font-style-asian="italic" style:font-style-complex="italic"')
tp("TCT", 'fo:color="#8b9bb4" style:font-name="Courier New" fo:font-size="8.5pt" style:font-name-asian="Courier New1" style:font-size-asian="8.5pt" style:font-name-complex="Courier New1" style:font-size-complex="8.5pt"')
tp("TCL", 'fo:color="#e6edf3" style:font-name="Courier New" fo:font-size="8.5pt" style:font-name-asian="Courier New1" style:font-size-asian="8.5pt" style:font-name-complex="Courier New1" style:font-size-complex="8.5pt"')
for name, (bg, bd, tc) in BOX.items():
    tp("BT_" + name, 'fo:color="%s" fo:font-weight="bold" style:font-weight-asian="bold" style:font-weight-complex="bold"' % tc)
    add('<style:style style:name="BX_%s" style:family="table-cell"><style:table-cell-properties fo:background-color="%s" '
        'fo:padding-left="0.125in" fo:padding-right="0.125in" fo:padding-top="0.0833in" fo:padding-bottom="0.0556in" '
        'fo:border="0.75pt solid %s"/></style:style>' % (name, bg, bd))
cellprops = 'fo:padding-left="0.0833in" fo:padding-right="0.0833in" fo:padding-top="0.0556in" fo:padding-bottom="0.0556in" fo:border="0.75pt solid #d5dae2"'
for name, bg in (("CH", "#0f1b2d"), ("CR1", "#f3f5f8"), ("CR2", "#ffffff")):
    add('<style:style style:name="%s" style:family="table-cell"><style:table-cell-properties fo:background-color="%s" %s/></style:style>' % (name, bg, cellprops))
add('<style:style style:name="CCODE" style:family="table-cell"><style:table-cell-properties fo:background-color="#0d1626" '
    'fo:padding-left="0.1389in" fo:padding-right="0.1389in" fo:padding-top="0.0972in" fo:padding-bottom="0.0972in" '
    'fo:border="0.75pt solid #0d1626"/></style:style>')
add('<style:style style:name="RK" style:family="table-row"><style:table-row-properties fo:keep-together="always"/></style:style>')
add('<style:style style:name="fr1" style:family="graphic" style:parent-style-name="Graphics"><style:graphic-properties '
    'fo:margin-left="0in" fo:margin-right="0in" fo:margin-top="0in" fo:margin-bottom="0in" fo:background-color="transparent" '
    'draw:fill="none" fo:padding="0in" fo:border="none" style:mirror="none" fo:clip="rect(0in, 0in, 0in, 0in)"/></style:style>')

# ── Assemblage du fichier ────────────────────────────────────────────────────
zin = zipfile.ZipFile(ORIG)
orig_content = zin.read("content.xml").decode("utf-8")
root = re.search(r"<office:document-content[^>]*>", orig_content).group(0)
fonts = re.search(r"<office:font-face-decls>.*?</office:font-face-decls>", orig_content, re.S).group(0)
content = ('<?xml version="1.0" encoding="UTF-8"?>\n' + root + "<office:scripts/>" + fonts
           + "<office:automatic-styles>" + "".join(S) + "".join(table_styles) + "</office:automatic-styles>"
           + '<office:body><office:text text:use-soft-page-breaks="true">' + "".join(body) + "</office:text></office:body></office:document-content>")

manifest = zin.read("META-INF/manifest.xml").decode("utf-8")
manifest = re.sub(r'\s*<manifest:file-entry manifest:full-path="(?:Pictures/|Thumbnails/)[^"]*"[^>]*/>', "", manifest)
entries = "".join('\n <manifest:file-entry manifest:full-path="%s" manifest:media-type="image/png"/>' % p for p in pictures)
manifest = manifest.replace("</manifest:manifest>", entries + "\n</manifest:manifest>")

titre = next((plain(b[2]) for b in blocks if b[0] == "h" and b[1] == 1), "Atelier " + NOM)
meta = zin.read("meta.xml").decode("utf-8")
meta = re.sub(r"<meta:document-statistic[^>]*/>", "", meta)
for balise, valeur in (("dc:title", titre + " (compte partagé)"), ("meta:generator", GENERATEUR),
                       ("meta:initial-creator", "Atelier " + NOM), ("dc:description", "Atelier pratique " + NOM)):
    meta = re.sub(r"<%s>.*?</%s>" % (balise, balise), lambda m: "<%s>%s</%s>" % (balise, escape(valeur), balise), meta, flags=re.S)

styles = zin.read("styles.xml").decode("utf-8")
if EMPRUNT:
    styles = re.sub(r"(<style:header>.*?>)Atelier [^<]*(<)", lambda m: m.group(1) + "Atelier " + NOM + m.group(2), styles, flags=re.S)


def ecrire(zout, nom, donnees, compression=zipfile.ZIP_DEFLATED):
    """Date fixe : régénérer un énoncé inchangé redonne le même fichier (pas de différence dans Git)."""
    info = zipfile.ZipInfo(nom, date_time=(2026, 1, 1, 0, 0, 0))
    zout.writestr(info, donnees, compress_type=compression)


OUT.parent.mkdir(parents=True, exist_ok=True)
with zipfile.ZipFile(OUT, "w") as zout:
    ecrire(zout, "mimetype", zin.read("mimetype"), zipfile.ZIP_STORED)
    for info in zin.infolist():
        name = info.filename
        if name in ("mimetype", "content.xml", "styles.xml", "META-INF/manifest.xml", "meta.xml") \
                or name.startswith(("Pictures/", "Thumbnails/")):
            continue
        ecrire(zout, name, zin.read(name))
    ecrire(zout, "meta.xml", meta)
    ecrire(zout, "styles.xml", styles)
    ecrire(zout, "content.xml", content)
    ecrire(zout, "META-INF/manifest.xml", manifest)
    for arch, path in pictures.items():
        ecrire(zout, arch, path.read_bytes())
print("OK : %d blocs, %d tableaux/encadrés, %d images -> %s" % (len(blocks), tables_n, img_n, OUT))
