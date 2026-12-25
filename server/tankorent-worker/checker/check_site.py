"""Tankorent site checker: runs a site file against the live site.

Reference implementation of site format v1 (docs/tankorent/site-format.md)
for writing and testing site files. The real engine is C++ inside Colosseum;
this checker exists so every file is proven against its live site before it
ships, and so the C++ engine has a behaviour to match.

Usage:
    python check_site.py SITE.json [--query Q] [--world W] [--resolve] [--rows N]
    python check_site.py --all DIR          (runs every file's canary)

Needs: beautifulsoup4, soupsieve, lxml (only for HTML sites).
"""
from __future__ import annotations

import argparse
import email.utils
import json
import re
import sys
import time
import urllib.parse
import urllib.request
from datetime import datetime, timedelta, timezone
from pathlib import Path

UA = ("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/130.0 Safari/537.36")
PARSERS = {"size", "count", "date", "flag", "magnet", "url", "credits"}
RESPONSES = {"rss", "json", "html"}
FIELDS = {"title", "magnet", "infoHash", "torrentUrl", "downloadUrl", "detailsUrl",
          "size", "seeders", "leechers", "published", "category", "uploader",
          "trusted", "remake", "fileName", "format",
          # edition facts (audiobooks), read by the resolve stage
          "author", "narrator", "bitrate", "edition", "language",
          # edition facts (books), read from LibGen's results table
          "year", "series", "publisher",
          # what the uploader wrote (Pirate Bay), read by the resolve stage
          "description"}


class SiteError(Exception):
    pass


# ---------- validation ----------

def validate(site: dict) -> list[str]:
    errs = []
    if site.get("format") != 1:
        errs.append("format must be 1")
    for k in ("id", "name", "version", "worlds", "access", "links", "mirrors", "politeness", "search", "canary"):
        if k not in site:
            errs.append(f"missing {k}")
    if site.get("links") not in ("torrent", "direct"):
        errs.append("links must be torrent or direct")
    if not re.fullmatch(r"[a-z0-9][a-z0-9-]*", str(site.get("id", ""))):
        errs.append("id must be lowercase letters, digits, dashes")
    for stage in ("search", "resolve"):
        st = site.get(stage)
        if not st:
            continue
        if st.get("response") not in RESPONSES:
            errs.append(f"{stage}.response must be one of {sorted(RESPONSES)}")
        for name, spec in st.get("fields", {}).items():
            if name not in FIELDS:
                errs.append(f"{stage}.fields.{name} is not a known field")
            if spec.get("parse") and spec["parse"] not in PARSERS:
                errs.append(f"{stage}.fields.{name}: unknown parser {spec['parse']}")
    id_path = site.get("resolve", {}).get("idPath")
    if id_path is not None and (not str(id_path).startswith("/") or "{id}" not in str(id_path)):
        errs.append("resolve.idPath must be a path with {id}")
    urls = site.get("mirrors", {}).get("urls", [])
    if not urls:
        errs.append("mirrors.urls is empty")
    return errs


# ---------- parsers ----------

UNITS = {"b": 1, "kb": 1e3, "mb": 1e6, "gb": 1e9, "tb": 1e12,
         "kib": 1024, "mib": 1024**2, "gib": 1024**3, "tib": 1024**4}


def p_size(text):
    if isinstance(text, (int, float)):
        return int(text)
    m = re.search(r"([\d.,]+)\s*([KMGT]?i?B)s?\b", str(text), re.I)
    if not m:
        m2 = re.search(r"\d+", str(text))
        return int(m2.group(0)) if m2 else None
    num = float(m.group(1).replace(",", ""))
    unit = m.group(2).lower()
    unit = {"kb": "kb", "mb": "mb", "gb": "gb", "tb": "tb"}.get(unit, unit)
    return int(num * UNITS.get(unit, 1))


def p_count(text):
    if isinstance(text, (int, float)):
        return int(text)
    m = re.search(r"\d[\d,]*", str(text))
    return int(m.group(0).replace(",", "")) if m else None


def p_date(text):
    if text in (None, ""):
        return None
    if isinstance(text, (int, float)):
        return datetime.fromtimestamp(text, timezone.utc).isoformat()
    s = str(text).strip()
    rel = re.match(r"(\d+)\s*(second|minute|min|hour|day|week|month|year)s?\s+ago", s, re.I)
    if rel:
        n, u = int(rel.group(1)), rel.group(2).lower()
        days = {"second": 1/86400, "minute": 1/1440, "min": 1/1440, "hour": 1/24,
                "day": 1, "week": 7, "month": 30, "year": 365}[u]
        return (datetime.now(timezone.utc) - timedelta(days=n * days)).isoformat()
    try:
        return email.utils.parsedate_to_datetime(s).isoformat()
    except (TypeError, ValueError):
        pass
    try:
        return datetime.fromisoformat(s.replace("Z", "+00:00")).isoformat()
    except ValueError:
        pass
    for fmt in ("%Y-%m-%d %H:%M:%S", "%Y-%m-%d %H:%M", "%Y-%m-%d", "%d-%m-%Y", "%b %d, %Y", "%d %b %Y"):
        try:
            return datetime.strptime(s, fmt).isoformat()
        except ValueError:
            pass
    return None


def p_flag(text):
    return str(text).strip().lower() in ("yes", "true", "1", "y")


def p_credits(text):
    groups = re.findall(r"\(([^()]*)\)", str(text))
    if not groups:
        return None
    names = [n.strip() for n in re.split(r"[,+]", groups[-1]) if n.strip()]
    return names or None


# ---------- fetching ----------

class Fetcher:
    def __init__(self, site):
        self.site = site
        pol = site.get("politeness", {})
        self.gap = pol.get("minIntervalMs", 1000) / 1000
        self.last = 0.0
        hosts = {urllib.parse.urlparse(u).hostname for u in site["mirrors"]["urls"]}
        hosts |= set(site.get("resolve", {}).get("hosts", []))
        self.hosts = {h for h in hosts if h}

    def fenced(self, url):
        host = urllib.parse.urlparse(url).hostname or ""
        return any(host == h or host.endswith("." + h) for h in self.hosts)

    def get(self, url, method="GET", body=None, headers=None):
        if not self.fenced(url):
            raise SiteError(f"host fence: {url}")
        wait = self.gap - (time.time() - self.last)
        if wait > 0:
            time.sleep(wait)
        hdrs = {"User-Agent": UA, "Accept": "*/*"}
        hdrs.update(headers or {})
        data = None
        if body is not None:
            data = json.dumps(body).encode()
            hdrs["Content-Type"] = "application/json"
        req = urllib.request.Request(url, data=data, headers=hdrs, method=method)
        self.last = time.time()
        try:
            with urllib.request.urlopen(req, timeout=25) as r:
                return r.status, r.geturl(), r.read()
        except urllib.error.HTTPError as e:
            kind = {429: "rate_limited", 403: "blocked", 401: "blocked"}.get(e.code, "unreachable")
            raise SiteError(f"{kind} (HTTP {e.code})") from None
        except Exception as e:  # noqa: BLE001
            raise SiteError(f"unreachable ({type(e).__name__}: {e})") from None


# ---------- extraction ----------

def fill(template, values, encode):
    def sub(m):
        return encode(str(values.get(m.group(1), "")))
    return re.sub(r"\{(\w+)\}", sub, template)


def fill_body(body, values):
    if isinstance(body, dict):
        return {k: fill_body(v, values) for k, v in body.items()}
    if isinstance(body, list):
        return [fill_body(v, values) for v in body]
    if isinstance(body, str):
        whole = re.fullmatch(r"\{(\w+)\}", body)
        if whole:
            return values.get(whole.group(1), "")
        return fill(body, values, lambda s: s)
    return body


def dot(obj, path):
    if path in ("", "."):
        return obj
    for part in path.split("."):
        if isinstance(obj, list):
            try:
                obj = obj[int(part)]
            except (ValueError, IndexError):
                return None
        elif isinstance(obj, dict):
            obj = obj.get(part)
        else:
            return None
    return obj


def rows_of(stage, payload):
    kind = stage["response"]
    if kind == "json":
        data = json.loads(payload)
        rows = dot(data, stage["rows"])
        return rows if isinstance(rows, list) else []
    if kind == "rss":
        from lxml import etree
        root = etree.fromstring(payload, parser=etree.XMLParser(recover=True))
        return root.iter(stage["rows"]) if ":" not in stage["rows"] else []
    from bs4 import BeautifulSoup
    soup = BeautifulSoup(payload, "lxml")
    return soup.select(stage["rows"]) if stage.get("rows") else [soup]


def raw_value(kind, row, spec):
    src = spec["from"]
    if kind == "json":
        return dot(row, src)
    if kind == "rss":
        if ":" in src:
            prefix, local = src.split(":", 1)
            ns = row.nsmap.get(prefix) or (row.getroottree().getroot().nsmap.get(prefix))
            el = row.find(f"{{{ns}}}{local}") if ns else None
        else:
            el = row.find(src)
        if el is None:
            return None
        return el.get(spec["attr"]) if spec.get("attr") else (el.text or "")
    def read(el):
        if el is None:
            return None
        if spec.get("attr"):
            v = el.get(spec["attr"])
            return " ".join(v) if isinstance(v, list) else v
        return " ".join(el.get_text(" ", strip=True).split())
    if spec.get("label"):
        def norm(t):
            t = " ".join((t or "").split())
            while t.endswith(":"):
                t = t[:-1]
            return t.strip().casefold()
        want = norm(spec["label"])
        for el in (row.select(src) if src else [row]):
            if norm(el.get_text(" ", strip=True)) == want:
                return read(el.find_next_sibling())
        return None
    if spec.get("all"):
        parts = []
        for el in (row.select(src) if src else [row]):
            v = read(el)
            if v and v not in parts:
                parts.append(v)
        return ", ".join(parts) if parts else None
    return read(row.select_one(src) if src else row)


def apply_parse(spec, value, base_url, fetcher):
    if value is None:
        return None
    p = spec.get("parse")
    if not p:
        return str(value).strip() if not isinstance(value, (int, float, bool)) else value
    if p == "size":
        return p_size(value)
    if p == "count":
        return p_count(value)
    if p == "date":
        return p_date(value)
    if p == "flag":
        return p_flag(value)
    if p == "credits":
        return p_credits(value)
    if p == "magnet":
        v = str(value).strip()
        return v if v.lower().startswith("magnet:?") else None
    if p == "url":
        v = urllib.parse.urljoin(base_url, str(value).strip())
        return v if fetcher.fenced(v) else None
    return value


HASH_RE = re.compile(r"urn:btih:([a-fA-F0-9]{40}|[A-Za-z2-7]{32})")


def finish(row):
    h = (row.get("infoHash") or "").strip().lower()
    if not re.fullmatch(r"[a-f0-9]{40}", h):
        h = ""
    if not h and row.get("magnet"):
        m = HASH_RE.search(row["magnet"])
        if m and len(m.group(1)) == 40:
            h = m.group(1).lower()
    row["infoHash"] = h or None
    return row


def extract(stage, payload, base_url, fetcher):
    out = []
    for r in rows_of(stage, payload):
        row = {}
        for name, spec in stage.get("fields", {}).items():
            row[name] = apply_parse(spec, raw_value(stage["response"], r, spec), base_url, fetcher)
        if row.get("title"):
            out.append(finish(row))
    return out


def rejected(site, row):
    sig = site.get("signals", {})
    title = (row.get("title") or "").lower()
    name = (row.get("fileName") or "") + " " + title
    if any(name.strip().endswith(ext) or (ext + " ") in name for ext in sig.get("rejectExtensions", [])):
        return True
    return any(w.lower() in title for w in sig.get("rejectWords", []))


def usable(site, row):
    if site["links"] == "direct":
        return bool(row.get("downloadUrl") or (row.get("detailsUrl") and site.get("resolve")))
    return bool(row.get("magnet") or row.get("infoHash") or row.get("torrentUrl")
                or (row.get("detailsUrl") and site.get("resolve")))


# ---------- running ----------

def search(site, query, world, limit=30):
    fetcher = Fetcher(site)
    st = site["search"]
    cats = site.get("categories", {}).get("search", {})
    cat = (cats.get(world, "") if world else "") or cats.get("any", "")
    if st["request"].get("lowercaseQuery"):
        query = query.lower()
    values = {"query": query, "category": cat, "page": 1, "limit": limit}
    for sw, spec in site.get("switches", {}).items():
        values[sw] = spec.get("default", "")
    req = st["request"]
    errors = []
    for mirror in site["mirrors"]["urls"]:
        path = fill(req["path"], values, lambda s: urllib.parse.quote(s, safe="/:@"))
        url = urllib.parse.urljoin(mirror.rstrip("/") + "/", path.lstrip("/")) if not path.startswith("http") else path
        body = fill_body(req.get("body"), values) if req.get("body") is not None else None
        try:
            status, final, payload = fetcher.get(url, req.get("method", "GET"), body, req.get("headers"))
            rows = extract(st, payload, final, fetcher)
            if site.get("categories", {}).get("keepOnly") and cat:
                rows = [r for r in rows if str(r.get("category", "")) == str(cat)]
            return mirror, fetcher, rows, errors
        except SiteError as e:
            errors.append(f"{mirror}: {e}")
    raise SiteError("; ".join(errors))


def resolve(site, fetcher, row):
    rs = site["resolve"]
    url = fill(rs["request"]["path"], row, lambda s: s)
    status, final, payload = fetcher.get(url)
    if rs["response"] == "json":            # the page is the row
        page = json.loads(payload)
        got = [{name: apply_parse(spec, raw_value("json", page, spec), final, fetcher) for name, spec in rs["fields"].items()}]
    else:
        got = extract({**rs, "rows": ""}, payload, final, fetcher)
    extra = {}
    if got:
        extra = got[0]
    else:
        from bs4 import BeautifulSoup
        soup = BeautifulSoup(payload, "lxml")
        for name, spec in rs["fields"].items():
            extra[name] = apply_parse(spec, raw_value("html", soup, spec), final, fetcher)
    return finish({**row, **{k: v for k, v in extra.items() if v}})


def check(path, query=None, world=None, do_resolve=False, show=5):
    site = json.loads(Path(path).read_text(encoding="utf-8"))
    errs = validate(site)
    if errs:
        print(f"[INVALID] {path}: " + "; ".join(errs))
        return False
    can = site["canary"]
    q = query or can["query"]
    w = world or can.get("world")
    try:
        mirror, fetcher, rows, mirror_errs = search(site, q, w)
    except SiteError as e:
        print(f"[DOWN] {site['id']}: {e}")
        return False
    kept = [r for r in rows if not rejected(site, r) and usable(site, r)]
    need = can.get("requireFields", ["title"])
    complete = [r for r in kept if all(r.get(f) not in (None, "", []) for f in need)]
    ok = len(complete) >= can.get("minResults", 1)
    tag = "PASS" if ok else "PAGE_CHANGED"
    print(f"[{tag}] {site['id']} via {mirror} q={q!r}: {len(rows)} rows, {len(kept)} usable, "
          f"{len(complete)} with {need}" + (f" (skipped: {mirror_errs})" if mirror_errs else ""))
    for r in kept[:show]:
        sz = r.get("size")
        sz = f"{sz/1e6:.1f}MB" if isinstance(sz, int) else "?"
        link = "magnet" if r.get("magnet") else "hash" if r.get("infoHash") else \
            "torrent" if r.get("torrentUrl") else "direct" if r.get("downloadUrl") else "resolve"
        print(f"    {str(r.get('title'))[:70]:70} {sz:>9} S{r.get('seeders')} {link} {r.get('category') or ''}"
              + (f" by {r['uploader']}" if r.get("uploader") else ""))
    if do_resolve and site.get("resolve"):
        target = next((r for r in kept if not (r.get("magnet") or r.get("downloadUrl"))), kept[0] if kept else None)
        if target:
            try:
                rr = resolve(site, fetcher, target)
                got = (rr.get("magnet") or rr.get("downloadUrl") or rr.get("torrentUrl")
                       or (("hash " + rr["infoHash"]) if rr.get("infoHash") else None))
                print(f"    resolve -> {str(got)[:100]}")
                facts = {k: rr.get(k) for k in ("author", "narrator", "format", "edition", "language", "size") if rr.get(k)}
                if facts:
                    print(f"    facts   -> {facts}")
                ok = ok and bool(got)
            except SiteError as e:
                print(f"    resolve FAILED: {e}")
                ok = False
    return ok


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("site", nargs="?")
    ap.add_argument("--all")
    ap.add_argument("--query")
    ap.add_argument("--world")
    ap.add_argument("--resolve", action="store_true")
    ap.add_argument("--rows", type=int, default=5)
    a = ap.parse_args()
    sys.stdout.reconfigure(encoding="utf-8")
    if a.all:
        files = sorted(Path(a.all).glob("*.json"))
        results = [check(f, show=0, do_resolve=True) for f in files]
        print(f"\n{sum(results)}/{len(results)} sites pass")
        sys.exit(0 if all(results) else 1)
    sys.exit(0 if check(a.site, a.query, a.world, a.resolve, a.rows) else 1)


if __name__ == "__main__":
    main()
