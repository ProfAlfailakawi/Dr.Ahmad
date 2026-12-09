#!/usr/bin/env python3
"""Builds the four profile documents (general, academic, training, media) as print-ready
HTML from the site's own data (src/data.ts, research-papers.ts, fonts, portrait, covers).

  pip install segno
  python scripts/cv-kit/build.py [out_dir] [general academic academic-en training training-en media]

Then print each HTML to PDF (A4, no margins, backgrounds on), e.g.
  "Google Chrome" --headless --no-pdf-header-footer --print-to-pdf=cv.pdf file:///.../academic.html
and copy the results to files/: cv.pdf, Dr-Ahmad-Profile.pdf, Dr-Ahmad-Training-Profile.pdf,
Dr-Ahmad-Media-Kit.pdf.
"""
import re, math, random, html, sys, pathlib
import segno

SITE = pathlib.Path(__file__).resolve().parents[2]
OUT = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 and pathlib.Path(sys.argv[1]).is_dir() else pathlib.Path(__file__).parent / 'out'; OUT.mkdir(exist_ok=True)
e = html.escape

# ---------------------------------------------------------------- data
data_ts = (SITE / 'src/data.ts').read_text()
papers_ts = (SITE / 'src/data/research-papers.ts').read_text()

def field(block, name):
    m = re.search(name + r":\s*(?:'((?:[^'\\]|\\.)*)'|\"((?:[^\"\\]|\\.)*)\")", block)
    return (m.group(1) or m.group(2) or '').replace("\\'", "'") if m else ''

papers = []
for block in re.split(r"\n  \{\n", papers_ts.split('export const researchPapers')[1])[1:]:
    t = field(block, 'title')
    if not t:
        continue
    j = field(block, 'journal')
    y = field(block, 'year') or (re.findall(r'(20\d\d)', j) or [''])[-1]
    papers.append(dict(slug=field(block, 'slug'), title=t, ar=field(block, 'titleAr'), journal=j, year=y, doi=field(block, 'doi')))
papers.sort(key=lambda p: p['year'], reverse=True)

books = []
for m in re.finditer(r"\{ slug: '([^']+)',[^\n]*title: '([^']+)'.*?cover: '/covers/([^']+)\.webp'.*?year: '(\d+)'.*?pageCount: '(\d+)'", data_ts, re.S):
    books.append(dict(slug=m.group(1), title=m.group(2), cover=m.group(3), year=m.group(4), pages=m.group(5)))
books = books[:9]

media = []
for line in data_ts.split('export const media = [')[1].split(']')[0].splitlines():
    if 'program:' in line:
        media.append(dict(channel=field(line, 'channel'), program=field(line, 'program'),
                          date=field(line, 'date'), topics=field(line, 'topics'), iso=field(line, 'iso')))
media.sort(key=lambda m: m['iso'], reverse=True)

article_isos = re.findall(r"iso: '(\d{4})-(\d{2})-(\d{2})'", data_ts.split('export const articles = [')[1].split('export const articleCats')[0])
N_ART, N_BOOK, N_PAPER, N_CERT = len(article_isos), len(books), len(papers), 188

# ---------------------------------------------------------------- assets
logo_svg = (SITE / 'public/logo.svg').read_text()
logo_svg = re.sub(r'<title>.*?</title>', '', logo_svg)
PORTRAIT = (SITE / 'public/portrait.jpg').as_uri()
FONTS = (SITE / 'public/fonts').as_uri()
def cover_uri(stem):
    for name in (f'{stem}-768w.webp', f'{stem}.webp', f'{stem}-480w.webp'):
        p = SITE / 'covers' / name
        if p.exists():
            return p.as_uri()
    return ''

def qr(url, dark='#15161A'):
    import io
    buf = io.BytesIO()
    segno.make(url, error='m').save(buf, kind='svg', dark=dark, light=None, border=0, xmldecl=False, svgns=True, scale=1, omitsize=True)
    return buf.getvalue().decode()

CARD_URL = 'https://dr-alfailakawi.com/card'
CLIP = (pathlib.Path(__file__).parent / 'appclip-gold.png').as_uri()

# ---------------------------------------------------------------- the signature: knowledge fingerprint
def fingerprint(size=1000, tint='#D6B78F', faint=.16, seed=7):
    rnd = random.Random(seed)
    c = size / 2
    years = list(range(2015, 2027))
    r0, r1 = size * .13, size * .49
    step = (r1 - r0) / (len(years) - 1)
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {size} {size}" class="fp">']
    for i, y in enumerate(years):
        r = r0 + i * step
        out.append(f'<circle cx="{c}" cy="{c}" r="{r:.1f}" fill="none" stroke="{tint}" stroke-opacity="{faint if i % 3 else faint*1.9:.2f}" stroke-width="{1.1 if i % 3 else 1.6}"/>')
    for (y, m, d) in article_isos:
        if int(y) not in years:
            continue
        r = r0 + years.index(int(y)) * step
        a = ((int(m) - 1) + (int(d) - 1) / 31) / 12 * 2 * math.pi - math.pi / 2
        out.append(f'<circle cx="{c + r*math.cos(a):.1f}" cy="{c + r*math.sin(a):.1f}" r="{size*.0042:.1f}" fill="{tint}" fill-opacity=".92"/>')
    for p in papers:
        if not p['year'].isdigit() or int(p['year']) not in years:
            continue
        r = r0 + years.index(int(p['year'])) * step
        a = rnd.uniform(0, 2 * math.pi)
        out.append(f'<circle cx="{c + r*math.cos(a):.1f}" cy="{c + r*math.sin(a):.1f}" r="{size*.0095:.1f}" fill="none" stroke="#ECEAE4" stroke-opacity=".85" stroke-width="1.6"/>')
    for b in books:
        r = r0 + years.index(int(b['year'])) * step
        a = rnd.uniform(0, 2 * math.pi)
        s = size * .014
        x, yv = c + r * math.cos(a), c + r * math.sin(a)
        out.append(f'<rect x="{x - s/2:.1f}" y="{yv - s/2:.1f}" width="{s:.1f}" height="{s:.1f}" fill="{tint}" transform="rotate(45 {x:.1f} {yv:.1f})"/>')
    out.append('</svg>')
    return ''.join(out)

# ---------------------------------------------------------------- css
CSS = """
@font-face{font-family:'Messiri';src:url('%(F)s/el-messiri-400.woff2') format('woff2');font-weight:400}
@font-face{font-family:'Messiri';src:url('%(F)s/el-messiri-700.woff2') format('woff2');font-weight:700}
@font-face{font-family:'Taj';src:url('%(F)s/tajawal-Iurf6YBj_oCad4k1l5qjHrRpiZtK6GwN9w.woff2') format('woff2');font-weight:300;unicode-range:U+0600-06FF,U+FB50-FDFF,U+FE70-FEFF,U+200C-200F}
@font-face{font-family:'Taj';src:url('%(F)s/tajawal-Iura6YBj_oCad4k1nzSBC5xLhLFw4Q.woff2') format('woff2');font-weight:400;unicode-range:U+0600-06FF,U+FB50-FDFF,U+FE70-FEFF,U+200C-200F}
@font-face{font-family:'Taj';src:url('%(F)s/tajawal-Iurf6YBj_oCad4k1l8KiHrRpiZtK6GwN9w.woff2') format('woff2');font-weight:500;unicode-range:U+0600-06FF,U+FB50-FDFF,U+FE70-FEFF,U+200C-200F}
@font-face{font-family:'Taj';src:url('%(F)s/tajawal-Iurf6YBj_oCad4k1l5qjHrFpiZtK6Gw.woff2') format('woff2');font-weight:300}
@font-face{font-family:'Taj';src:url('%(F)s/tajawal-Iura6YBj_oCad4k1nzGBC5xLhLE.woff2') format('woff2');font-weight:400}
@font-face{font-family:'Taj';src:url('%(F)s/tajawal-Iurf6YBj_oCad4k1l8KiHrFpiZtK6Gw.woff2') format('woff2');font-weight:500}
@page{size:210mm 297mm;margin:0}
*{box-sizing:border-box;margin:0;padding:0}
html{-webkit-print-color-adjust:exact;print-color-adjust:exact}
body{font-family:'Taj',sans-serif;font-size:10.4pt;line-height:1.75;color:var(--ink);
  --night:#0F1115;--night2:#171A1F;--ivory:#FCFCFA;--wash:#F3F1EB;--ink:#15161A;--soft:#4E545E;
  --gold:#D6B78F;--ember:#8F5A28;--hair:rgba(21,22,26,.12);--hairD:rgba(236,234,228,.16)}
.page{width:210mm;height:297mm;position:relative;overflow:hidden;page-break-after:always;break-after:page}
.page:last-child{page-break-after:auto;break-after:auto}
.en{font-family:'Taj',sans-serif;direction:ltr;unicode-bidi:isolate}
.caps{font-size:6.6pt;letter-spacing:.34em;text-transform:uppercase;direction:ltr;unicode-bidi:isolate;font-weight:500}
h1,h2,h3,.disp{font-family:'Messiri',serif;font-weight:700;line-height:1.25}

/* ---------- dark pages ---------- */
.dark{background:var(--night);color:#ECEAE4}
.dark::before{content:'';position:absolute;inset:0;background:
  radial-gradient(120mm 120mm at 30%% 42%%,rgba(214,183,143,.13),transparent 70%%),
  radial-gradient(160mm 120mm at 100%% 100%%,rgba(132,169,202,.07),transparent 70%%)}
.fp{position:absolute;display:block}
.scrim{position:absolute;inset:0;background:
  linear-gradient(270deg,rgba(15,17,21,.9) 0%%,rgba(15,17,21,.86) 44%%,rgba(15,17,21,0) 62%%),
  linear-gradient(0deg,rgba(15,17,21,.94) 0%%,rgba(15,17,21,.9) 36%%,rgba(15,17,21,0) 47%%)}
.scrim.end{background:linear-gradient(270deg,rgba(15,17,21,.98) 0%%,rgba(15,17,21,.95) 62%%,rgba(15,17,21,0) 86%%)}
.frame{position:absolute;inset:9mm;border:.25mm solid var(--hairD);pointer-events:none}
.frame::before,.frame::after{content:'';position:absolute;width:9mm;height:9mm;border:.45mm solid var(--tint)}
.frame::before{top:-.25mm;right:-.25mm;border-left:0;border-bottom:0}
.frame::after{bottom:-.25mm;left:-.25mm;border-right:0;border-top:0}

.cv-top{position:absolute;top:17mm;left:18mm;right:18mm;display:flex;justify-content:space-between;align-items:center}
.cv-top .logo{width:21mm;color:#ECEAE4}
.cv-top .caps{color:var(--tint)}
.arch{position:absolute;left:19mm;top:47mm;width:86mm;height:124mm;border-radius:43mm 43mm 3mm 3mm;overflow:hidden;
  box-shadow:0 0 0 .3mm rgba(214,183,143,.55)}
.arch img{width:100%%;height:100%%;object-fit:cover;object-position:50%% 12%%;display:block}
.arch::after{content:'';position:absolute;inset:0;background:linear-gradient(180deg,transparent 62%%,rgba(15,17,21,.55))}
.arch-line{position:absolute;left:15mm;top:43mm;width:94mm;height:132mm;border-radius:47mm 47mm 5mm 5mm;border:.25mm solid rgba(214,183,143,.35)}
.cv-name{position:absolute;right:18mm;top:58mm;width:80mm;text-align:right}
.cv-name .caps{color:var(--tint);display:block;margin-bottom:5mm;text-align:right}
.cv-name h1{font-size:30pt;line-height:1.12;color:#F4F1EA;white-space:nowrap}
.cv-name h1 b{display:block;color:var(--gold);font-size:52pt;line-height:1.15}
.cv-name .role{margin-top:6mm;font-size:11pt;color:#C4C7CC;line-height:1.7}
.cv-name .rule{width:22mm;height:.4mm;background:var(--tint);margin:7mm 0 6mm}
.cv-name .quote{font-family:'Messiri',serif;font-size:17pt;line-height:1.5;color:#ECEAE4}
.cv-name .quote em{font-style:normal;color:var(--gold)}
.cv-kind{position:absolute;right:18mm;left:18mm;top:190mm;display:flex;align-items:flex-end;justify-content:space-between;
  border-top:.25mm solid var(--hairD);padding-top:7mm}
.cv-kind h2{font-size:30pt;color:#F4F1EA}
.cv-kind p{color:#C4C7CC;font-size:10.5pt;max-width:92mm;margin-top:1mm}
.cv-kind .no{font-family:'Messiri',serif;font-size:60pt;line-height:.8;color:transparent;-webkit-text-stroke:.3mm var(--tint);direction:ltr}
.cv-stats{position:absolute;right:18mm;left:18mm;bottom:19mm;display:grid;grid-template-columns:repeat(4,1fr);border-top:.25mm solid var(--hairD)}
.cv-stats div{padding:5mm 0 0 0;border-inline-start:.25mm solid var(--hairD);padding-inline-start:5mm}
.cv-stats div:first-child{border:0;padding-inline-start:0}
.cv-stats b{font-family:'Messiri',serif;font-size:27pt;line-height:1;color:var(--gold);display:block;direction:ltr;text-align:right}
.cv-stats span{font-size:8.6pt;color:#C4C7CC}

/* ---------- light pages ---------- */
.light{background:var(--ivory);padding:17mm 18mm 20mm}
.light::after{content:'';position:absolute;top:0;right:0;width:3.2mm;height:100%%;background:var(--night)}
.light .edge{position:absolute;top:0;right:0;width:3.2mm;height:46mm;background:var(--tintL)}
.hd{display:flex;align-items:center;justify-content:space-between;padding-bottom:4.5mm;border-bottom:.25mm solid var(--hair)}
.hd .logo{width:13mm;color:var(--ink)}
.hd .who{display:flex;align-items:center;gap:4mm;font-size:8.4pt;color:var(--soft)}
.hd .pg{font-family:'Messiri',serif;font-size:19pt;color:var(--tintL);direction:ltr;line-height:1}
.ft{position:absolute;left:18mm;right:18mm;bottom:9.5mm;display:flex;justify-content:space-between;align-items:center;
  border-top:.25mm solid var(--hair);padding-top:3mm;font-size:7.4pt;color:var(--soft)}
.ft .caps{font-size:6pt;color:var(--soft)}
.sec{margin-top:8.5mm}
.sec-h{display:flex;align-items:baseline;gap:4mm;margin-bottom:4.5mm}
.sec-h .n{font-family:'Messiri',serif;font-size:10pt;color:var(--tintL);direction:ltr;border:.25mm solid var(--tintL);border-radius:99mm;width:8mm;height:8mm;display:inline-flex;align-items:center;justify-content:center;flex:none;transform:translateY(-.6mm)}
.sec-h h2{font-size:19pt;color:var(--ink)}
.sec-h .caps{color:var(--soft);margin-inline-start:auto}
.cols2 .sec-h .caps{display:none}
.cols2 .sec-h h2{font-size:16.5pt}
.tight .sec{margin-top:6.2mm}
.tight .li li{padding:1.25mm 5mm 1.25mm 0;font-size:9.1pt}
.tight .li li::before{top:3.6mm}
.tight .card{padding:3.4mm 4mm}
.tight .card p{font-size:8.4pt;line-height:1.55}
.tight .card h3{font-size:10.6pt}
.tight .lead{font-size:11.6pt;line-height:1.85}
.tight .topic{padding:3.1mm 0}
.tight .topic .n{font-size:23pt}
.tight .topic h3{font-size:13pt}
.tight .row{padding:2.2mm 0}
.tight .band{padding:5.5mm 8mm}
.tight .nums b{font-size:27pt}
.lead{font-size:12.4pt;line-height:1.95;color:var(--ink)}
.lead b,.hl{color:var(--tintL);font-weight:500}
.cols2{display:grid;grid-template-columns:1fr 1fr;gap:8mm}
.cols3{display:grid;grid-template-columns:repeat(3,1fr);gap:5mm}
.cols4{display:grid;grid-template-columns:repeat(4,1fr);gap:4mm}
.band{background:var(--night);color:#ECEAE4;border-radius:3mm;padding:7mm 8mm;position:relative;overflow:hidden}
.band .fp{opacity:.9}
.nums{display:grid;grid-template-columns:repeat(4,1fr);position:relative}
.nums div{padding-inline-start:6mm;border-inline-start:.25mm solid var(--hairD)}
.nums div:first-child{padding-inline-start:0;border:0}
.nums b{font-family:'Messiri',serif;font-size:31pt;line-height:1.05;color:var(--gold);display:block;direction:ltr;text-align:right}
.nums span{font-size:8.8pt;color:#C4C7CC}
.tl{position:relative;padding-inline-start:7mm}
.tl::before{content:'';position:absolute;top:2mm;bottom:2mm;right:1.4mm;width:.25mm;background:var(--hair)}
.tl .it{position:relative;margin-bottom:4.6mm}
.tl .it:last-child{margin-bottom:0}
.tl .it::before{content:'';position:absolute;right:-7mm;top:2.1mm;width:3mm;height:3mm;border-radius:50%%;background:var(--ivory);border:.45mm solid var(--tintL)}
.tl h3{font-size:12pt;font-weight:700}
.tl p{font-size:9.4pt;color:var(--soft);line-height:1.6}
.tl .tag{display:inline-block;font-size:7.6pt;color:var(--tintL);background:var(--wash);border-radius:99mm;padding:.2mm 2.6mm;margin-top:1mm}
.card{border:.25mm solid var(--hair);border-radius:2.6mm;padding:4.6mm 5mm;background:#fff}
.card h3{font-size:11.6pt;margin-bottom:1mm}
.card p{font-size:9pt;color:var(--soft);line-height:1.65}
.card .k{font-size:6.2pt;letter-spacing:.3em;color:var(--tintL);direction:ltr;display:block;text-align:right;margin-bottom:1.6mm;font-weight:500}
.card.top{border-top:.7mm solid var(--tintL)}
.chips{display:flex;flex-wrap:wrap;gap:2mm}
.chips span{border:.25mm solid var(--hair);border-radius:99mm;padding:.7mm 3.6mm;font-size:8.8pt;background:#fff}
.chips.solid span{background:var(--night);color:#ECEAE4;border-color:var(--night)}
.li{list-style:none}
.li li{position:relative;padding:1.7mm 5mm 1.7mm 0;border-bottom:.25mm solid var(--hair);font-size:9.6pt;line-height:1.6}
.li li:last-child{border:0}
.li li::before{content:'';position:absolute;right:0;top:4.2mm;width:1.8mm;height:1.8mm;background:var(--tintL);transform:rotate(45deg)}
.li li small{color:var(--soft);font-size:8.4pt}
.pub{display:grid;grid-template-columns:13mm 1fr;gap:4mm;padding:2.9mm 0;border-bottom:.25mm solid var(--hair);break-inside:avoid}
.pub:last-child{border:0}
.pub .y{font-family:'Messiri',serif;font-size:13pt;color:var(--tintL);direction:ltr;text-align:right;line-height:1.3}
.pub h3{font-family:'Taj';font-weight:500;font-size:9.5pt;line-height:1.55}
.pub h3.en{text-align:left;font-size:9pt}
.pub p{font-size:7.9pt;color:var(--soft);line-height:1.5}
.pub p.en,.pub p .en{text-align:left}
.shelf{display:grid;grid-template-columns:repeat(9,minmax(0,1fr));gap:3mm;align-items:start}
.shelf figure{text-align:center;min-width:0}
.shelf img{width:100%%;aspect-ratio:5/7;object-fit:cover;object-position:left center;border-radius:.7mm;border:.2mm solid rgba(21,22,26,.16);display:block}
.shelf figcaption{margin-top:2mm;font-size:6.1pt;line-height:1.45;color:var(--ink);overflow-wrap:break-word}
.shelf figcaption b{display:block;font-family:'Messiri',serif;font-weight:700;font-size:8pt;color:var(--tintL);direction:ltr;margin-bottom:.4mm}
.q{font-family:'Messiri',serif;font-size:20pt;line-height:1.5;color:#F4F1EA}
.q em{font-style:normal;color:var(--gold)}
.topic{display:grid;grid-template-columns:16mm 1fr;gap:5mm;align-items:start;padding:4.4mm 0;border-bottom:.25mm solid var(--hair)}
.topic:last-child{border:0}
.topic .n{font-family:'Messiri',serif;font-size:27pt;line-height:1;color:transparent;-webkit-text-stroke:.28mm var(--tintL);direction:ltr;text-align:right}
.topic h3{font-size:14pt}
.topic p{font-size:9.6pt;color:var(--soft)}
.row{display:grid;grid-template-columns:24mm 1fr 44mm;gap:4mm;padding:3mm 0;border-bottom:.25mm solid var(--hair);align-items:baseline}
.row:last-child{border:0}
.row .y{font-family:'Messiri',serif;font-size:13pt;color:var(--tintL);direction:ltr;text-align:right}
.row h3{font-family:'Taj';font-weight:500;font-size:10.2pt}
.row p{font-size:8.4pt;color:var(--soft)}
.row .ch{font-size:8.8pt;color:var(--ink);text-align:left}
.note{font-size:8.2pt;color:var(--soft);margin-top:3mm}

/* ---------- closing ---------- */
.end-wrap{position:absolute;inset:0;display:flex;flex-direction:column;justify-content:center;padding:0 24mm 0 60mm}
.end-wrap .caps{color:var(--tint)}
.end-wrap h2{font-size:46pt;line-height:1.2;color:#F4F1EA;margin:6mm 0 5mm}
.end-wrap h2 em{font-style:normal;color:var(--gold)}
.end-wrap p{font-size:12pt;color:#C4C7CC;max-width:105mm;line-height:1.9}
.end-box{margin-top:14mm;display:flex;gap:9mm;align-items:center}
.qr{width:38mm;height:38mm;background:#F4F1EA;border-radius:3mm;padding:3.6mm;flex:none;box-shadow:0 0 0 .3mm var(--gold),0 0 0 2mm rgba(214,183,143,.12)}
.qr svg{width:100%%;height:100%%;display:block}
.codes{display:flex;gap:9mm;margin-top:9mm}
.codes figure{text-align:center}
.codes figcaption{margin-top:3mm;font-size:8pt;color:#C4C7CC;line-height:1.5}
.codes figcaption b{display:block;font-weight:500;font-size:6.4pt;letter-spacing:.3em;color:var(--tint);direction:ltr}
.clip{width:54mm;height:54mm;background:url('%(CLIP)s') center/contain no-repeat}
.codes{align-items:flex-end}
.codes .qr{width:24mm;height:24mm;padding:2.4mm;border-radius:2mm;box-shadow:0 0 0 .25mm var(--gold)}
.end-box{margin-top:9mm !important}
.end-box dl{font-size:10pt;display:grid;grid-template-columns:auto auto;gap:0 10mm;justify-content:start}
.end-box dl div{min-width:0}
.end-box dl{font-size:10pt}
.end-box dt{font-size:6.4pt;letter-spacing:.3em;color:var(--tint);direction:ltr;text-align:right;margin-top:3.4mm;font-weight:500}
.end-box dt{margin-top:0 !important}
.end-box dd{color:#F4F1EA;font-size:11.4pt}
.end-ft{position:absolute;left:24mm;right:24mm;bottom:19mm;display:flex;justify-content:space-between;align-items:center;border-top:.25mm solid var(--hairD);padding-top:5mm;color:#9aa0a8;font-size:8pt}
.end-ft .logo{width:17mm;color:#ECEAE4}
""" % {'F': FONTS, 'CLIP': CLIP}

TITLES_EN = dict(re.findall(r"'([a-z0-9-]+)':\s*'((?:[^'\\]|\\.)*)'", (SITE / 'src/data-en.ts').read_text().split('paperTitlesEn')[1]))

# ---------------------------------------------------------------- building blocks
DOCS = {
    'general':  dict(file='Dr-Alfailakawi-Profile',  ar='الملف التعريفي',   en='PROFILE',          tint='#D6B78F', tintL='#8F5A28',
                     sub='نظرة واحدة على المسار: التعليم، والبحث، والتأليف، وصناعة المبادرات.'),
    'academic': dict(file='Dr-Alfailakawi-Academic-CV', ar='السيرة الأكاديمية', en='ACADEMIC CV',  tint='#9DBCD8', tintL='#3E5C78',
                     sub='المؤهلات، والخبرة الجامعية، والأبحاث المحكّمة، والمؤلفات، والعضويات.'),
    'training': dict(file='Dr-Alfailakawi-Training',  ar='الملف التدريبي',   en='TRAINING PROFILE', tint='#A9C7AE', tintL='#3F6B52',
                     sub='برامج تدريبية واستشارات تحوّل المعرفة الرقمية إلى مهارة تُمارَس في اليوم التالي.'),
    'media':    dict(file='Dr-Alfailakawi-Media-Kit', ar='الملف الإعلامي',   en='MEDIA KIT',        tint='#E0AE98', tintL='#9A4E34',
                     sub='كل ما يحتاجه المعدّ والمذيع: نبذة جاهزة، محاور حوار، وسجل الظهور.'),
}
ROLE = 'أستاذ تكنولوجيا التعليم والذكاء الاصطناعي<br>باحث · مؤلف · مستشار'
BIO = ('أكاديمي ومستشار متخصص في التحول الرقمي والذكاء الاصطناعي وتكنولوجيا التعليم، يجمع بين العمق الأكاديمي '
       'والخبرة التنفيذية في تصميم الحلول الرقمية وتطويرها. عمل مع جهات أكاديمية وحكومية ومؤسساتية، وشارك في لقاءات '
       'تلفزيونية وإذاعية ومؤتمرات دولية وإقليمية، مع تركيز على تحويل التقنية من فكرة مبهرة إلى أثر قابل للقياس في '
       'التعليم والإدارة والمجتمع.')

ROLE_EN = 'Professor of Educational Technology &amp; AI<br>Researcher · Author · Consultant'
LTR = '''
.cv-name,.cv-name .caps,.cv-stats b,.nums b,.card .k,.pub .y,.end-box dt{text-align:left}
.cv-name h1 b{font-size:39pt}.cv-name h1{font-size:24pt}.cv-name .quote{font-size:14.5pt}
.cv-name .caps{direction:rtl}
.tl::before{right:auto;left:1.4mm}.tl .it::before{right:auto;left:-7mm}
.li li{padding:1.7mm 0 1.7mm 5mm}.tight .li li{padding:1.25mm 0 1.25mm 5mm}.li li::before{right:auto;left:0}
.light .edge{right:auto;left:0}
.sec-h h2{font-size:17pt}.cols2 .sec-h h2{font-size:14.5pt}
.shelf figcaption{font-size:5.9pt;line-height:1.35}
.tl .it{margin-bottom:3.2mm}.lead{font-size:10.6pt;line-height:1.7}.chips{gap:1.6mm}
'''
def cover(d, no, stats):
    en = d.get('lang') == 'en'
    st = ''.join(f'<div><b>{v}</b><span>{e(k)}</span></div>' for v, k in stats)
    return f'''<section class="page dark">
  <div style="position:absolute;left:-88mm;top:-41mm;width:300mm;height:300mm">{fingerprint(tint=d['tint'])}</div>
  <div class="scrim"></div><div class="frame"></div>
  <div class="cv-top"><span class="logo">{logo_svg}</span><span class="caps">{d['en']} &nbsp;·&nbsp; 2026</span></div>
  <div class="arch-line"></div>
  <div class="arch"><img src="{PORTRAIT}" alt=""></div>
  <div class="cv-name">
    {'<span class="caps" style="letter-spacing:0;font-size:9pt">د. أحمد حسين الفيلكاوي</span><h1>Dr. Ahmad H.<b>Alfailakawi</b></h1>' if en else '<span class="caps">Dr. Ahmad H. Alfailakawi</span><h1>د. أحمد حسين<b>الفيلكاوي</b></h1>'}
    <div class="role">{ROLE_EN if en else ROLE}</div>
    <div class="rule"></div>
    <div class="quote">{'I keep the human<br>at the <em>heart of the machine.</em>' if en else 'أُبقي الإنسانَ<br>في <em>قلب الآلة.</em>'}</div>
  </div>
  <div class="cv-kind"><div><h2>{d['ar']}</h2><p>{d['sub']}</p></div><span class="no">{no}</span></div>
  <div class="cv-stats">{st}</div>
</section>'''

class Doc:
    def __init__(self, key):
        self.d = DOCS[key]; self.en = self.d.get('lang') == 'en'; self.pages = []; self.n = 1; self.sn = 0
    def cover(self, no, stats):
        self.pages.append(cover(self.d, no, stats))
    def sec(self, title, en, body, style=''):
        self.sn += 1
        return f'''<div class="sec" style="{style}"><div class="sec-h"><span class="n">{self.sn}</span><h2>{title}</h2><span class="caps">{en}</span></div>{body}</div>'''
    def page(self, body):
        self.n += 1
        self.pages.append(f'''<section class="page light"><span class="edge"></span>
  <div class="hd"><div class="who"><span class="logo">{logo_svg}</span><span>{'Dr. Ahmad H. Alfailakawi' if self.en else 'د. أحمد حسين الفيلكاوي'} &nbsp;·&nbsp; {self.d['ar']}</span></div><span class="pg">{self.n:02d}</span></div>
  {body}
  <div class="ft"><span>dr-alfailakawi.com</span><span class="caps">{self.d['en']} · 2026</span></div>
</section>''')
    def end(self, head, text, others):
        L = (lambda ar, en: en if self.en else ar)
        al = 'left' if self.en else 'right'
        self.pages.append(f'''<section class="page dark">
  <div style="position:absolute;left:-190mm;top:-17mm;width:330mm;height:330mm">{fingerprint(tint=self.d['tint'], faint=.15, seed=11)}</div>
  <div class="scrim end"></div><div class="frame"></div>
  <div class="end-wrap">
    <span class="caps" style="text-align:{al};display:block">Let's talk</span>
    <h2>{head}</h2>
    <p>{text}</p>
    <div class="codes">
      <figure><div class="clip"></div><figcaption><b>APP CLIP · IPHONE</b>{L('وجّه كاميرا iPhone نحو الرمز','Point your iPhone camera at the code')}</figcaption></figure>
      <figure><div class="qr">{qr(CARD_URL)}</div><figcaption><b>QR</b>{L('لبقية الأجهزة','For all other devices')}</figcaption></figure>
    </div>
    <div class="end-box">
      <dl>
        <div><dt>DIGITAL CARD</dt><dd class="en" style="text-align:{al};display:block">dr-alfailakawi.com/card</dd></div>
        <div><dt>EMAIL</dt><dd class="en" style="text-align:{al};display:block">Ah.Alfailakawi@paaet.edu.kw</dd></div>
        <div style="grid-column:1/-1"><dt style="margin-top:3.4mm">ALSO AVAILABLE</dt><dd style="font-size:10pt;color:#C4C7CC">{others}</dd></div>
      </dl>
    </div>
  </div>
  <div class="end-ft"><span class="logo">{logo_svg}</span><span>{L('امسح الرمز لحفظ جهة الاتصال وحجز لقاء','Scan to save the contact and book a meeting')}</span></div>
</section>''')
    def html(self):
        return f'''<!doctype html><html lang="{'en' if self.en else 'ar'}" dir="{'ltr' if self.en else 'rtl'}"><head><meta charset="utf-8"><title>{'Dr. Ahmad H. Alfailakawi' if self.en else 'د. أحمد حسين الفيلكاوي'} — {self.d['ar']}</title>
<style>{CSS}{LTR if self.en else ''}body{{--tint:{self.d['tint']};--tintL:{self.d['tintL']}}}</style></head><body>{''.join(self.pages)}</body></html>'''

def nums(items):
    return '<div class="band"><div style="position:absolute;left:-40mm;top:-55mm;width:150mm;height:150mm;opacity:.28">' + fingerprint(faint=.2, seed=3) + '</div><div class="nums">' + ''.join(f'<div><b>{v}</b><span>{e(k)}</span></div>' for v, k in items) + '</div></div>'
def ul(items):
    return '<ul class="li">' + ''.join(f'<li>{i}</li>' for i in items) + '</ul>'
def chips(items, cls=''):
    return f'<div class="chips {cls}">' + ''.join(f'<span>{e(i)}</span>' for i in items) + '</div>'
def cards(items, cols=2, top=True):
    return f'<div class="cols{cols}">' + ''.join(f'<div class="card {"top" if top else ""}"><span class="k">{k}</span><h3>{t}</h3><p>{p}</p></div>' for k, t, p in items) + '</div>'
SHORT = {'encyclopedia': 'موسوعة تكنولوجيا التعليم', 'teaching': 'مناهج وطرق التدريس', 'mega-data': 'حوكمة الذكاء الاصطناعي والبيانات الضخمة',
         'handy-tech': 'تكنولوجيا ذوي الاحتياجات الخاصة', 'smart-school': 'المدارس الذكية', 'virtual-world': 'العالم الافتراضي',
         'kids-tech': 'الطفل والتكنولوجيا', 'gamification': 'التلعيب وعالم الألعاب', 'digital-education': 'التعليم ومتطلبات العصر'}
SHORT_EN = {'encyclopedia': 'Encyclopedia of Educational Technology', 'teaching': 'Curricula and Teaching Methods', 'mega-data': 'AI Governance and Big Data',
            'handy-tech': 'Technology for People with Special Needs', 'smart-school': 'Smart Schools', 'virtual-world': 'The Virtual World',
            'kids-tech': 'Children and Technology', 'gamification': 'Gamification and the World of Games', 'digital-education': 'Education and the Demands of the Age'}
JOURNAL_EN = {'faculty-attitudes-edtech': 'Journal of Educational Sciences, Faculty of Graduate Studies for Education, Cairo University · 2017 · in Arabic',
              'multimedia-higher-education': 'The Educational Journal, Kuwait University · Vol. 31, No. 123 · 2017 · pp. 61–99 · in Arabic',
              'web-navigation-learning-skills': 'Journal of Education, Al-Azhar University · Vol. 37, No. 177, Part 2 · 2018 · pp. 845–886 · in Arabic',
              'elearning-research-skills': 'Journal of the Faculty of Education, Alexandria University · Vol. 28, No. 5 · 2018 · pp. 349–371 · in Arabic'}
def shelf(en=False):
    names = SHORT_EN if en else SHORT
    return '<div class="shelf">' + ''.join(f'<figure><img src="{cover_uri(b["cover"])}"><figcaption><b>{b["year"]}</b>{e(names.get(b["slug"], b["title"]))}</figcaption></figure>' for b in books) + '</div>'
def pubs(items, en=False):
    out = []
    for p in items:
        if en:
            p = dict(p, title=TITLES_EN.get(p['slug'], p['title']).replace("\\'", "'"), journal=JOURNAL_EN.get(p['slug'], p['journal']))
        latin = not re.search(r'[؀-ۿ]', p['title'])
        title = f'<h3 class="en">{e(p["title"])}</h3>' if latin else f'<h3>{e(p["title"])}</h3>'
        jl = not re.search(r'[؀-ۿ]', p['journal'].replace('،', ''))
        j = e(p['journal'].replace('،', ','))  if jl else e(p['journal'])
        doi = f' · DOI {e(p["doi"])}' if p['doi'] else ''
        meta = f'<p class="en" style="display:block">{j}{doi}</p>' if jl else f'<p>{j}<span class="en">{doi}</span></p>'
        out.append(f'<div class="pub"><span class="y">{p["year"]}</span><div>{title}{meta}</div></div>')
    return ''.join(out)

EDU = '''<div class="tl">
 <div class="it"><h3>دكتوراه الفلسفة في التربية — تكنولوجيا التعليم</h3><p>جامعة شمال كولورادو، غريلي، الولايات المتحدة</p><span class="tag">امتياز مع مرتبة الشرف</span></div>
 <div class="it"><h3>ماجستير في تكنولوجيا التعليم</h3><p>جامعة شمال كولورادو، الولايات المتحدة</p><span class="tag">امتياز مع مرتبة الشرف</span></div>
 <div class="it"><h3>بكالوريوس التربية في تكنولوجيا التعليم</h3><p>الهيئة العامة للتعليم التطبيقي والتدريب، الكويت</p><span class="tag">امتياز مع مرتبة الشرف</span></div>
</div>'''
ROLES = '''<div class="tl">
 <div class="it"><h3>أستاذ مشارك</h3><p>كلية التربية الأساسية · الهيئة العامة للتعليم التطبيقي والتدريب · منذ يناير 2020</p></div>
 <div class="it"><h3>أستاذ منتدب</h3><p>كلية التربية · جامعة الكويت</p></div>
 <div class="it"><h3>خبير ومستشار مكتب الوزير</h3><p>وزارة الإعلام</p></div>
 <div class="it"><h3>مستشار</h3><p>المجلس الوطني للثقافة والفنون والآداب · مكتبة الكويت الوطنية</p></div>
 <div class="it"><h3>خبير ومستشار · المشرف العام لبرنامج «مثمر» الوطني</h3><p>الهيئة العامة للشباب</p></div>
</div>'''
INNOV = [
 ('AUTHOR', 'موسوعة تكنولوجيا التعليم', 'عمل مرجعي من 696 صفحة، كتاب ورقي تفاعلي يجمع المحتوى العلمي بالتقنية الحديثة.'),
 ('PRODUCT', 'نظام الحضور الذكي E-Attendance', 'تطبيق عربي لتسجيل حضور الطلبة برمز QR، متاح على متجري Apple و Google.'),
 ('PLATFORM', 'نظام الجداول الدراسية', 'منصة لإعداد الجدول الدراسي للكليات والأقسام العلمية، بالاشتراك مع د. عبدالعزيز العنزي.'),
 ('INITIATIVE', 'برنامج «مثمر» الوطني', 'الإشراف العام على البرنامج في الهيئة العامة للشباب، وعضوية اللجنة العليا للمبادرات.'),
]
ENTITIES = ['وزارة الإعلام', 'المجلس الوطني للثقافة والفنون والآداب', 'مكتبة الكويت الوطنية', 'الهيئة العامة للشباب',
            'الشركة الكويتية للاستثمار', 'بنك الكويت المركزي', 'غرفة التجارة والصناعة', 'جامعة الكويت', 'أكاديمية الصنّاع']
COUNTRIES = ['الكويت', 'الإمارات', 'قطر', 'السعودية', 'عُمان', 'إيطاليا', 'ألمانيا', 'ماليزيا', 'تركيا', 'الولايات المتحدة']
OTHERS = lambda me: ' · '.join(v['ar'] for k, v in DOCS.items() if k != me)

# ================================================================ 1) GENERAL
g = Doc('general')
g.cover('01', [(N_BOOK, 'كتب منشورة'), (N_PAPER, 'بحثاً محكَّماً'), (N_ART, 'مقالاً فكرياً'), (N_CERT, 'شهادة ودورة')])
g.page(
  g.sec('من أنا', 'ABOUT', f'<p class="lead">{BIO}</p>') +
  f'<div class="sec" style="margin-top:7mm">{nums([(N_BOOK,"كتب منشورة"),(N_PAPER,"بحثاً محكَّماً"),(N_ART,"مقالاً منذ 2016"),("10","دول حاضر ودرّب فيها")])}</div>' +
  '<div class="cols2" style="margin-top:1mm">' + g.sec('المؤهلات', 'EDUCATION', EDU) + g.sec('المواقع الحالية', 'ROLES', ROLES) + '</div>' +
  '<div class="band" style="margin-top:9mm;padding:9mm 10mm"><span class="caps" style="color:var(--gold);display:block;text-align:right;margin-bottom:3mm">Conviction</span><div class="q">علمٌ يُفهَم، تقنيةٌ تُدار، <em>أثرٌ يُقاس.</em></div></div>'
)
g.page(
  g.sec('أعمال صنعت أثراً', 'SELECTED WORK', cards(INNOV)) +
  g.sec('المؤلفات', 'NINE BOOKS', shelf()) +
  g.sec('جهات عمل معها', 'WORKED WITH', chips(ENTITIES)) +
  g.sec('حاضر ودرّب في', 'SPOKE IN', chips(COUNTRIES, 'solid'))
)
g.end('لنحوّل المعرفة<br>إلى <em>أثر.</em>', 'للاستشارات، والتدريب، والمحاضرات، واللقاءات الإعلامية: البطاقة الرقمية تجمع كل قنوات التواصل وحجز المواعيد.', OTHERS('general'))

# ================================================================ 2) ACADEMIC
a = Doc('academic')
a.cover('02', [(N_PAPER, 'بحثاً محكَّماً'), (N_BOOK, 'كتب منشورة'), ('8', 'عضويات دولية'), ('8', 'مؤتمرات دولية وإقليمية')])
THESIS = '''<div class="card top" style="margin-top:5mm"><span class="k">DOCTORAL DISSERTATION</span>
<h3 class="en" style="font-family:'Taj';font-weight:500;font-size:10.4pt;text-align:left;display:block;line-height:1.6">Education Management and Design System: Use of Internet-based Social Learning Network as a Tool to Support High School Teaching Staff in Kuwait</h3>
<p>أطروحة الدكتوراه · جامعة شمال كولورادو</p></div>'''
a.page(
  a.sec('الملخص الأكاديمي', 'SUMMARY', '<p class="lead">أستاذ مشارك في تكنولوجيا التعليم بكلية التربية الأساسية، وأستاذ منتدب في كلية التربية بجامعة الكويت. تتركز أبحاثه في <b>أنظمة إدارة التعلم، والجامعات الذكية، والواقع المعزز، والذكاء الاصطناعي في التعليم</b>، وله تسعة كتب في تكنولوجيا التعليم ومستحدثاتها.</p>') +
  '<div class="cols2">' + a.sec('المؤهلات العلمية', 'EDUCATION', EDU + THESIS) +
  a.sec('الخبرة الأكاديمية', 'ACADEMIC POSTS', '''<div class="tl">
   <div class="it"><h3>أستاذ مشارك</h3><p>كلية التربية الأساسية · الهيئة العامة للتعليم التطبيقي والتدريب</p><span class="tag">يناير 2020 – الآن</span></div>
   <div class="it"><h3>أستاذ مساعد</h3><p>كلية التربية الأساسية · الهيئة العامة للتعليم التطبيقي والتدريب</p><span class="tag">حتى يناير 2020</span></div>
   <div class="it"><h3>أستاذ منتدب</h3><p>كلية التربية · جامعة الكويت</p></div>
   <div class="it"><h3>مبتعث لدراسة الماجستير والدكتوراه</h3><p>بعثة الهيئة العامة للتعليم التطبيقي والتدريب</p></div>
  </div>''') + '</div>' +
  a.sec('مجالات البحث', 'RESEARCH INTERESTS', chips(['أنظمة إدارة التعلم LMS', 'الجامعات الذكية', 'الذكاء الاصطناعي في التعليم', 'الواقع المعزز والافتراضي', 'التعلم الإلكتروني والمدمج', 'الحوسبة السحابية', 'تكنولوجيا ذوي الاحتياجات الخاصة', 'كفايات أعضاء هيئة التدريس']))
)
half = 9
a.page(a.sec('الأبحاث المحكّمة', f'PEER-REVIEWED · {N_PAPER}', pubs(papers[:half])))
a.page(
  a.sec('الأبحاث المحكّمة — تتمة', 'CONTINUED', pubs(papers[half:])) +
  a.sec('المؤلفات', f'{N_BOOK} BOOKS', shelf() + '<p class="note">جميع المؤلفات بالاشتراك مع د. عبدالعزيز دخيل العنزي. الموسوعة: الطبعة الأولى 2016، 696 صفحة، ردمك 978-99966-1-281-7.</p>')
)
COMMS = ['عضو اللجنة العليا للتحول الرقمي — الهيئة العامة للتعليم التطبيقي والتدريب', 'مقرر لجنة تطوير البرامج والمناهج — قسم تكنولوجيا التعليم',
         'عضو لجنة البحوث — كلية التربية الأساسية', 'عضو لجنة ضبط الجودة والاعتماد الأكاديمي', 'عضو لجنة البعثات — قسم تكنولوجيا التعليم',
         'عضو لجنة البحث العلمي — قسم تكنولوجيا التعليم', 'عضو لجنة الجدول وسير الامتحانات', 'محكّم أبحاث ودراسات أكاديمية · محكّم في مسابقة Heading Global',
         'عضو رابطة أعضاء هيئة التدريس · جمعية المعلمين الكويتية · جمعية الصحفيين الكويتية']
MEMB = ['الجمعية الدولية لتكنولوجيا التعليم <small class="en">ISTE</small>', 'جمعية الاتصالات التربوية والتكنولوجيا <small class="en">AECT</small>',
        '<span class="en">Golden Key International Honour Society</span>', '<span class="en">Pi Lambda Theta</span> <small>الأكثر انتقائية في التربية</small>',
        'جمعية التعليم عن بُعد الأمريكية <small class="en">USDLA</small>', 'رابطة أمريكا الشمالية للتربية البيئية <small class="en">NAAEE</small>',
        'مركز مايكروسوفت للمعلمين <small class="en">MIE</small>', 'رابطة القيادة التربوية <small class="en">ALE</small>']
CONF = [('المؤتمر الدولي للتعليم عن بعد والتعلّم الافتراضي', 'ميلانو، إيطاليا'), ('مؤتمر المجتمعات والتكنولوجيا C&T', 'ميونخ، ألمانيا'),
        ('التكنولوجيا في عالم التعليم', 'كوالالمبور، ماليزيا'), ('كيف يمكن للتكنولوجيا أن تخدم العملية التعليمية', 'دبي، الإمارات'),
        ('التكنولوجيا في الاقتصاد والمؤسسات', 'إسطنبول، تركيا'), ('Maker Faire Kuwait — كلمة رئيسية', 'الكويت'),
        ('Mini Maker Faire Dubai — كلمة رئيسية', 'دبي، الإمارات'), ('مؤتمر جامعة قطر — كلمة رئيسية', 'الدوحة، قطر')]
a.page('<div class="tight">' +
  '<div class="cols2">' + a.sec('اللجان والتحكيم', 'SERVICE', ul(COMMS)) + a.sec('العضويات الدولية', 'MEMBERSHIPS', ul(MEMB)) + '</div>' +
  a.sec('المؤتمرات والزيارات العلمية', 'CONFERENCES', '<div class="cols2" style="gap:0 8mm">' + ul([f'{e(t)} <small>· {e(p)}</small>' for t, p in CONF[:4]]) + ul([f'{e(t)} <small>· {e(p)}</small>' for t, p in CONF[4:]]) + '</div>') +
  a.sec('التطوير المهني', f'{N_CERT} CERTIFICATES', cards([
     ('MICROSOFT', 'Microsoft Innovative Educator', 'مدرّب معتمد MIE Trainer، ومسارات 21CLD و Teams و Office 365 و Minecraft Education كاملة.'),
     ('STEM', 'STEM والبرمجة التعليمية', 'مستويات STEM الثلاثة، LEGO MINDSTORMS EV3، إنترنت الأشياء، التصنيع الرقمي التعليمي.'),
     ('LEARNING', 'التعليم الذكي والتلعيب', 'تطبيقات التعليم الذكي (جامعة حمدان)، أدوات التلعيب التعليمية، التعليم عن بُعد.'),
  ], cols=3) + f'<p class="note">القائمة الكاملة ({N_CERT} شهادة ودورة) منشورة على dr-alfailakawi.com/cv</p>') + '</div>'
)
a.end('بحثٌ يخدم<br><em>قاعة الدرس.</em>', 'للتعاون البحثي، والتحكيم، والإشراف، والدعوات الأكاديمية: البطاقة الرقمية تجمع Google Scholar و ORCID وكل قنوات التواصل.', OTHERS('academic'))

# ================================================================ 2b) ACADEMIC — ENGLISH
DOCS['academic-en'] = dict(file='Dr-Alfailakawi-Academic-CV-EN', ar='Academic CV', en='ACADEMIC CV', tint='#9DBCD8', tintL='#3E5C78', lang='en',
                           sub='Qualifications, university experience, peer-reviewed research, books and memberships.')
ae = Doc('academic-en')
ae.cover('02', [(N_PAPER, 'peer-reviewed papers'), (N_BOOK, 'published books'), ('8', 'international memberships'), ('8', 'international & regional conferences')])
tl = lambda items: '<div class="tl">' + ''.join(f'<div class="it"><h3>{h}</h3><p>{p}</p>' + (f'<span class="tag">{g}</span>' if g else '') + '</div>' for h, p, g in items) + '</div>'
ae.page(
  ae.sec('Academic Summary', 'SUMMARY', '<p class="lead">Associate Professor of Educational Technology at the College of Basic Education (PAAET) and Visiting Professor at the College of Education, Kuwait University. His research centres on <b>learning management systems, smart universities, augmented reality and artificial intelligence in education</b>. He has co-authored nine books on educational technology and its future, and served on the Higher Committee for Digital Transformation at PAAET.</p>') +
  '<div class="cols2">' + ae.sec('Education', 'EDUCATION', tl([
     ('Ph.D. in Education — Educational Technology', 'University of Northern Colorado, Greeley, USA', 'Highest distinction and honors'),
     ('M.A. in Educational Technology', 'University of Northern Colorado, USA', 'Highest distinction and honors'),
     ('B.Ed. in Educational Technology', 'PAAET, Kuwait', 'Highest distinction and honors')]) +
     """<div class="card top" style="margin-top:5mm"><span class="k">DOCTORAL DISSERTATION</span>
<h3 style="font-family:'Taj';font-weight:500;font-size:10.2pt;line-height:1.6">Education Management and Design System: Use of Internet-based Social Learning Network as a Tool to Support High School Teaching Staff in Kuwait</h3>
<p>University of Northern Colorado</p></div>""") +
  ae.sec('Academic Posts', 'ACADEMIC POSTS', tl([
     ('Associate Professor', 'College of Basic Education · PAAET', 'January 2020 – present'),
     ('Assistant Professor', 'College of Basic Education · PAAET', 'Until January 2020'),
     ('Visiting Professor', 'College of Education · Kuwait University', ''),
     ('Scholarship for M.A. and Ph.D. studies', 'Sponsored by PAAET', '')])) + '</div>' +
  ae.sec('Research Interests', 'RESEARCH INTERESTS', chips(['Learning management systems (LMS)', 'Smart universities', 'AI in education', 'Augmented & virtual reality', 'E-learning and blended learning', 'Cloud computing', 'Assistive technology for special needs', 'Faculty competencies']))
)
ae.page(ae.sec('Peer-Reviewed Research', f'PEER-REVIEWED · {N_PAPER}', pubs(papers[:half], en=True)))
ae.page(
  ae.sec('Peer-Reviewed Research — continued', 'CONTINUED', pubs(papers[half:], en=True)) +
  ae.sec('Books', f'{N_BOOK} BOOKS', shelf(en=True) + '<p class="note">All books are published in Arabic and co-authored with Dr. Abdulaziz D. Alenezi; titles are given here in translation. Encyclopedia: first edition 2016, 696 pages, ISBN 978-99966-1-281-7.</p>')
)
ae.page('<div class="tight">' +
  '<div class="cols2">' + ae.sec('Committees & Reviewing', 'SERVICE', ul([
     'Higher Committee for Digital Transformation, PAAET', 'Rapporteur, Curriculum Development Committee',
     'Research Committee, College of Basic Education', 'Quality Assurance &amp; Accreditation Committee', 'Scholarships Committee, Ed. Tech. Department',
     'Scientific Research Committee, Ed. Tech. Department', 'Scheduling and Examinations Committee', 'Research reviewer · Judge, Heading Global',
     'Faculty Association · Kuwait Teachers Society · Kuwait Journalists Association'])) +
  ae.sec('International Memberships', 'MEMBERSHIPS', ul([
     'International Society for Technology in Education <small>ISTE</small>', 'Association for Educational Communications and Technology <small>AECT</small>',
     'Golden Key International Honour Society', 'Pi Lambda Theta <small>education’s most selective honor society</small>',
     'United States Distance Learning Association <small>USDLA</small>', 'North American Association for Environmental Education <small>NAAEE</small>',
     'Microsoft Innovative Educator <small>MIE</small>', 'Association for Leadership in Education <small>ALE</small>'])) + '</div>' +
  ae.sec('Conferences & Scientific Visits', 'CONFERENCES', (lambda C: '<div class="cols2" style="gap:0 8mm">' + ul([f'{e(a_)} <small>· {e(b_)}</small>' for a_, b_ in C[:4]]) + ul([f'{e(a_)} <small>· {e(b_)}</small>' for a_, b_ in C[4:]]) + '</div>')([
     ('Intl. Conference on Distance Education & Virtual Learning', 'Milan'), ('Communities and Technologies (C&T)', 'Munich, Germany'),
     ('Technology in the World of Education', 'Kuala Lumpur, Malaysia'), ('How Technology Can Serve the Educational Process', 'Dubai, UAE'),
     ('Technology in the Economy and Institutions', 'Istanbul, Türkiye'), ('Maker Faire Kuwait — keynote', 'Kuwait'),
     ('Mini Maker Faire Dubai — keynote', 'Dubai, UAE'), ('Qatar University Conference — keynote', 'Doha, Qatar')])) +
  ae.sec('Professional Development', f'{N_CERT} CERTIFICATES', cards([
     ('MICROSOFT', 'Microsoft Innovative Educator', 'Certified MIE Trainer; 21CLD, Teams, Office 365 and Minecraft Education tracks.'),
     ('STEM', 'STEM & Educational Coding', 'Three STEM levels, LEGO MINDSTORMS EV3, IoT and digital fabrication.'),
     ('LEARNING', 'Smart Learning & Gamification', 'Smart learning applications (Hamdan University), gamification tools, distance teaching.'),
  ], cols=3) + f'<p class="note">The full list ({N_CERT} certificates and courses) is published at dr-alfailakawi.com/cv</p>') + '</div>'
)
ae.end('Research that serves<br><em>the classroom.</em>', 'For research collaboration, peer review, supervision and academic invitations: the digital card brings together Google Scholar, ORCID and every contact channel.', 'Arabic edition of this CV · Profile · Training Profile · Media Kit')

# ================================================================ 3) TRAINING
t = Doc('training')
t.cover('03', [('18+', 'ورشة وبرنامجاً موثّقاً'), ('5', 'دول قدّم فيها'), ('10', 'برامج جاهزة'), (N_CERT, 'شهادة مهنية')])
TRACKS = [
 ('TRACK 01', 'الذكاء الاصطناعي والتعليم الرقمي', ['الذكاء الاصطناعي وتطبيقاته العملية في التعليم والإدارة', 'تكنو تعليم: التعليم الذكي والتقنيات الحديثة', 'التصحيح الإلكتروني الذكي', 'أدوات Google للاحتراف والإنتاجية']),
 ('TRACK 02', 'القيادة والتخطيط المؤسسي', ['التخطيط الاستراتيجي الحديث للمؤسسات', 'التخطيط التشغيلي وتحويله إلى واقع', 'بناء فرق العمل عالية الأداء']),
 ('TRACK 03', 'التأثير والتواصل', ['الاتصال والتواصل الفعّال والتأثير', 'العروض التقديمية المؤثرة باحتراف']),
 ('TRACK 04', 'الأسرة والمجتمع الرقمي', ['التكنولوجيا الأسرية وبناء الوعي الرقمي']),
]
t.page('<div class="tight">' +
  t.sec('المدرّب', 'THE TRAINER', '<p class="lead">أستاذ جامعي يدرّب بعقل الباحث وخبرة المستشار: <b>مدرّب معتمد من Microsoft (MIE Trainer)</b>، ومدرّب ومستشار في أكاديمية الصنّاع، قدّم برامجه لجهات حكومية ومصرفية وتعليمية داخل الكويت وخارجها. كل برنامج يُبنى على حاجة الجهة ويُختم بتطبيق عملي قابل للقياس.</p>') +
  f'<div class="sec" style="margin-top:7mm">{nums([("18+","ورشة وبرنامجاً موثّقاً"),("5","دول"),("10","برامج جاهزة للتنفيذ"),("6","مجالات استشارية")])}</div>' +
  t.sec('جهات درّب لديها', 'CLIENTS', chips(['بنك الكويت المركزي', 'غرفة التجارة والصناعة', 'وزارة الشباب', 'الهيئة العامة للشباب', 'الدورة التأسيسية لإعداد المذيعين', 'ملتقى ديسكفري', 'أكاديمية الصنّاع', 'مدارس ومؤسسات تعليمية'])) +
  t.sec('أين قدّم برامجه', 'DELIVERED IN', chips(['الكويت', 'السعودية', 'عُمان', 'ماليزيا · كوالالمبور', 'الولايات المتحدة · كالامازو'], 'solid')) +
  t.sec('مجالات الاستشارة', 'CONSULTING', cards([
     ('01', 'التحول الرقمي في التعليم', 'من المبادرات المتفرقة إلى نموذج تشغيل ونتائج تُقاس.'),
     ('02', 'تصميم التعلم الذكي', 'بناء خبرات تعلّم رقمية ومدمجة حول المتعلم.'),
     ('03', 'إعداد القيادات التربوية الرقمية', 'تمكين القيادات من القرار المبني على البيانات.'),
     ('04', 'تطوير أعضاء هيئة التدريس والمعلمين', 'كفايات التعليم الإلكتروني والتقويم الحديث.'),
     ('05', 'التعليم عن بُعد والتعليم المدمج', 'تصميم المقررات وإدارة المنصات التعليمية.'),
     ('06', 'التلعيب Gamification', 'دمج آليات اللعب في التعلّم والتدريب.'),
  ], cols=3, top=False)) + '</div>'
)
t.page('<div class="tight">' +
  t.sec('البرامج التدريبية', 'PROGRAMS', '<div class="cols2">' + ''.join(
      f'<div class="card top"><span class="k">{k}</span><h3 style="font-size:14pt;margin-bottom:2.4mm">{e(name)}</h3>{ul([e(i) for i in items])}</div>' for k, name, items in TRACKS) + '</div>'
      + '<p class="note">تُصمَّم مدة كل برنامج ومحتواه التفصيلي حسب الفئة المستهدفة وحاجة الجهة.</p>') +
  t.sec('سجل الورش والمحاضرات', 'TRACK RECORD', (lambda R: '<div class="cols2" style="gap:0 8mm">' + ul([f'{e(x)} <small>· {e(y)}</small>' for x, y in R[:7]]) + ul([f'{e(x)} <small>· {e(y)}</small>' for x, y in R[7:]]) + '</div>')([
        ('العمل الجماعي الإبداعي', 'بنك الكويت المركزي'), ('التسويق التكنولوجي', 'غرفة التجارة والصناعة'),
        ('تكنولوجيا التعليم', 'وزارة الشباب'), ('روح الفريق الواحد', 'الدورة التأسيسية لإعداد المذيعين'),
        ('التكنولوجيا الأسرية', 'ملتقى ديسكفري الثاني'), ('المهارات تدمّر العقل', 'عُمان'),
        ('أوقفوا التعلم عن بعد حالاً', 'الكويت'), ('مهارات الاتصال', 'الكويت · كوالالمبور'),
        ('صنع القرار', 'الكويت · السعودية'), ('مهارات إدارة الوقت', 'الكويت · السعودية'),
        ('مهارات العمل الجماعي', 'الكويت · كالامازو'), ('مهارات التخطيط الاستراتيجي', 'الكويت'),
        ('فن كتابة التقارير وإدارة المؤسسات', 'الكويت'), ('برنامج التصحيح الآلي ZipGrade', 'الكويت'),
      ])) + '</div>'
)
t.end('برنامجٌ يُبنى<br><em>على حاجتكم.</em>', 'لطلب برنامج تدريبي أو استشارة: امسح الرمز لحجز لقاء تعريفي، ويصلكم بعده مقترح مفصّل بالمحاور والمدة والمخرجات.', OTHERS('training'))

# ================================================================ 3b) TRAINING — ENGLISH
DOCS['training-en'] = dict(file='Dr-Alfailakawi-Training-EN', ar='Training Profile', en='TRAINING PROFILE', tint='#A9C7AE', tintL='#3F6B52', lang='en',
                           sub='Training programs and consulting that turn digital knowledge into a skill people use the very next day.')
te = Doc('training-en')
te.cover('03', [('18+', 'documented workshops & programs'), ('5', 'countries delivered in'), ('10', 'ready-to-run programs'), (N_CERT, 'professional certificates')])
TRACKS_EN = [
 ('TRACK 01', 'AI & Digital Productivity', ['Artificial intelligence and its practical uses in learning and administration', 'Smart learning and emerging technologies', 'Smart electronic assessment and grading', 'Google tools for professional productivity']),
 ('TRACK 02', 'Leadership & Institutional Planning', ['Modern strategic planning for organizations', 'Operational planning: from plan to practice', 'Building high-performance teams']),
 ('TRACK 03', 'Influence & Communication', ['Effective communication and influence', 'High-impact professional presentations']),
 ('TRACK 04', 'Family & the Digital Society', ['Family technology and digital awareness']),
]
te.page('<div class="tight">' +
  te.sec('The Trainer', 'THE TRAINER', '<p class="lead">A university professor who trains with a researcher’s rigour and a consultant’s practicality: <b>Microsoft Certified Innovative Educator Trainer (MIE Trainer)</b>, and trainer and consultant at Makers Academy. He has delivered programs for government, banking and educational institutions in Kuwait and abroad, including the Central Bank of Kuwait. Every program is built around the client’s need and closes with measurable, hands-on application.</p>') +
  f'<div class="sec" style="margin-top:4mm">{nums([("18+","documented workshops"),("5","countries"),("10","ready-to-run programs"),("6","consulting areas")])}</div>' +
  te.sec('Clients', 'CLIENTS', chips(['Central Bank of Kuwait', 'Kuwait Chamber of Commerce & Industry', 'Ministry of Youth', 'Public Authority for Youth', 'Foundation Course for Broadcasters', 'Discovery Forum', 'Makers Academy', 'Schools & educational institutions'])) +
  te.sec('Delivered in', 'DELIVERED IN', chips(['Kuwait', 'Saudi Arabia', 'Oman', 'Malaysia · Kuala Lumpur', 'USA · Kalamazoo'], 'solid')) +
  te.sec('Consulting', 'CONSULTING', cards([
     ('01', 'Digital transformation in learning', 'From scattered initiatives to measurable results.'),
     ('02', 'Smart learning design', 'Digital and blended learning built around the learner.'),
     ('03', 'Digital leadership development', 'Leaders ready for data-informed decisions.'),
     ('04', 'Faculty and trainer development', 'E-learning skills and modern assessment.'),
     ('05', 'Distance and blended learning', 'Course design and platform management.'),
     ('06', 'Gamification', 'Game mechanics in learning and training.'),
  ], cols=3, top=False)) + '</div>'
)
te.page('<div class="tight">' +
  te.sec('Training Programs', 'PROGRAMS', '<div class="cols2">' + ''.join(
      f'<div class="card top"><span class="k">{k}</span><h3 style="font-size:13pt;margin-bottom:2.4mm">{e(name)}</h3>{ul([e(i) for i in items])}</div>' for k, name, items in TRACKS_EN) + '</div>'
      + '<p class="note">Duration and detailed content of each program are tailored to the target audience and the client’s needs. All programs are delivered in Arabic.</p>') +
  te.sec('Track Record', 'TRACK RECORD', (lambda R: '<div class="cols2" style="gap:0 8mm">' + ul([f'{e(x)} <small>· {e(y)}</small>' for x, y in R[:7]]) + ul([f'{e(x)} <small>· {e(y)}</small>' for x, y in R[7:]]) + '</div>')([
        ('Creative Teamwork', 'Central Bank of Kuwait'), ('Technology Marketing', 'Kuwait Chamber of Commerce & Industry'),
        ('Educational Technology', 'Ministry of Youth'), ('One-Team Spirit', 'Foundation Course for Broadcasters'),
        ('Family Technology', 'Second Discovery Forum'), ('“Skills That Destroy the Mind”', 'Oman'),
        ('“Stop Distance Learning Now”', 'Kuwait'), ('Communication Skills', 'Kuwait · Kuala Lumpur'),
        ('Decision Making', 'Kuwait · Saudi Arabia'), ('Time Management', 'Kuwait · Saudi Arabia'),
        ('Teamwork Skills', 'Kuwait · Kalamazoo, USA'), ('Strategic Planning', 'Kuwait'),
        ('Report Writing & Institutional Management', 'Kuwait'), ('Automated Grading with ZipGrade', 'Kuwait'),
      ])) + '</div>'
)
te.end('A program built<br><em>around your needs.</em>', 'To request a training program or consultation: scan the code to book an introductory meeting, followed by a detailed proposal with topics, duration and outcomes.', 'Academic CV (English &amp; Arabic) · Profile · Media Kit')

# ================================================================ 4) MEDIA
m = Doc('media')
years_m = sorted({x['iso'][:4] for x in media})
m.cover('04', [(len(media), 'لقاءات تلفزيونية موثّقة'), ('14', 'مادة في الأرشيف المرئي والمسموع'), (N_ART, 'مقالاً منشوراً'), (N_BOOK, 'كتب')])
TOPICS = [
 ('هل يهدّد الذكاء الاصطناعي دور المعلم؟', 'نميّز ما ينبغي أن تقوم به الآلة عمّا يجب أن يبقى مسؤولية إنسانية وتربوية.'),
 ('كيف نقيس التعلّم دون أن نحوّل الطالب إلى رقم؟', 'التقويم بين العدالة والفهم والضغط النفسي والقدرة على التطبيق.'),
 ('الطفل والهاتف: المنع أم بناء المسؤولية؟', 'حلول أسرية عملية تتجاوز التخويف والرقابة المؤقتة.'),
 ('لماذا تفشل بعض مشاريع التحول الرقمي؟', 'الفرق بين شراء التقنية وبناء نموذج تشغيلي يخدم الناس والقرار.'),
 ('مستقبل الجامعة في عصر المعرفة السريعة', 'المهارات، البحث، سوق العمل، والجامعة بوصفها مساحة لصناعة المعنى.'),
 ('التربية في زمن المنصات والمؤثرين', 'المال السهل، المقارنة، الهوية، وتكوين الوعي لدى الأبناء.'),
]
m.page(
  m.sec('نبذة جاهزة للتقديم', 'READY-TO-READ BIO', f'''<div class="cols2">
    <div class="card top"><span class="k">30 WORDS · على الهواء</span><p style="font-size:11pt;color:var(--ink);line-height:1.9">الدكتور أحمد حسين الفيلكاوي، أستاذ تكنولوجيا التعليم والذكاء الاصطناعي في كلية التربية الأساسية، مؤلف موسوعة تكنولوجيا التعليم، ومستشار لعدد من الجهات الحكومية والثقافية في الكويت.</p></div>
    <div class="card top"><span class="k">FULL · للنشر المكتوب</span><p style="font-size:9.6pt;line-height:1.85">{BIO}</p></div></div>''') +
  m.sec('الاسم على الشاشة', 'LOWER THIRD', '''<div class="band" style="padding:6mm 8mm"><div style="display:flex;justify-content:space-between;align-items:center;gap:8mm">
     <div><div class="disp" style="font-size:19pt;color:#F4F1EA">د. أحمد حسين الفيلكاوي</div><div style="color:var(--gold);font-size:11pt">أستاذ تكنولوجيا التعليم والذكاء الاصطناعي</div></div>
     <div class="en" style="text-align:left"><div class="disp" style="font-size:14pt;color:#F4F1EA;font-family:'Taj';font-weight:500">Dr. Ahmad H. Alfailakawi</div><div style="color:#C4C7CC;font-size:9pt">Professor of Educational Technology &amp; AI</div></div></div></div>''') +
  m.sec('مجالات الحديث', 'EXPERTISE', cards([
     ('I', 'التحول الرقمي المؤسسي', 'من المبادرات المتفرقة إلى نماذج تشغيل ونتائج قابلة للقياس.'),
     ('II', 'الذكاء الاصطناعي والتعليم', 'الفرص، المخاطر، الحوكمة ومستقبل جيل المعلم والمتعلم.'),
     ('III', 'الجامعات والمدارس الذكية', 'التعلم المدمج، تصميم التعلم، القيادة الرقمية والتقويم الحديث.'),
     ('IV', 'الطفل والأسرة الرقمية', 'الشاشات، الوعي الرقمي، الحماية، وبناء علاقة متوازنة مع التقنية.'),
  ], cols=4)) +
  m.sec('خلفية الضيف', 'CREDENTIALS', chips(['خبير ومستشار مكتب وزير الإعلام', 'كاتب في «الجريدة» وسابقاً في «القبس»', 'عضو جمعية الصحفيين الكويتية', 'مدرّب في الدورة التأسيسية لإعداد المذيعين', 'دكتوراه من جامعة شمال كولورادو', f'{N_BOOK} كتب و{N_PAPER} بحثاً محكّماً']))
)
m.page('<div class="tight">' +
  m.sec('أفكار تحوّل اللقاء إلى حوار عميق', 'CONVERSATION STARTERS', ''.join(
      f'<div class="topic"><span class="n">{i:02d}</span><div><h3>{e(a_)}</h3><p>{e(b_)}</p></div></div>' for i, (a_, b_) in enumerate(TOPICS, 1))) +
  m.sec('سجل الظهور التلفزيوني', 'ON AIR', ''.join(
      f'<div class="row"><span class="y">{x["iso"][:4]}</span><div><h3>{e(x["program"])}</h3><p>{e(x["topics"])}</p></div><span class="ch">{e(x["channel"])}</span></div>' for x in media)) + '</div>'
)
m.end('ضيفٌ يُضيف<br><em>للحوار معنى.</em>', 'لدعوات اللقاءات التلفزيونية والإذاعية والبودكاست: امسح الرمز لحجز موعد وطلب الصور الرسمية. مقاطع اللقاءات وأرشيف الإذاعة متاحة على الموقع.', OTHERS('media'))

# ---------------------------------------------------------------- render
only = [a for a in sys.argv[1:] if a in DOCS]
for key, doc in (('general', g), ('academic', a), ('academic-en', ae), ('training', t), ('training-en', te), ('media', m)):
    if only and key not in only:
        continue
    h = OUT / f'{key}.html'
    h.write_text(doc.html())
    print(h, len(doc.pages), 'pages')
print('papers', N_PAPER, 'books', N_BOOK, 'articles', N_ART, 'media', len(media))
