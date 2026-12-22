"""Loopback interoperability check for colosseum-stream. Requires Python libtorrent."""
import hashlib
import json
import os
from pathlib import Path
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request

import libtorrent as lt


def announce(tracker, peer_port):
    # Minimal BEP 15 tracker returning only the test seeder.
    while True:
        try:
            packet, addr = tracker.recvfrom(2048)
        except OSError:
            return
        action, transaction = struct.unpack_from("!II", packet, 8)
        reply = struct.pack("!II", action, transaction)
        if action == 0:
            reply += struct.pack("!Q", 1234)
        elif action == 1:
            reply += struct.pack("!III4sH", 120, 0, 1, socket.inet_aton("127.0.0.1"), peer_port)
        tracker.sendto(reply, addr)


def check(binary, encrypted, root, tracker):
    data = os.urandom(512 * 1024 + 73)
    (root / "fixture.bin").write_bytes(data)
    piece = 65536
    info = {b"name": b"fixture.bin", b"length": len(data), b"piece length": piece,
            b"pieces": b"".join(hashlib.sha1(data[i:i+piece]).digest() for i in range(0, len(data), piece))}
    torrent = lt.torrent_info({b"info": info})
    policy = lt.enc_policy.forced if encrypted else lt.enc_policy.disabled
    session = lt.session({"listen_interfaces": "127.0.0.1:0", "enable_dht": False,
                          "enable_lsd": False, "enable_upnp": False, "enable_natpmp": False,
                          "in_enc_policy": int(policy), "allowed_enc_level": int(lt.enc_level.rc4)})
    params = lt.add_torrent_params()
    params.ti = torrent
    params.save_path = str(root)
    handle = session.add_torrent(params)
    deadline = time.monotonic() + 10
    while not handle.status().is_seeding or not session.listen_port():
        if time.monotonic() > deadline:
            raise TimeoutError("test seeder failed to start")
        time.sleep(0.05)
    threading.Thread(target=announce, args=(tracker, session.listen_port()), daemon=True).start()
    trackers = root / "trackers.txt"
    trackers.write_text(f"udp://127.0.0.1:{tracker.getsockname()[1]}/announce\n")
    with subprocess.Popen([binary, "--port", "0", "--trackers", str(trackers)],
                          stdout=subprocess.PIPE, text=True) as server:
        try:
            base = server.stdout.readline().strip().split()[-1] + "/" + str(torrent.info_hash())
            with urllib.request.urlopen(base + "/create", timeout=35) as response:
                assert json.load(response)["files"][0]["length"] == len(data)
            peer, = handle.get_peer_info()
            assert bool(peer.flags & lt.peer_info.rc4_encrypted) == encrypted
            for start, end in [(13001, 201234), (410003, len(data)-1), (0, len(data)-1)]:
                request = urllib.request.Request(base + "/0", headers={"Range": f"bytes={start}-{end}"})
                with urllib.request.urlopen(request, timeout=15) as response:
                    assert response.read() == data[start:end+1]
            print("PASS", "encrypted-only" if encrypted else "plaintext-only", flush=True)
        finally:
            server.terminate()


if __name__ == "__main__":
    for mode in (False, True):
        with tempfile.TemporaryDirectory() as folder, socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
            udp.bind(("127.0.0.1", 0))
            check(sys.argv[1], mode, Path(folder), udp)
