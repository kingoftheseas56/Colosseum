"""python manga_volume_stream.py <manga_volume_stream_harness> <colosseum-stream>
Shares a made-up four-volume pack from this computer only, and reads it through the real engine."""
import hashlib, os, random, subprocess, sys, tempfile, zipfile
from pathlib import Path
import streamengine_next_files as net

net.RATE, net.PIECE = 3 << 20, 256 << 10


def volume(path, seed, pages=60, damaged=0):
    rnd = random.Random(seed)
    with zipfile.ZipFile(path, "w") as z:
        for i in sorted(range(1, pages + 1), key=str):    # out of order inside, as real ones are
            z.writestr(zipfile.ZipInfo(f"Test v{seed}/p{i}.jpg"), rnd.randbytes(rnd.randrange(90_000, 400_000)),
                       zipfile.ZIP_DEFLATED if i % 2 else zipfile.ZIP_STORED)
        z.comment = b"made for a test"
    data = bytearray(path.read_bytes())
    if damaged:                                  # one page's bytes are wrong inside the archive itself
        with zipfile.ZipFile(path) as z:
            at = z.getinfo(f"Test v{seed}/p{damaged}.jpg").header_offset + 5000
        data[at:at + 64] = bytes(64)
    return bytes(data)


with tempfile.TemporaryDirectory() as folder:
    home = Path(folder)
    files = [("Test Manga v01.cbz", volume(home / "1.cbz", 1, damaged=3)), ("Test Manga v02.cbz", volume(home / "2.cbz", 2)),
             ("Test Manga v03.cbr", b"Rar!" * 5000), ("Test Manga v04.cbz", random.Random(4).randbytes(300_000))]
    whole = b"".join(d for _, d in files)
    seeder = net.Seeder(net.benc({b"name": b"Test Manga v01-04", b"piece length": net.PIECE,
        b"files": [{b"length": len(d), b"path": [n.encode()]} for n, d in files],
        b"pieces": b"".join(hashlib.sha1(whole[i:i + net.PIECE]).digest() for i in range(0, len(whole), net.PIECE))}), whole)
    magnet = f"magnet:?xt=urn:btih:{seeder.hash.hex()}&tr=udp://127.0.0.1:{seeder.udp.getsockname()[1]}/announce"
    with subprocess.Popen([os.path.abspath(sys.argv[2]), "--port", "0", "--trackers", os.devnull, "--cache", str(home / "cache")],
                          stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True) as engine:
        try:
            port = engine.stdout.readline().strip().rsplit(":", 1)[1].strip("/")
            code = subprocess.run([os.path.abspath(sys.argv[1]), port, seeder.hash.hex(), str(home / "2.cbz"), magnet], timeout=110).returncode
        finally:
            engine.terminate()
            engine.wait()
sys.exit(code)
