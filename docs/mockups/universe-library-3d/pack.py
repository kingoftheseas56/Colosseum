"""Prepare covers (trim banner-style white borders) and pack categories into a compartment wall (layout C)."""
import json, math, os, sys
import pymupdf

here = os.path.dirname(os.path.abspath(__file__))
SAGA = "D:/Colosseum-Universes-Master/assets/universes/"
BOOK_H, UPRIGHT = 23, 3
GAP = float(next((a.split("=")[1] for a in sys.argv if a.startswith("--gap=")), 4.5))
PAD = float(next((a.split("=")[1] for a in sys.argv if a.startswith("--pad=")), 5.5))
INNER = float(sys.argv[3]) if len(sys.argv) > 3 and not sys.argv[3].startswith("--") else 190

def cover(rel):
    src = SAGA + rel
    p = pymupdf.Pixmap(src)
    W, H = p.width, p.height
    if W / H < 0.85:
        return {"src": "file:///" + src, "aspect": round(W / H, 3)}
    # a banner-style image with the cover in the middle of a white field: trim the field
    blank = lambda x, y: min(p.pixel(x, y)[:3]) > 235
    col = lambda x: all(blank(x, y) for y in range(0, H, 2))
    row = lambda y: all(blank(x, y) for x in range(0, W, 2))
    x0 = next(x for x in range(W) if not col(x)); x1 = next(x for x in range(W - 1, -1, -1) if not col(x))
    y0 = next(y for y in range(H) if not row(y)); y1 = next(y for y in range(H - 1, -1, -1) if not row(y))
    pg = pymupdf.open(src)[0]; k = pg.rect.width / W
    out = os.path.join(here, "covers", os.path.basename(rel).rsplit(".", 1)[0] + ".png")
    pg.get_pixmap(clip=pymupdf.Rect(x0 * k, y0 * k, (x1 + 1) * k, (y1 + 1) * k), matrix=pymupdf.Matrix(1 / k, 1 / k)).save(out)
    print("  trimmed banner", rel, (W, H), "->", (x1 - x0 + 1, y1 - y0 + 1))
    return {"src": "file:///" + out.replace(os.sep, "/"), "aspect": round((x1 - x0 + 1) / (y1 - y0 + 1), 3)}

def row_w(books): return sum(BOOK_H * b["aspect"] for b in books) + GAP * max(0, len(books) - 1) + 2 * PAD

def split(books, rows):
    per = math.ceil(len(books) / rows)
    return [books[i:i + per] for i in range(0, len(books), per)]

def pack(cats):
    """Categories in order. A band is one or more shelf rows; every compartment in a band has that many rows.
    A category keeps to one compartment; one too wide for the wall becomes a tall compartment."""
    bands, cur = [], None
    def width(b): return sum(row_w(max(c, key=row_w)) for c in b["comps"]) + UPRIGHT * (len(b["comps"]) - 1)
    for title, books in cats:
        rows = 1
        while row_w(split(books, rows)[0]) > INNER:
            rows += 1
        comp = split(books, rows)
        if cur and cur["rows"] == rows and width(cur) + UPRIGHT + row_w(max(comp, key=row_w)) <= INNER \
                and all(len(r) >= 1 for r in comp) and len(comp) == rows:
            cur["comps"].append(comp)
            cur["titles"].append(title)
            continue
        cur = {"rows": rows, "comps": [comp], "titles": [title]}
        bands.append(cur)
    return bands

groups = json.load(open(os.path.join(here, sys.argv[1]), encoding="utf-8"))
os.makedirs(os.path.join(here, "covers"), exist_ok=True)
SIGNS = "--signs" in sys.argv
cats = [(g["title"], ([{"sign": g["title"], "aspect": 0.72}] if SIGNS else []) + [cover(c) for c in g["covers"]]) for g in groups]
bands = pack(cats)
for b in bands:
    print("band rows=%d:" % b["rows"], " | ".join("/".join(str(len(r)) for r in c) for c in b["comps"]))
json.dump(bands, open(os.path.join(here, sys.argv[2]), "w", encoding="utf-8"))
