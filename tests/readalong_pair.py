"""python readalong_pair.py <readalong_check>
Pairs made-up books with recordings of them that Windows' own voice reads here: nothing is downloaded.
Needs the readalong/ model pack beside the tool, and ffmpeg."""
import os, random, re, subprocess, sys, tempfile, threading, time, zipfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

NOUNS = """harbor lantern orchard miller ferry ledger sparrow glacier kettle bishop meadow compass tanner violin quarry
shepherd candle river anchor baker falcon cellar parson bridge thimble captain garden weaver chimney doctor island
hammer widow pasture clock sailor barrel window teacher mountain basket cooper village saddle painter lighthouse
mason bottle forest printer wagon feather tailor cottage beacon farmer ribbon castle porter""".split()
VERBS = """carried mended counted followed painted buried borrowed polished measured hid watched opened repaired traded
gathered sketched delivered guarded lifted weighed sold found dropped wrapped studied praised""".split()
LOOKS = """crooked silver patient hollow amber quiet broken gentle northern frozen velvet ancient narrow crimson weary
bright wooden distant copper humble salted painted heavy curious yellow solemn""".split()
TIMES = ["before dawn", "after the harvest", "during the storm", "on market day", "while the bells rang", "at high tide",
         "in early spring", "when the lamps went out", "without a word", "for the third time", "beside the old wall",
         "under a pale sky"]


def prose(seed, sentences):
    r = random.Random(seed)
    return [f"The {r.choice(LOOKS)} {r.choice(NOUNS)} {r.choice(VERBS)} a {r.choice(LOOKS)} {r.choice(NOUNS)} "
            f"{r.choice(TIMES)}, and the {r.choice(NOUNS)} {r.choice(VERBS)} the {r.choice(NOUNS)}." for _ in range(sentences)]


def epub(path, sentences):
    with zipfile.ZipFile(path, "w") as z:
        z.writestr("mimetype", "application/epub+zip")
        z.writestr("META-INF/container.xml", '<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">'
                   '<rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>')
        z.writestr("book.opf", '<package xmlns="http://www.idpf.org/2007/opf" version="3.0"><metadata/><manifest>'
                   '<item id="a" href="a.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="a"/></spine></package>')
        z.writestr("a.xhtml", '<html xmlns="http://www.w3.org/1999/xhtml"><body>'
                   + "".join(f"<p>{s}</p>" for s in sentences) + "</body></html>")


def speak(path, sentences):
    text, wav = path.with_suffix(".txt"), path.with_suffix(".wav")
    text.write_text(" ".join(sentences), encoding="utf-8")
    subprocess.run(["powershell", "-NoProfile", "-Command",
                    "Add-Type -AssemblyName System.Speech; $v = New-Object System.Speech.Synthesis.SpeechSynthesizer; "
                    f"$v.SetOutputToWaveFile('{wav}'); $v.Speak([IO.File]::ReadAllText('{text}')); $v.Dispose()"], check=True)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(wav), "-b:a", "48k", str(path)], check=True)
    wav.unlink()
    text.unlink()


def race(tool, book, recording, priming_ms=0):
    ran = subprocess.run([tool, "race", str(book), str(recording)], capture_output=True, text=True, timeout=500,
                         env={**os.environ, "QT_FORCE_STDERR_LOGGING": "1", "READALONG_CHECK_SPEED": "2",
                              "READALONG_CHECK_PRIMING_MS": str(priming_ms)})
    said = ran.stdout + ran.stderr
    at = re.search(r"until the reader starts, at (\d+)", said)
    lit = re.search(r"until the highlight joins, at (\d+)", said)
    return ran.returncode, int(at[1]) if at else None, int(lit[1]) if lit else None, said


failures = 0


def expect(ok, what, said):
    global failures
    print("PASS" if ok else "FAIL", what, flush=True)
    if not ok:
        failures += 1
        print(said[-4000:])


def streamed_seek(tool, book, recording):
    # Simulate the loopback Range endpoint. The middle of the file must stay
    # untouched when the listener skips from the beginning to minute seven.
    audio = recording.read_bytes()
    requests = []

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            if self.path.startswith("/unavailable/"):
                self.send_error(503)
                return
            span = re.fullmatch(r"bytes=(\d+)-(\d*)", self.headers.get("Range", ""))
            first = int(span[1]) if span else 0
            end = min(len(audio), int(span[2]) + 1) if span and span[2] else len(audio)
            self.send_response(206 if span else 200)
            if span:
                self.send_header("Content-Range", f"bytes {first}-{end-1}/{len(audio)}")
            self.send_header("Content-Length", str(end-first))
            self.send_header("Accept-Ranges", "bytes")
            self.end_headers()
            request = [first, first]
            requests.append(request)
            try:
                while request[1] < end:
                    at = request[1]
                    chunk = audio[at:min(end, at + 16384)]
                    self.wfile.write(chunk)
                    request[1] += len(chunk)
                    time.sleep(.012)
            except OSError:
                pass  # the decoder closed this range on seek or exit

    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            offline = f"http://127.0.0.1:{server.server_port}/unavailable/{book.parent.name}/0?audiobook=1"
            code, _, _, said = race(tool, book, offline)
            expect(code == 5 and "ms unavailable" in said and "ms refused" not in said,
                   "a broken stream gives up its slot without rejecting the text", said)
            url = f"http://127.0.0.1:{server.server_port}/{book.parent.name}/0?audiobook=1"
            run = subprocess.run([tool, str(book), url, "0", "420000", "cold"], capture_output=True,
                                 text=True, timeout=135, env={**os.environ, "QT_FORCE_STDERR_LOGGING": "1"})
            # Restart the same recording. The opening timings are cached but
            # the next minute isn't. Don't introduce an extra input seek.
            replay_start = len(requests)
            replay = subprocess.run([tool, str(book), url, "0", "45000", "continuous"],
                                    capture_output=True, text=True, timeout=135,
                                    env={**os.environ, "QT_FORCE_STDERR_LOGGING": "1"})
            replay_end = len(requests)
            # The first timestamp of a paused M4B in mpv can be two AAC frames in.
            code, _, lit, said = race(tool, book, url, priming_ms=46)
            expect(code == 0 and lit is not None, "a primed player immediately uses the paired opening", said)
            # A return from ordinary reading opens the same file without
            # running the race. Its previous match is still in the cue cache.
            resume = subprocess.run([tool, str(book), url, "414000"], capture_output=True,
                                    text=True, timeout=135, env={**os.environ, "QT_FORCE_STDERR_LOGGING": "1"})
            expect(resume.returncode == 0 and "ready 414000 scanned 18" in resume.stderr + resume.stdout,
                   "returning to a matched stream starts after one fresh passage", resume.stderr + resume.stdout)
        finally:
            server.shutdown()
    report = f"{requests}\n{run.stderr}{run.stdout}"
    expect(run.returncode == 0, "streamed words follow a distant seek", report)
    expect(any(start > 2_000_000 for start, _ in requests)
           and all(not (start <= 1_600_000 < end) for start, end in requests),
           "seeking skips the intervening audio and idle decoding stays bounded", report)
    opening = requests[replay_start:replay_end]
    expect(replay.returncode == 0 and len(opening) == 1 and opening[0][0] == 0,
           "replaying cached timings and following new words share one continuous stream",
           f"{opening}\n{replay.stderr}{replay.stdout}")


tool = os.path.abspath(sys.argv[1])
with tempfile.TemporaryDirectory() as folder:
    home = Path(folder)
    body, other = prose("book", 150), prose("another", 150)
    foreword, greeting = prose("foreword", 40), prose("greeting", 3)
    epub(home / "book.epub", body)
    epub(home / "other.epub", other)
    speak(home / "long.mp3", foreword + body)            # over three minutes before the book begins
    speak(home / "short.mp3", greeting + body)
    chapters = home / "chapters"
    chapters.mkdir()
    speak(chapters / "00.mp3", foreword)
    for i in range(3):
        speak(chapters / f"{i + 1:02}.mp3", body[i * 50:(i + 1) * 50])

    code, at, lit, said = race(tool, home / "book.epub", home / "long.mp3")
    expect(code == 0 and at == 0, "a long foreword that isn't in the book still pairs, and the voice starts at the beginning", said)
    expect(lit is not None and lit > 180000, "without an error, the highlighting joins when the book begins", said)
    code, at, lit, said = race(tool, home / "book.epub", home / "short.mp3")
    expect(code == 0 and at is not None and lit is not None and 3000 < at < 40000 and lit - at < 5000,
           "a short greeting is skipped, and voice and highlighting start together", said)
    code, at, lit, said = race(tool, home / "book.epub", chapters)
    expect(code == 0 and "file 0 at" in said and "file 2 at" in said, "when the beginning fails, the middle file is heard", said)
    code, at, lit, said = race(tool, home / "other.epub", home / "short.mp3")
    expect(code == 1 and "PAIRED" not in said, "a recording of another book is refused", said)
    expect(said.count("Read Along pairing:") <= 10, "after no more than ten passages", said)
    code, at, lit, said = race(tool, f"{home / 'other.epub'}|{home / 'book.epub'}", home / "short.mp3")
    again = said.split("next copy")[-1]
    soon = re.search(r"(\d+) ms PAIRED", again)
    expect(code == 0 and soon and int(soon[1]) < 3000, "another copy of the book is tried without listening again", said)
    streamed_seek(tool, home / "book.epub", home / "short.mp3")
sys.exit(failures)
