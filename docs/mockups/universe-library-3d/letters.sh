#!/bin/bash
tag=$1; shift
WOODID=black_walnut_veneer_02 ./match.sh $tag WOODTINT=#f7f2ff BACKTINT=#dcd8e2 LAMP=#ffdcb8 KEYCOLOR=#fff0e0 FILLCOLOR=#fff4ea SAT=1.05 FILLB=0.14 KEYB=2.6 EXPOSURE=0.92 CLEAR=0.6 CLEARROUGH=0.16 PROBE=0.45 "$@" > /dev/null
python -I -c "
import pymupdf
doc=pymupdf.open('wide-$tag.png'); pg=doc[0]; s=pg.rect.width/1920
pg.get_pixmap(clip=pymupdf.Rect(440*s,160*s,1480*s,230*s), matrix=pymupdf.Matrix(1/s,1/s)).save('letter-$tag.png')
pg.get_pixmap(clip=pymupdf.Rect(700*s,670*s,1220*s,750*s), matrix=pymupdf.Matrix(1/s,1/s)).save('letter2-$tag.png')
"
