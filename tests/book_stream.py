"""python book_stream.py <book_stream_harness> <colosseum-stream>
Opens made-up books without downloading them: from a made-up LibGen, and out of a torrent shared from this
computer only, through the real engine."""
import hashlib, io, os, random, subprocess, sys, tempfile, threading, time, zipfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import streamengine_next_files as net

net.RATE, net.PIECE = 3 << 20, 64 << 10


def epub(name):
    out = io.BytesIO()
    with zipfile.ZipFile(out, "w") as z:
        z.writestr("mimetype", "application/epub+zip")
        z.writestr("META-INF/container.xml", '<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">'
                   '<rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>')
        z.writestr("book.opf", '<package xmlns="http://www.idpf.org/2007/opf" version="3.0"><metadata'
                   f' xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:creator>Someone</dc:creator><dc:title>{name} itself</dc:title><dc:language>pt-BR</dc:language></metadata><manifest>'
                   '<item id="a" href="a.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="a"/></spine></package>')
        z.writestr("a.xhtml", f'<html xmlns="http://www.w3.org/1999/xhtml"><body><p>{name}</p></body></html>')
        z.writestr("art.bin", random.Random(name).randbytes(400_000))
    return out.getvalue()


good = epub("LibGen")
md5 = hashlib.md5(good).hexdigest()
# A race has editions of its own: each is served at its own speed (bytes a second).
racers = {name: epub(name) for name in ("crawl", "steady", "quick", "late")}
speeds = {"crawl": 12_000, "steady": 40_000, "quick": 70_000}
ids = {hashlib.md5(data).hexdigest(): name for name, data in racers.items()}
asked = []


class Library(BaseHTTPRequestHandler):
    def do_GET(self):
        asked.append(self.path)
        what = self.path.split("?")[0]
        name = what.rsplit("/", 1)[1]
        if what.startswith("/race/"):
            # "late" has one crawling address; its other one fails the first time.
            links = {"late": "/slowly/late", "late2": "/at/late"}.get(name, f"/slowly/{name}")
            bad = name == "late2" and sum(a.startswith(what) for a in asked) == 1
            self.send_response(500 if bad else 200)
            self.send_header("Content-Length", str(0 if bad else len(links)))
            self.end_headers()
            self.wfile.write(b"" if bad else links.encode())
            return
        if what.startswith(("/slowly/", "/at/")):
            data, step = racers[name], 0.1
            size = int(speeds.get(name, 12_000) * step) if what.startswith("/slowly/") else len(data)
            try:
                self.send_response(200)
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                for i in range(0, len(data), size):
                    self.wfile.write(data[i:i + size])
                    time.sleep(step)
            except OSError:
                pass
            return
        if what == "/page/slow":
            time.sleep(12)
        shaky = what.endswith("/shaky") and sum(a.startswith(what) for a in asked) == 1      # an error the first time
        code, body = {
            "/page/down": (503, b"busy"),
            "/page/one": (200, b"/get/error /get/other"),         # an error page, then another book
            "/page/two": (200, b"/get/short /get/good"),
            "/page/stall": (200, b"/get/stall /get/good"),
            "/page/shaky": (500, b"") if shaky else (200, b"/get/shaky"),
            "/get/shaky": (500, b"") if shaky else (200, good),
            "/get/stall": (200, good),
            "/get/error": (200, b"<html>Too many downloads</html>"),
            "/get/other": (200, epub("Another")),
            "/get/short": (200, good),
            "/get/good": (200, good),
        }.get(what, (404, b""))
        try:
            self.send_response(code)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body[:1000] if what in ("/get/short", "/get/stall") else body)
            if what == "/get/stall":
                time.sleep(15)
        except OSError:
            pass            # the reader stopped waiting

    def log_message(self, *a):
        pass


library = ThreadingHTTPServer(("127.0.0.1", 0), Library)
threading.Thread(target=library.serve_forever, daemon=True).start()

with tempfile.TemporaryDirectory() as folder:
    home = Path(folder)
    files = [("Dune Messiah.pdf", b"%PDF-1.4 exact name but not EPUB"),
             ("Dune Messiah - Frank Herbert.epub", epub("Messiah")), ("Dune - Frank Herbert.epub", epub("Dune")),
             ("Dune - Frank Herbert.pdf", b"%PDF-1.4 not this one"), ("cover.jpg", random.Random("c").randbytes(30_000))]
    for n, d in files:
        (home / n).write_bytes(d)
    whole = b"".join(d for _, d in files)
    seeder = net.Seeder(net.benc({b"name": b"Dune books", b"piece length": net.PIECE,
        b"files": [{b"length": len(d), b"path": [n.encode()]} for n, d in files],
        b"pieces": b"".join(hashlib.sha1(whole[i:i + net.PIECE]).digest() for i in range(0, len(whole), net.PIECE))}), whole)
    magnet = f"magnet:?xt=urn:btih:{seeder.hash.hex()}&tr=udp://127.0.0.1:{seeder.udp.getsockname()[1]}/announce"
    with subprocess.Popen([os.path.abspath(sys.argv[2]), "--port", "0", "--trackers", os.devnull, "--cache", str(home / "cache")],
                          stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True) as engine:
        try:
            port = engine.stdout.readline().strip().rsplit(":", 1)[1].strip("/")
            code = subprocess.run([os.path.abspath(sys.argv[1]), port, seeder.hash.hex(), str(home), magnet,
                                   str(library.server_port), md5,
                                   *[f"{name}={i}" for i, name in ids.items()]], timeout=170).returncode
        finally:
            engine.terminate()
            engine.wait()
print("asked LibGen for", asked)
sys.exit(code)
