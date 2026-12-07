"""Match one locally identified Vault series to its supplied Theatre catalogue.

The worker reads one JSON job and returns a slot ID or null per input path.
Paths are labels only. All catalogue selection and library writes stay in Vault.
"""
import json
import re
import sys
import unicodedata
from collections import defaultdict
from dataclasses import dataclass
from datetime import date
from pathlib import Path


def normalized(text):
    return " ".join(re.findall(r"[^\W_]+", text.casefold()))


def file_facts(path, *, title_key=normalized):
    stem = path.stem
    special = bool(re.search(r"\bOVA\b", stem, re.I))
    stem = re.sub(r"\s*\(OVA\)\s*$", "", stem, flags=re.I)
    match = re.fullmatch(r"Episode\s+(\d+(?:\.\d+)?)\s*[-–]\s*(.+)", stem, re.I)
    if match:
        return title_key(match[2]), match[1], special
    return title_key(stem), None, special


SLOT = re.compile(
    r"(?i)(?<![a-z0-9])(?:s(?:eason[ ._-]+)?(\d+)[ ,._-]*e(?:pisode[ ._-]+)?(\d+)|(\d+)x(\d+))(?!\d)"
)
RELEASE_HEAD = re.compile(r"^(?:\s*\[[^\[\]]+\])+\s*")
RELEASE_TAIL = re.compile(r"(?:\s*(?:\[[^\[\]]+\]|\{[^{}]+\}))+\s*$")
QUALITY = re.compile(r"(?i)(?<![a-z0-9])(?:2160p|1080[pi]|720p|480p|blu[ .-]?ray|web[ ._-]?dl|webrip)\b")
EDITION_TAG = re.compile(r"(?i)\s*\((?:uncensored|dual audio|english|subbed|dubbed)\)\s*$")


@dataclass(frozen=True)
class EpisodeLabel:
    titles: tuple[str, ...] = ()
    season: int | None = None
    number: int | None = None
    special: bool = False
    conflict: str = ""


def title_key(text):
    text = unicodedata.normalize("NFKD", text)
    letters = "".join(c for c in text if not unicodedata.combining(c))
    return normalized(letters.replace("&", " and "))


def slot_titles(text, series):
    text = re.sub(r"^\s*[-._ ]*#\d+\b", "", text).strip(" -._")
    show_and_title = re.split(r"\s+[-–—]\s+", text, maxsplit=1)
    if title_key(show_and_title[0]) == series:
        text = show_and_title[1] if len(show_and_title) == 2 else ""
    shortened = RELEASE_TAIL.sub("", text)
    if quality := QUALITY.search(shortened):
        shortened = shortened[:quality.start()]
    shortened = re.sub(r"(?i)\s+-\s+by\s+\S+\s*$", "", shortened)
    shortened = EDITION_TAG.sub("", shortened)
    return tuple(dict.fromkeys(filter(None, (title_key(text), title_key(shortened)))))


def episode_label(path, series):
    stem = RELEASE_HEAD.sub("", path.stem)
    markers = list(SLOT.finditer(stem))
    if markers:
        mark = markers[0]
        suffix = stem[mark.end():]
        if len(markers) > 1 or re.match(r"^[ ._-]*[eExX]\d+", suffix):
            return EpisodeLabel(conflict="multiple episode numbers")
        prefix = title_key(stem[:mark.start()])
        if prefix and prefix != series:
            return EpisodeLabel(conflict="show name before the episode number conflicts")
        season, number = (int(mark[1] or mark[3]), int(mark[2] or mark[4]))
        # Keep special evidence even when an explicit slot supplies the title.
        special = bool(re.search(r"\bOVA\b", suffix, re.I))
        if special and season:
            return EpisodeLabel(conflict="regular season number conflicts with OVA label")
        return EpisodeLabel(slot_titles(suffix, series), season, number, special)

    name, ordinal, special = file_facts(path, title_key=title_key)
    if ordinal is not None:
        if not special and "." in ordinal:
            return EpisodeLabel(conflict="fractional number without a special label")
        number = None if special else int(ordinal)
        return EpisodeLabel((name,), number=number, special=special)
    if ordinal_title := re.match(r"^\d+\s*[.-]\s+(.+)", stem):
        return EpisodeLabel((title_key(ordinal_title[1]),))
    if numbered := re.fullmatch(re.escape(series) + r" (?:episode )?(\d+)", name):
        return EpisodeLabel(number=int(numbered[1]))
    return EpisodeLabel((name,), special=special)


def season_order(by_season):
    """Use numeric ranges only when the regular catalogue has no gaps or duplicate slots."""
    order = []
    ranges = {}
    for expected, season in enumerate(sorted(s for s in by_season if s > 0), 1):
        entries = sorted(by_season[season], key=lambda v: v["episode"])
        if season != expected or any(v["episode"] != n for n, v in enumerate(entries, 1)):
            return [], {}
        ranges[season] = range(len(order) + 1, len(order) + len(entries) + 1)
        order.extend(entries)
    return order, ranges


def named_series_order(labels, order):
    numbers = [label.number for label in labels.values()
               if label.season is None and label.number is not None and not label.titles]
    if not order or sorted(numbers) != list(range(1, len(order) + 1)):
        return []
    try:
        dates = [date.fromisoformat((v.get("released") or v.get("firstAired") or "")[:10])
                 for v in order]
    except (TypeError, ValueError):
        return []
    return order if all(a < b for a, b in zip(dates, dates[1:])) else []


def match_episodes(paths, show):
    """Resolve one confirmed show against its catalogue and explain each decision."""
    by_season, by_slot, by_title = defaultdict(list), defaultdict(list), defaultdict(list)
    for entry in show.get("videos", []):
        season, number = entry.get("season"), entry.get("episode")
        name = title_key(entry.get("name") or entry.get("title") or "")
        if (type(season) is not int or type(number) is not int or season < 0 or number < 1
                or entry.get("id") != f'{show["id"]}:{season}:{number}'):
            continue
        by_season[season].append(entry)
        by_slot[(season, number)].append(entry)
        if name:
            by_title[name].append(entry)

    def title_matches(label):
        for title in label.titles:
            hits = [v for v in by_title.get(title, ())
                    if (label.season is None or v["season"] == label.season)
                    and (not label.special or v["season"] == 0)]
            if hits:
                return hits
        return []

    series = title_key(show["name"])
    labels = {path: episode_label(path, series) for path in paths}
    hits = {path: title_matches(label) for path, label in labels.items()}
    order, ranges = season_order(by_season)
    regular = [s for s in by_season if s > 0]
    absolute = named_series_order(labels, order) if len(regular) > 1 else []
    folder_seasons = defaultdict(list)
    for path, label in labels.items():
        if label.season in ranges:
            folder_seasons[path.parent, label.season].append(path)

    continuing = set()
    for key, members in folder_seasons.items():
        season = key[1]
        if not all(labels[p].number in ranges[season] for p in members):
            continue
        witnesses = {labels[p].number: hits[p][0]["id"] for p in members
                     if labels[p].number > len(by_season[season]) and len(hits[p]) == 1}
        if len(set(witnesses.values())) >= 2:
            continuing.add(key)

    results = {}
    for path, label in labels.items():
        matches, reason = hits[path], "unique catalogue episode title"
        if label.conflict:
            results[path] = None, label.conflict
            continue
        if label.season is not None:
            if (path.parent, label.season) in continuing:
                reason = "catalogue title in a season using series-wide numbering"
            else:
                slot = by_slot.get((label.season, label.number), [])
                matches = [v for v in matches if v in slot] if label.titles else slot
                reason = "catalogue season and episode number" + (" agree with title" if label.titles else "")
        elif label.number is not None:
            if label.titles:
                matches = [v for v in matches if v["episode"] == label.number]
                reason = "catalogue episode title agrees with number"
            elif len(regular) == 1:
                matches = by_slot.get((regular[0], label.number), [])
                reason = "named episode number in a single-season catalogue"
            elif absolute and 1 <= label.number <= len(absolute):
                matches = [absolute[label.number - 1]]
                reason = "complete named sequence agrees with chronological catalogue order"
        if len(matches) == 1 and len(by_slot[(matches[0]["season"], matches[0]["episode"])]) == 1:
            results[path] = matches[0]["id"], reason
        elif label.number is not None and label.season is None and not label.titles and len(regular) > 1:
            results[path] = None, "series-wide order lacks a complete, corroborated sequence"
        else:
            results[path] = None, "catalogue has no unique episode agreeing with the filename"
    return results


def main():
    request = json.load(sys.stdin.buffer)
    paths = [Path(path) for path in request["paths"]]
    matches = match_episodes(paths, request["series"])
    json.dump([matches[path][0] for path in paths], sys.stdout, separators=(",", ":"))


if __name__ == "__main__":
    main()
