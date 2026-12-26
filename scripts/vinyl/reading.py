"""Read Along experiment. Only escaped prose enters the reader's local EPUB."""
import concurrent.futures as cf
import hashlib
import json
import os
import re
import subprocess
import tempfile
import time
import unicodedata
from collections import defaultdict
from html import escape
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import quote_plus, urlsplit
from zipfile import ZipFile, ZIP_DEFLATED

HOSTS = ("readfrom.net", "www.bookfrom.net")
BOOK = re.compile(r"/([\w-]+)/(\d+)-([\w.-]+)\.html")
HOP = 18000


def words(s):
    return re.findall("[a-z]+", unicodedata.normalize("NFKD", s.lower()).encode("ascii", "ignore").decode())


class Document(HTMLParser):
    def __init__(self):
        super().__init__()
        self.links = []
        self.lines = []
        self.depth = 0
        self.skip = 0
        self.title = False
        self.heading = ""

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag == "a":
            self.links.append(urlsplit(attrs.get("href") or "").path)
        if tag == "title":
            self.title = True
        if tag == "div" and (self.depth or "text" in (attrs.get("class") or "").split()):
            self.depth += 1
        if self.depth and tag in ("script", "style", "center", "aside", "nav", "noscript"):
            self.skip += 1
        if self.depth and not self.skip and tag in ("br", "p"):
            self.lines.append("\n")

    def handle_endtag(self, tag):
        if tag == "title":
            self.title = False
        if tag == "div" and self.depth:
            self.depth -= 1
        if self.skip and tag in ("script", "style", "center", "aside", "nav", "noscript"):
            self.skip -= 1

    def handle_data(self, data):
        if self.title:
            self.heading += data
        if self.depth and not self.skip:
            self.lines.append(data.replace("\n", " "))


def fetch(host, path):
    # Windows' HTTP client reached both hosts where Python TLS disconnected.
    curl = Path(os.environ["SystemRoot"]) / "System32" / "curl.exe"
    raw = subprocess.run([str(curl), "-q", "-fsS", "--max-time", "8", "--max-filesize", "2097152",
                          "https://" + host + path], capture_output=True, timeout=10, check=True,
                         creationflags=subprocess.CREATE_NO_WINDOW).stdout
    doc = Document()
    doc.feed(raw.decode("utf8", "replace"))
    return doc


def identity(title):
    return "".join(words(title))


def discover(title, author):
    # The site's index drops apostrophes. Very short queries like "It"
    # return unrelated partial matches unless the author is included.
    clean = re.sub(r"['’‘]", "", title)
    terms = words(clean)
    if not terms:
        raise ValueError("No searchable book title.")
    surname = words(author)[-1:]
    query = " ".join(terms)
    if len(query) <= 3 and author:
        query += " " + author
    queries = [query]
    if len(terms) > 3:
        queries.append(" ".join(terms[:3]))
    elif author and len(query) > 3 and query == " ".join(terms):
        queries.append(query + " " + author)
    answered = False
    for host in HOSTS:
        for search in queries:
            try:
                page = fetch(host, "/build_in_search/?q=" + quote_plus(search))
            except (OSError, ValueError, subprocess.SubprocessError):
                break
            if not page.heading.startswith("Global Search"):
                break
            answered = True
            for path in page.links:
                hit = BOOK.fullmatch(path)
                if hit and identity(hit[3]) == identity(title) and all(n in words(hit[1]) for n in surname):
                    return host, path
    if not answered:
        raise ValueError("Could not load search results from ReadFrom or BookFrom.")
    raise ValueError("The reading sites returned no matching title and author.")


def page_path(path, number):
    parent, name = path.rsplit("/", 1)
    return path if number == 1 else f"{parent}/page,{number},{name}"


def read_page(host, path, n, title):
    for source in dict.fromkeys((host, *HOSTS)):
        try:
            doc = fetch(source, page_path(path, n))
            if identity(title) not in identity(doc.heading):
                continue
            text = [" ".join(line.split()) for line in "".join(doc.lines).splitlines() if line.strip()]
            if len(" ".join(text)) < 80:
                continue
            return text, page_path(path, n + 1) in doc.links, source
        except (OSError, ValueError, subprocess.SubprocessError):
            continue
    raise ValueError(f"Neither reading site returned page {n}.")


def opening(title, author):
    host, path = discover(title, author)
    pages = []
    for n in (1, 2):
        text, more, host = read_page(host, path, n, title)
        pages.append(text)
        if not more:
            break
    return dict(title=title, author=author, host=host, path=path, pages=pages, more=more)


def search(provider, title):
    with provider._youtube_dl("audio", flat_search=True) as dl:
        hits = dl.extract_info("ytsearch6:" + title + " audiobook", download=False)
    return [row["id"] for row in hits["entries"] if provider.youtube_video_id(row.get("id", ""))
            and (row.get("duration") or 0) >= 1800
            and not re.search(r"\b(?:summary|review|analysis|dramatisa?tion)\b", row.get("title", ""), re.I)]


def candidate(provider, video):
    with provider._youtube_dl("audio") as dl:
        data = dl.extract_info("https://www.youtube.com/watch?v=" + video, download=False)
        track = next((v for kind in ("subtitles", "automatic_captions") for lang in ("en-orig", "en")
                      for v in (data.get(kind) or {}).get(lang, []) if v.get("ext") == "json3"), None)
        groups = defaultdict(list)
        if track:
            with dl.urlopen(track["url"]) as response:
                events = json.loads(response.read(24 * 1024 * 1024))["events"]
            for event in events:
                for segment in event.get("segs", []):
                    ms = event.get("tStartMs", 0) + segment.get("tOffsetMs", 0)
                    token = identity(segment.get("utf8", ""))
                    if token and len(token) <= 128:
                        groups[ms // HOP * HOP].append([ms, token])
        return provider._audio_location(data, video), groups


def follows(pages, groups):
    # Cheap candidate selection only. Native pairing verifies consecutive windows
    # against the reader's actual text, with CavaAlign for unsupported windows.
    text = "".join(identity(line) for page in pages for line in page)
    for t, tokens in groups.items():
        if t >= 90000:
            continue
        letters = "".join(word for _, word in tokens)
        if sum(letters[i:i+24] in text for i in range(0, len(letters)-23, 24)) >= 2:
            return True
    return False


def choose(provider, title, author):
    with cf.ThreadPoolExecutor(max_workers=4) as pool:
        prose = pool.submit(opening, title, author)
        ids = search(provider, title)
        if not ids:
            raise ValueError("YouTube returned no long recordings for this title.")
        candidates = {pool.submit(candidate, provider, video): video for video in ids[:3]}
        book = prose.result()
        fallback = []
        for future in cf.as_completed(candidates):
            video = candidates[future]
            try:
                location, groups = future.result()
            except Exception:
                continue
            if not follows(book["pages"], groups):
                fallback.append((video, location, groups))
                continue
            try:
                return book, provider._read_along_audio(video, location), groups
            except provider.ProviderError:
                continue
        for video, location, groups in fallback:
            try:
                return book, provider._read_along_audio(video, location), groups
            except provider.ProviderError:
                continue
    raise ValueError("YouTube returned no playable narration.")


def publish(target, writer):
    with tempfile.NamedTemporaryFile(dir=target.parent, delete=False) as temp:
        path = Path(temp.name)
    try:
        writer(path)
        os.replace(path, target)
    finally:
        path.unlink(missing_ok=True)


def epub(path, key, book):
    # Stable spine hrefs keep earlier locations valid as pages arrive.
    head = '<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>'
    manifest, spine, links = [], [], []
    with ZipFile(path, "w") as z:
        z.writestr("mimetype", "application/epub+zip")
        z.writestr("META-INF/container.xml", '<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>')
        for i, lines in enumerate(book["pages"], 1):
            href = f"page{i}.xhtml"
            body = "".join("<p>" + escape(line) + "</p>" for line in lines)
            z.writestr(href, head + f"Page {i}</title></head><body>{body}</body></html>", ZIP_DEFLATED)
            manifest.append(f'<item id="p{i}" href="{href}" media-type="application/xhtml+xml"/>')
            spine.append(f'<itemref idref="p{i}"/>')
            links.append(f'<li><a href="{href}">Page {i}</a></li>')
        z.writestr("nav.xhtml", head + 'Contents</title></head><body><nav epub:type="toc"><ol>'
                   + "".join(links) + '</ol></nav></body></html>')
        z.writestr("book.opf", f'''<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">
<metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="uid">{key}</dc:identifier>
<dc:title>{escape(book["title"])}</dc:title><dc:creator>{escape(book["author"])}</dc:creator>
<dc:language>en</dc:language><meta property="dcterms:modified">{time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}</meta></metadata>
<manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>{"".join(manifest)}</manifest>
<spine>{"".join(spine)}</spine></package>''')


def run(request, provider):
    root = Path(request["readingRoot"])
    root.mkdir(parents=True, exist_ok=True)
    value = request["value"]
    result = {}
    if request["operation"] == "directReadAlong":
        title, author = json.loads(value)
        book, audio, groups = choose(provider, title, author)
        key = hashlib.sha256((book["path"] + ":" + audio["videoId"]).encode()).hexdigest()
        result.update(videoId=audio["videoId"], url=audio["url"], attempts=audio["streamAttempts"],
                      windows=len(groups))
        publish(root / (key+".epub.json"), lambda p: p.write_text(json.dumps(groups), encoding="utf8"))
        state = root / (key+".state")
        if state.is_file():
            old = json.loads(state.read_text(encoding="utf8"))
            if old["pages"][:len(book["pages"])] == book["pages"]:
                book = old
    else:
        key = value
        if not re.fullmatch("[0-9a-f]{64}", key):
            raise ValueError("Unknown reading session.")
        book = json.loads((root / (key+".state")).read_text(encoding="utf8"))
        if book["host"] not in HOSTS or not BOOK.fullmatch(book["path"]):
            raise ValueError("Invalid reading source.")
        for _ in range(5):
            if not book["more"]:
                break
            text, more, host = read_page(book["host"], book["path"], len(book["pages"])+1, book["title"])
            book["pages"].append(text)
            book.update(more=more, host=host)
    target = root / (key+".epub")
    publish(target, lambda p: epub(p, key, book))
    publish(root / (key+".state"), lambda p: p.write_text(json.dumps(book), encoding="utf8"))
    return dict(result, path=target.as_posix(), key=key, pages=len(book["pages"]),
                more=book["more"], source=book["host"])
