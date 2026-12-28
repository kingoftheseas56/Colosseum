#!/usr/bin/env python3
"""Refresh the bundled HaGeZi Multi LIGHT wildcard-domain snapshot.

No browser access or credentials. The previous snapshot is never changed
unless all validations succeed. Run at release preparation, then commit the
generated file in the release candidate. A normal app build is offline.
"""
import argparse
import datetime as dt
import hashlib
import ipaddress
import json
import os
from pathlib import Path
import re
import tempfile
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "native/feria/tracker-baseline/TrackerDomains.inc"
REPO = "hagezi/dns-blocklists"
SOURCE = "wildcard/light-onlydomains.txt"
LIMIT = 4 * 1024 * 1024
DOMAIN = re.compile(r"(?=.{1,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?")

def fetch(url, limit):
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "Colosseum-release-tracker-refresh"}), timeout=60) as response:
        if not response.url.startswith("https://"):
            raise ValueError("non-HTTPS response")
        data = response.read(limit + 1)
    if len(data) > limit:
        raise ValueError("response exceeds size limit")
    return data

def validate(data, now, prior_count=0):
    if len(data) > LIMIT or not data.endswith(b"\n"):
        raise ValueError("oversize or incomplete list")
    rows = data.decode("utf-8", errors="strict").splitlines()
    fields = {}
    domains = []
    seen = set()
    for row in rows:
        if row.startswith("#"):
            key, sep, value = row[1:].strip().partition(":")
            if sep:
                fields[key] = value.strip()
            continue
        if not row:
            continue
        if not DOMAIN.fullmatch(row) or row in seen:
            raise ValueError("invalid or duplicate domain: " + row[:120])
        try:
            ipaddress.ip_address(row)
        except ValueError:
            pass
        else:
            raise ValueError("IP address in domain list")
        seen.add(row)
        domains.append(row)
    if fields.get("Title") != "HaGeZi's Multi LIGHT - basic protection" or fields.get("Syntax") != "Domains (without subdomains)":
        raise ValueError("unexpected source or syntax")
    if fields.get("License") != "https://github.com/hagezi/dns-blocklists/blob/main/LICENSE":
        raise ValueError("license metadata changed")
    if int(fields["Number of entries"].replace(",", "")) != len(domains) or not 50000 <= len(domains) <= 150000:
        raise ValueError("unexpected or incomplete rule count")
    if prior_count and not 0.8 * prior_count <= len(domains) <= 1.2 * prior_count:
        raise ValueError("large count change; review required")
    stamp = dt.datetime.strptime(fields["Last modified"], "%d %b %Y %H:%M UTC").replace(tzinfo=dt.timezone.utc)
    if not dt.timedelta(hours=-2) <= now - stamp <= dt.timedelta(days=7):
        raise ValueError("snapshot stale or future dated")
    return fields, domains, stamp

def refresh(output, revision=None, local=None):
    if revision is None:
        revision = json.loads(fetch(f"https://api.github.com/repos/{REPO}/commits/main", 1024*1024))["sha"]
    if not re.fullmatch("[0-9a-f]{40}", revision):
        raise ValueError("expected immutable upstream commit")
    data = local.read_bytes() if local else fetch(f"https://raw.githubusercontent.com/{REPO}/{revision}/{SOURCE}", LIMIT)
    previous = output.read_text() if output.exists() else ""
    count = re.search(r"// Count: (\d+)", previous)
    fields, domains, stamp = validate(data, dt.datetime.now(dt.timezone.utc), int(count[1]) if count else 0)
    old_date = re.search(r"// Date: (\S+)", previous)
    if old_date and stamp < dt.datetime.fromisoformat(old_date[1]):
        raise ValueError("snapshot would roll back")
    # Small string chunks avoid MSVC's maximum individual literal length.
    lines = [f"// HaGeZi Multi LIGHT; GPL-3.0-only; see LICENSE.txt and README.md",
             f"// Upstream: {revision}", f"// Version: {fields['Version']}", f"// Date: {stamp.isoformat()}",
             f"// Count: {len(domains)}", f"// Source SHA256: {hashlib.sha256(data).hexdigest()}"]
    chunk = ""
    for domain in domains:
        if len(chunk) + len(domain) + 2 > 7000:
            lines.append(json.dumps(chunk) + ",")
            chunk = ""
        chunk += domain + "\n"
    if chunk:
        lines.append(json.dumps(chunk) + ",")
    result = ("\n".join(lines) + "\n").encode()
    output.parent.mkdir(parents=True, exist_ok=True)
    if output.exists() and output.read_bytes() == result:
        print(f"Already current: {len(domains)} domains, {revision}")
        return
    with tempfile.NamedTemporaryFile(dir=output.parent, delete=False) as f:
        temp = Path(f.name)
        try:
            f.write(result)
            f.flush()
            os.fsync(f.fileno())
            f.close()
            os.replace(temp, output)
        finally:
            temp.unlink(missing_ok=True)
    print(f"Refreshed: {len(domains)} domains, {revision}, {fields['Version']}")

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--revision")
    parser.add_argument("--output", type=Path, default=OUTPUT)
    args = parser.parse_args()
    refresh(args.output, args.revision)
