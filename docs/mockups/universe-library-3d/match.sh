#!/bin/bash
# usage: match.sh TAG [extra KEY=VAL ...] ; renders the true-size top view and prints wood colour samples
w="file:///C:/Users/Suprabha/AppData/Local/Temp/claude/c9a95e5e84e75ef0/125f94de-1478-4960-916e-f6e0564fd6db/scratchpad/shelf3d/walnut"; id=${WOODID:-european_walnut_veneer_05}
tag=$1; shift
python -I render.py TEMPLATE=shelf2.template.qml BANDSFILE=bands_pj_true.json WOODDIFF=$w/$id/${id}_diff_2k.jpg WOODROUGH=$w/$id/${id}_rough_2k.jpg WOODNORM=$w/$id/${id}_nor_gl_2k.jpg TILE=90 ROUGH=0.55 SPACING=60 WINW=1280 WINH=720 GAP=3 PAD=3.5 BOARD=5.2 TRUESCALE=true LETTERING=true LIGHTLO=0 LIGHTHI=3 GILT=#ffd98a GILTGLOW=0.95,0.78,0.42 LETTERWEIGHT=Font.Black LETTERSHADOW=#d0150a03 LETTERSIZE=0.86 "$@" TAG=$tag 2>&1 | grep -E "rror" | head -3
python -I -c "
import pymupdf, statistics
p=pymupdf.Pixmap('wide-$tag.png')
def patch(x0,y0,x1,y1):
    pts=[p.pixel(x,y)[:3] for x in range(x0,x1,3) for y in range(y0,y1,3)]
    return tuple(round(statistics.mean(c[i] for c in pts)) for i in range(3))
print('$tag', 'lit back', patch(560,290,640,380), 'low back', patch(330,560,420,640), 'cheek', patch(230,400,290,600), 'rail', patch(700,690,1200,740))
"
python -I -c "
import pymupdf, statistics
p=pymupdf.Pixmap('wide-$tag.png')
def patch(x0,y0,x1,y1):
    pts=[p.pixel(x,y)[:3] for x in range(x0,x1,3) for y in range(y0,y1,3)]
    return tuple(round(statistics.mean(c[i] for c in pts)) for i in range(3))
print('   pale cover (Sea of Monsters)', patch(680,470,810,600), ' hobbit-dark cover (Titans Curse)', patch(890,470,1030,600))
"
