"""What plays next: chapters of one torrent, and a song from another. Has its own small seeder.

python streamengine_next_files.py <colosseum-stream> [seconds the current chapter plays, default 10] [--measure]
--measure reports times without requiring the /next route, to compare an older engine.
"""
import hashlib
import json
import os
from pathlib import Path
import random
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request

RATE = 300 * 1024      # what the only sender gives us
CHAPTER = 1536 * 1024 + 77
PIECE = 65536


def benc(v):
    if isinstance(v, int):
        return b"i%de" % v
    if isinstance(v, bytes):
        return b"%d:" % len(v) + v
    if isinstance(v, list):
        return b"l" + b"".join(map(benc, v)) + b"e"
    return b"d" + b"".join(benc(k) + benc(v[k]) for k in sorted(v)) + b"e"


class Seeder:
    """One plain TCP sender at RATE, and the tracker that knows only it."""

    def __init__(self, info, whole):
        self.info, self.whole, self.sent, self.free = info, whole, 0, 0.0
        self.cancelled = threading.Event()
        self.hash = hashlib.sha1(info).digest()
        self.lock = threading.Lock()
        self.tcp = socket.create_server(("127.0.0.1", 0))
        self.udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.udp.bind(("127.0.0.1", 0))
        for f in (self.track, self.accept):
            threading.Thread(target=f, daemon=True).start()

    def track(self):
        while True:
            try:
                packet, addr = self.udp.recvfrom(2048)
            except OSError:
                continue
            action, tid = struct.unpack_from("!II", packet, 8)
            reply = struct.pack("!II", action, tid)
            reply += struct.pack("!Q", 1234) if action == 0 else struct.pack(
                "!III4sH", 120, 0, 1, socket.inet_aton("127.0.0.1"), self.tcp.getsockname()[1])
            self.udp.sendto(reply, addr)

    def accept(self):
        while True:
            c, _ = self.tcp.accept()
            threading.Thread(target=self.serve, args=(c,), daemon=True).start()

    def serve(self, c):
        def exactly(n):
            b = b""
            while len(b) < n:
                got = c.recv(n - len(b))
                if not got:
                    raise OSError
                b += got
            return b

        def message(kind, body=b""):
            c.sendall(struct.pack("!IB", len(body) + 1, kind) + body)

        try:
            hello = exactly(68)
            if hello[:20] != b"\x13BitTorrent protocol" or hello[28:48] != self.hash:
                return c.close()
            c.sendall(hello[:20] + bytes([0, 0, 0, 0, 0, 0x10, 0, 0]) + self.hash + b"-TEST00-" + os.urandom(6).hex().encode())
            message(20, b"\0" + benc({b"m": {b"ut_metadata": 2}, b"metadata_size": len(self.info)}))
            n = -(-len(self.whole) // PIECE)
            message(5, int("1" * n + "0" * (-n % 8), 2).to_bytes((n + 7) // 8, "big"))
            message(1)
            theirs = 0
            while True:
                size, = struct.unpack("!I", exactly(4))
                if not size:
                    continue
                m = exactly(size)
                if m[0] == 20 and m[1] == 0:
                    theirs = int(m.split(b"11:ut_metadatai", 1)[1].split(b"e", 1)[0])
                elif m[0] == 20 and b"8:msg_typei0e" in m:
                    k = int(m.split(b"5:piecei", 1)[1].split(b"e", 1)[0])
                    message(20, bytes([theirs]) + benc({b"msg_type": 1, b"piece": k, b"total_size": len(self.info)})
                            + self.info[k * 16384:(k + 1) * 16384])
                elif m[0] == 8:
                    self.cancelled.set()
                elif m[0] == 6:
                    i, at, length = struct.unpack("!III", m[1:13])
                    with self.lock:            # share one slow line
                        self.free = max(self.free, time.monotonic()) + length / RATE
                        until = self.free
                        self.sent += length
                    time.sleep(max(0, until - time.monotonic()))
                    message(7, m[1:9] + self.whole[i * PIECE + at:i * PIECE + at + length])
        except (OSError, IndexError):
            c.close()


class Torrent:
    def __init__(self, server, name, files):
        self.server = server
        self.data = [random.Random(f"{name}{i}").randbytes(CHAPTER) for i in range(files)]
        whole = b"".join(self.data)
        self.seeder = Seeder(benc({
            b"name": name.encode(), b"piece length": PIECE,
            b"files": [{b"length": CHAPTER, b"path": [f"{i}.mp3".encode()]} for i in range(files)],
            b"pieces": b"".join(hashlib.sha1(whole[i:i+PIECE]).digest() for i in range(0, len(whole), PIECE))}), whole)
        self.hash = self.seeder.hash.hex()
        self.magnet = f"magnet:?xt=urn:btih:{self.hash}&tr=udp://127.0.0.1:{self.seeder.udp.getsockname()[1]}/announce"

    def call(self, what, body=None):
        with urllib.request.urlopen(f"{self.server}/{self.hash}/{what}", data=body, timeout=60) as r:
            return r.read()

    def create(self):
        self.call("create", json.dumps(self.magnet).encode())

    def next(self, files):
        try:
            self.call("next", json.dumps({"files": files}).encode())
        except urllib.error.HTTPError:
            if "--measure" not in sys.argv:
                raise

    def sent(self):
        return self.seeder.sent

    def play(self, i):
        """Seconds to the first byte and to the whole file."""
        began = time.monotonic()
        with urllib.request.urlopen(f"{self.server}/{self.hash}/{i}", timeout=60) as r:
            got = r.read(1)
            first = time.monotonic() - began
            got += r.read()
        assert got == self.data[i], "wrong bytes"
        return round(first, 2), round(time.monotonic() - began, 2)


def main():
    playing = float(sys.argv[2]) if len(sys.argv) > 2 and sys.argv[2][0] != "-" else 10
    strict = "--measure" not in sys.argv
    with tempfile.TemporaryDirectory() as folder, subprocess.Popen(
            [sys.argv[1], "--port", "0", "--trackers", os.devnull, "--cache", str(Path(folder) / "cache")],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True) as server:
        try:
            url = server.stdout.readline().strip().split()[-1]
            book, song = Torrent(url, "book", 5), Torrent(url, "song", 3)
            book.create()
            print("first chapter", book.play(0), flush=True)
            book.next([1, 2])
            if strict:
                song.create()
                song.next([2])
            time.sleep(playing)
            following, other = book.play(1), None
            if not strict:
                song.create()
            other = song.play(2)
            print(f"after {playing:.0f}s: next chapter {following}, song from another torrent {other}", flush=True)
            if strict:
                assert following[1] < 1 and other[1] < 1, "the next file was not ready"
                assert song.sent() < 2 * CHAPTER, "fetched songs nobody asked for"
                book.next([])
                time.sleep(1)
                before = book.sent()
                time.sleep(2)
                assert book.sent() - before < 65536, "kept downloading after the player stopped"
                print("PASS next chapter and next song are ready, and nothing else is fetched")
        finally:
            server.terminate()
            server.wait()


if __name__ == "__main__":
    main()
