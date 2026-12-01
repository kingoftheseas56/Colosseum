"""Summarize a local Vault development trace or follow one title's timeline."""

import argparse
from collections import Counter
from dataclasses import dataclass, field
import json
from pathlib import Path
import sys


@dataclass
class Session:
    counts: Counter = field(default_factory=Counter)
    first_seen: dict = field(default_factory=dict)
    last_seen: dict = field(default_factory=dict)
    first_ms: int | None = None
    last_ms: int | None = None
    last_seq: int | None = None
    gaps: int = 0
    dropped: int = 0

    def observe(self, name, elapsed, seq):
        self.counts[name] += 1
        self.first_seen.setdefault(name, elapsed)
        self.last_seen[name] = elapsed
        if self.first_ms is None:
            self.first_ms = elapsed
        self.last_ms = elapsed
        if self.last_seq is not None and seq != self.last_seq + 1:
            self.gaps += 1
        self.last_seq = seq


def report(path, match, timeline):
    sessions = {}
    skipped = 0
    needle = match.casefold() if match else ""
    with path.open("r", encoding="utf-8") as source:
        for line in source:
            try:
                row = json.loads(line)
                if row["schema"] != "colosseum.vault.trace.v1":
                    raise ValueError("unknown event schema")
                session, event = row["session"], row["event"]
                elapsed, seq = int(row["elapsedMs"]), int(row["seq"])
                fields = row["fields"]
                if not isinstance(session, str) or not isinstance(event, str) or not isinstance(fields, dict):
                    raise ValueError("invalid event envelope")
            except (ValueError, KeyError, TypeError):
                skipped += 1
                continue
            if session not in sessions:
                sessions[session] = Session()
            data = sessions[session]
            data.observe(event, elapsed, seq)
            if event == "trace.dropped":
                count = fields.get("count")
                if isinstance(count, int):
                    data.dropped += count
            if timeline or needle:
                details = json.dumps(fields, ensure_ascii=False, sort_keys=True)
                if needle in (event + " " + details).casefold():
                    print(f"{session} {elapsed / 1000:9.3f}s #{seq:<6} {event} {details}")

    for session, data in sessions.items():
        print(f"Session {session} | {data.counts.total()} events | "
              f"{data.first_ms / 1000:.3f}s to {data.last_ms / 1000:.3f}s")
        print("    Count    First (s)     Last (s)  Event")
        for event, count in sorted(data.counts.items()):
            print(f"  {count:7}  {data.first_seen[event] / 1000:11.3f}  "
                  f"{data.last_seen[event] / 1000:11.3f}  {event}")
        if "trace.detail_limit" in data.counts:
            print("  Detail limit reached. Subsequent records cover scan milestones only.", file=sys.stderr)
        if data.gaps:
            print(f"  Discontinuities in recorded sequence: {data.gaps}", file=sys.stderr)
        if data.dropped or "trace.file_limit" in data.counts:
            print(f"  Incomplete capture: {data.dropped} events dropped; "
                  f"file limit reached: {'yes' if 'trace.file_limit' in data.counts else 'no'}.",
                  file=sys.stderr)
    if skipped:
        print(f"Skipped {skipped} unreadable event line(s). A live file can end mid-write.",
              file=sys.stderr)
    if not sessions:
        print("No readable Vault events found.", file=sys.stderr)
    return 0 if sessions else 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("trace", type=Path, help="Vault JSONL trace file")
    parser.add_argument("--match", help="print events containing this title, path, ID or event name")
    parser.add_argument("--timeline", action="store_true", help="print all recorded events in order")
    args = parser.parse_args()
    try:
        return report(args.trace, args.match, args.timeline)
    except OSError as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    sys.exit(main())
