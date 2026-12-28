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
import subprocess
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
        if not DOMAIN.fullmatch(row) or not re.fullmatch(r"(?:[a-z]{2,63}|xn--[a-z0-9-]+)", row.rsplit(".", 1)[-1]) or row in seen:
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
    if not re.fullmatch(r"[A-Za-z0-9._-]{1,80}", fields.get("Version", "")):
        raise ValueError("invalid snapshot version metadata")
    if int(fields["Number of entries"].replace(",", "")) != len(domains) or not 50000 <= len(domains) <= 150000:
        raise ValueError("unexpected or incomplete rule count")
    if prior_count and not 0.8 * prior_count <= len(domains) <= 1.2 * prior_count:
        raise ValueError("large count change; review required")
    stamp = dt.datetime.strptime(fields["Last modified"], "%d %b %Y %H:%M UTC").replace(tzinfo=dt.timezone.utc)
    if not dt.timedelta(hours=-2) <= now - stamp <= dt.timedelta(days=7):
        raise ValueError("snapshot stale or future dated")
    return fields, domains, stamp

def check_snapshot(path, validator, now=None):
    now = now or dt.datetime.now(dt.timezone.utc)
    contents = path.read_text()
    date = dt.datetime.fromisoformat(re.search(r"// Date: (\S+)", contents)[1])
    if not dt.timedelta(hours=-2) <= now - date <= dt.timedelta(days=7):
        raise ValueError("bundled snapshot is stale or future dated; review a fresh update")
    if not validator:
        raise ValueError("native validator executable required")
    subprocess.run([str(Path(validator).resolve()), str(path.resolve())], check=True, timeout=60)
    print("Freshness and native validation passed")

def fixture_host(path):
    rows = path.read_text().splitlines()
    domains = {host for line in rows if line.startswith('"') for host in json.loads(line[:-1]).splitlines()}
    builtin = {"google-analytics.com", "googletagmanager.com", "doubleclick.net",
               "googlesyndication.com", "googleadservices.com", "clarity.ms"}
    blocked = domains | builtin
    def hits(host):
        labels = host.split(".")
        return any(".".join(labels[i:]) in blocked for i in range(len(labels)))
    for host in sorted(domains):
        if len(host) < 200 and len(host.split(".")[0]) < 55 and not hits("not" + host) and not hits(host.split(".", 1)[1]):
            return host
    raise ValueError("no suitable deterministic fixture host")

def refresh(output, revision=None, local=None, validator=None):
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
             f"// Count: {len(domains)}", f"// Source SHA256: {hashlib.sha256(data).hexdigest()}",
             f"#define FERIA_TRACKER_BASELINE_COUNT {len(domains)}"]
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
        check_snapshot(output, validator)
        print(f"Already current: {len(domains)} domains, {revision}")
        return
    with tempfile.NamedTemporaryFile(dir=output.parent, delete=False) as f:
        temp = Path(f.name)
        try:
            f.write(result)
            f.flush()
            os.fsync(f.fileno())
            f.close()
            check_snapshot(temp, validator)
            os.replace(temp, output)
        finally:
            temp.unlink(missing_ok=True)
    print(f"Refreshed: {len(domains)} domains, {revision}, {fields['Version']}")

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--revision")
    parser.add_argument("--output", type=Path, default=OUTPUT)
    parser.add_argument("--validator", type=Path)
    parser.add_argument("--check", action="store_true", help="Validate shipped snapshot and enforce seven-day freshness, without network")
    parser.add_argument("--fixture-host", action="store_true", help="Print a deterministic actual baseline rule for loopback testing")
    args = parser.parse_args()
    if args.fixture_host:
        print(fixture_host(args.output))
    elif args.check:
        check_snapshot(args.output, args.validator)
    else:
        if not args.validator:
            parser.error("--validator is required for refresh")
        refresh(args.output, args.revision, validator=args.validator)
