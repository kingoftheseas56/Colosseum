"""python audiobook_stream.py <audiobook_stream_harness> <colosseum-stream>
Shares a made-up audiobook from this computer only, and opens it through the real engine."""
import hashlib, json, os, queue, random, subprocess, sys, tempfile, threading, time, urllib.request
from pathlib import Path
import streamengine_next_files as net

net.RATE, net.PIECE = 3 << 20, 64 << 10

def check_read_ahead(port):
    net.CHAPTER = 16 << 20
    book = net.Torrent(f"http://127.0.0.1:{port}", "long-chapters", 2)
    book.create()
    for start in (0, 8_000_000):
        request = urllib.request.Request(f"{book.server}/{book.hash}/0?audiobook=1",
            headers={"Range": f"bytes={start}-{start + net.PIECE - 1}"})
        with urllib.request.urlopen(request, timeout=20) as response:
            assert response.status == 206 and response.read() == book.data[0][start:start + net.PIECE]
        if not start:
            book.call("next?audiobook=1", json.dumps({"files": [1]}).encode())
            time.sleep(2)
    assert book.sent() < 2 << 20, f"read or queued entire chapters ({book.sent()} bytes)"
    book.next([])
    print(f"PASS two distant ranges and the next chapter's opening used {book.sent()} bytes")

def check_cancel(port):
    # Make outstanding requests observable before any piece is finished.
    net.RATE, net.PIECE, net.CHAPTER = 96 << 10, 1 << 20, 2 << 20
    for queued in (False, True):
        book = net.Torrent(f"http://127.0.0.1:{port}", f"cancel-audio-{queued}", 1)
        book.create()
        if queued:
            book.call("next?audiobook=1", json.dumps({"files": [0]}).encode())
        else:
            reader = urllib.request.urlopen(f"{book.server}/{book.hash}/0?audiobook=1", timeout=20)
        until = time.monotonic() + 15
        while book.sent() < 65536 and time.monotonic() < until:
            time.sleep(.02)
        assert 0 < book.sent() < net.PIECE, book.sent()
        if queued:
            book.call("next?audiobook=1", json.dumps({"files": []}).encode())
        else:
            # Withdrawing a prefetch must not kill a live read of the same piece.
            book.call("next?audiobook=1", json.dumps({"files": [0]}).encode())
            book.call("next?audiobook=1", json.dumps({"files": []}).encode())
            assert not book.seeder.cancelled.wait(2), "cancelled a piece still being read"
            reader.close()
        assert book.seeder.cancelled.wait(10), f"no cancel reached the peer (queued={queued})"
    print("PASS close and clearing the next chapter cancel outstanding audio requests at the peer")

def check_slow_piece(port, output):
    # Two eight-second ranges (an M4B's opening and trailing index) exceed
    # the decoder's 15-second silence limit even though neither one does.
    net.RATE, net.PIECE, net.CHAPTER = 128 << 10, 1 << 20, 2 << 20
    book = net.Torrent(f"http://127.0.0.1:{port}", "slow-recording", 2)
    book.create()
    signals = queue.Queue()
    def collect():
        for line in output:
            if line.startswith("Audio buffering "):
                signals.put((line.strip(), book.sent()))
    threading.Thread(target=collect, daemon=True).start()
    for start in (0, net.CHAPTER - 65536):
        req = urllib.request.Request(f"{book.server}/{book.hash}/1?audiobook=1",
                                     headers={"Range": f"bytes={start}-{start+65535}"})
        before = book.sent()
        with urllib.request.urlopen(req, timeout=40) as response:
            label, sent = signals.get(timeout=16)
            assert label == f"Audio buffering {book.hash}/1" and before < sent < before + net.PIECE, (label, sent)
            assert response.status == 206 and response.read() == book.data[1][start:start+65536]
        while not signals.empty():
            signals.get_nowait()
    print("PASS slow opening and trailing index each signal progress before the verified range is available")

with tempfile.TemporaryDirectory() as folder:
    home = Path(folder)
    names = ["Part 1.mp3", "Part 10.mp3", "Part 2.mp3", "cover.jpg", "notes.txt"]     # torrents list them like this
    files = [(n, random.Random(n).randbytes(700_001 if n.endswith("mp3") else 30_000)) for n in names]
    for n, d in files:
        (home / n).write_bytes(d)
    whole = b"".join(d for _, d in files)
    seeder = net.Seeder(net.benc({b"name": b"Dune", b"piece length": net.PIECE,
        b"files": [{b"length": len(d), b"path": [n.encode()]} for n, d in files],
        b"pieces": b"".join(hashlib.sha1(whole[i:i + net.PIECE]).digest() for i in range(0, len(whole), net.PIECE))}), whole)
    magnet = f"magnet:?xt=urn:btih:{seeder.hash.hex()}&tr=udp://127.0.0.1:{seeder.udp.getsockname()[1]}/announce"
    with subprocess.Popen([os.path.abspath(sys.argv[2]), "--port", "0", "--trackers", os.devnull, "--cache", str(home / "cache")],
                          stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True) as engine:
        try:
            port = engine.stdout.readline().strip().rsplit(":", 1)[1].strip("/")
            code = subprocess.run([os.path.abspath(sys.argv[1]), port, seeder.hash.hex(), str(home), magnet,
                                   hashlib.sha1(b"nobody").hexdigest()], timeout=110).returncode
            if not code:
                check_read_ahead(port)
                check_cancel(port)
                check_slow_piece(port, engine.stdout)
        finally:
            engine.terminate()
            engine.wait()
sys.exit(code)
