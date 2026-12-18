"""Build local StarDict files from Princeton WordNet 3.0 (NLTK wordnet.zip)."""
import collections, html, struct, zipfile, pathlib, urllib.request
import sys
root = pathlib.Path(sys.argv[1])
archive = root / 'wordnet.zip'
if not archive.exists():
    urllib.request.urlretrieve('https://raw.githubusercontent.com/nltk/nltk_data/gh-pages/packages/corpora/wordnet.zip', archive)
db = collections.defaultdict(list)
with zipfile.ZipFile(archive) as z:
    (root/'WordNet-LICENSE.txt').write_bytes(z.read('wordnet/LICENSE'))
    for pos in ['noun','verb','adj','adv']:
        for row in z.read('wordnet/data.'+pos).decode().splitlines():
            if not row or not row[0].isdigit(): continue
            terms, definition = row.split('|',1)
            fields = terms.split()
            for word in fields[4:4+2*int(fields[3],16):2]:
                key = word.split('(')[0].lower().replace('_',' ')
                db[key].append('<i>'+pos+'</i>  '+html.escape(definition.strip()))
with (root/'english.idx').open('wb') as idx, (root/'english.dict').open('wb') as body:
    for key, entries in sorted(db.items()):
        data = '<br><br>'.join(entries).encode()
        idx.write(key.encode()+bytes(1)+struct.pack('>II', body.tell(),len(data)))
        body.write(data)
    size = idx.tell()
(root/'english.ifo').write_bytes(f"StarDict's dict ifo file\nversion=2.4.2\nwordcount={len(db)}\nidxfilesize={size}\nbookname=WordNet 3.0\nsametypesequence=h\n".encode())
print(len(db),'entries')
