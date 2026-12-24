"""python audiobook_stream.py <audiobook_stream_harness> <colosseum-stream>
Shares a made-up audiobook from this computer only, and opens it through the real engine."""
import hashlib, os, random, subprocess, sys, tempfile
from pathlib import Path
import streamengine_next_files as net

net.RATE, net.PIECE = 3 << 20, 64 << 10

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
        finally:
            engine.terminate()
            engine.wait()
sys.exit(code)
