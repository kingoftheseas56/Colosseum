# Feria bundled tracker baseline

The generated `TrackerDomains.inc` is derived from [HaGeZi Multi LIGHT](https://github.com/hagezi/dns-blocklists#light), the upstream **Wildcard Domains** format (`wildcard/light-onlydomains.txt`). Upstream explicitly supplies this format for wildcard-domain consumers; it is not an Adblock list with exceptions stripped. Copyright/credit: Gerd HaGeZi and contributors, [upstream source and acknowledgements](https://github.com/hagezi/dns-blocklists). The list is GPL-3.0; see accompanying LICENSE.txt. The generated file records the immutable commit, timestamp, version, count and SHA-256 of the original data. It includes ads, trackers, metrics, telemetry and some badware; it is not complete content blocking, CNAME uncloaking, or a malware/security guarantee.

The baseline is bundled in the executable, loaded once in memory outside the interception callback and combined with the existing imported list. The old six built-in rules and manual hosts retain their existing precedence; rule-specific exceptions operate on listed rules (including baseline) and whole-site exceptions still work. Imported list ownership and count remain per account. Regular and private browsing use separate exceptions and statistics. No list provider request is made by the installed app.

## Release-time refresh

From the repository root (Python 3.11+):
```sh
python scripts/refresh_feria_tracker_baseline.py
# Reproduce an exact snapshot:
python scripts/refresh_feria_tracker_baseline.py --revision 94496b9731cb83671295f2903556b3d98c503370
python -m unittest discover -s scripts -p test_refresh_feria_tracker_baseline.py
```

The script retrieves the current upstream revision over HTTPS, then retrieves the list from that immutable commit, limits the response to 4 MiB, checks fresh date, title, format, license metadata, declared count, unique syntactically valid domain records and count drift. Invalid, incomplete, expressive or stale lists are rejected before atomic replacement; a failed refresh leaves the last-good file intact. A successful refresh changes only the bundled source, not preferences or imported rules. Review/commit the generated snapshot and build the release from that exact commit. Refresh before each release and at least weekly during release preparation; the standalone refresh workflow can produce a candidate snapshot artifact. No update happens on-device between app releases. Actual automated installation of release packages remains outside this candidate.

The upstream list may change or contain false positives. The default is therefore reversible in Settings and per-site. Retaining a previously allowed individual rule does not automatically exempt a different new rule. The upstream source contains no per-rule exceptions in this format; the refresh rejects unfamiliar syntax rather than silently truncating it.

Initial snapshot: 2026.1228.1500.39, 101,123 domains, pinned upstream revision above.
