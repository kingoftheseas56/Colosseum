"""Windows standalone probe. Requires FFmpeg, Pillow and the Developer Edition libmpv."""
import ctypes as c
from pathlib import Path
import struct
import subprocess
import tempfile
import time

from PIL import Image

mpv = c.CDLL(str(Path(__file__).resolve().parents[3] / "native/build-msvc/libmpv-2.dll"))
mpv.mpv_create.restype = c.c_void_p
mpv.mpv_get_property_string.restype = c.c_void_p


def check(code):
    if code < 0:
        raise RuntimeError(f"mpv error {code}")


def probe(path, profile, gamma):
    handle = c.c_void_p(mpv.mpv_create())
    if not handle:
        raise RuntimeError("mpv_create failed")

    def read(key):
        ptr = mpv.mpv_get_property_string(handle, key.encode())
        if not ptr:
            return None
        try:
            return c.string_at(ptr).decode()
        finally:
            mpv.mpv_free(c.c_void_p(ptr))

    def command(*args):
        argv = (c.c_char_p * (len(args) + 1))(*(str(arg).encode() for arg in args))
        check(mpv.mpv_command(handle, argv))

    try:
        options = {"vo": "null" if profile else "gpu-next", "pause": "yes",
                   "gpu-context": "d3d11", "window-minimized": "yes", "audio": "no",
                   "target-prim": "bt.709", "target-trc": "bt.1886",
                   "tone-mapping": "auto", "target-peak": "auto"}
        for key, value in options.items():
            check(mpv.mpv_set_option_string(handle, key.encode(), value.encode()))
        check(mpv.mpv_initialize(handle))
        command("loadfile", path)
        deadline = time.monotonic() + 10
        while not read("video-out-params/w") and time.monotonic() < deadline:
            time.sleep(.05)
        dv = read("current-tracks/video/dolby-vision-profile")
        print(path.name, "track DV", dv, "transfer", read("video-params/gamma"), flush=True)
        assert read("video-out-params/w") == "256"
        assert int(dv or 0) == profile
        if profile:
            return
        assert read("video-params/gamma") == gamma
        assert read("current-vo") == "gpu-next"
        assert read("target-prim") == "bt.709" and read("target-trc") == "bt.1886"
        target = path.with_suffix(".png")
        command("screenshot-to-file", target, "window")
        with Image.open(target) as shot:
            rgb = shot.convert("RGB")
            samples = [rgb.getpixel(((2*i+1)*rgb.width//16, rgb.height//2)) for i in range(8)]
        levels = [round(sum(pixel)/3) for pixel in samples]
        print(gamma, "SDR window levels", levels, flush=True)
        assert all(max(p)-min(p) <= 4 for p in samples)
        assert levels[0] <= 5 and levels[-1] >= 220
        assert sorted(levels) == levels and len(set(levels)) >= 6
        # An unchanged legal-to-full-range ramp also passes the endpoint tests.
        assert max(abs(y - 255*i/7) for i, y in enumerate(levels)) > 10
        return levels
    finally:
        mpv.mpv_terminate_destroy(handle)


def dv_record(base, profile):
    # Configuration metadata only, no RPU. moov follows mdat so offsets stay valid.
    data = bytearray(base.read_bytes())
    pos = data.index(b"moov", data.index(b"mdat"))
    for box in (b"moov", b"trak", b"mdia", b"minf", b"stbl", b"stsd", b"hvc1"):
        pos = data.index(box, pos) - 4
        size, = struct.unpack_from(">I", data, pos)
        struct.pack_into(">I", data, pos, size + 32)
    record = struct.pack(">I4sBBBBB19x", 32, b"dvvC" if profile == 8 else b"dvcC",
                         1, 0, profile << 1, 5 | (3 << 3), 16 if profile == 8 else 0)
    data[pos+size:pos+size] = record
    path = base.with_name(f"dv{profile}.mp4")
    path.write_bytes(data)
    probe(path, profile, None)


def main():
    with tempfile.TemporaryDirectory() as tmp:
        results = {}
        for gamma, trc, transfer in (("pq", "smpte2084", 16), ("hlg", "arib-std-b67", 18)):
            path = Path(tmp) / f"{gamma}.mp4"
            # Eight equal-width legal-range neutral steps, including black and white.
            ramp = "nullsrc=s=256x128:r=1,format=yuv420p10le,geq=lum='64+round(876*floor(X/32)/7)':cb=512:cr=512"
            subprocess.run(["ffmpeg", "-v", "error", "-f", "lavfi", "-i", ramp,
                            "-vf", f"setparams=color_primaries=bt2020:color_trc={trc}:colorspace=bt2020nc",
                            "-frames:v", "2", "-c:v", "libx265", "-tag:v", "hvc1",
                            "-x265-params", f"pools=1:log-level=error:lossless=1:colorprim=9:transfer={transfer}:colormatrix=9",
                            "-color_range", "tv", "-colorspace", "bt2020nc",
                            "-color_primaries", "bt2020", "-color_trc", trc, path], check=True)
            if gamma == "pq":
                for profile in (5, 8):
                    dv_record(path, profile)
            results[gamma] = probe(path, 0, gamma)
        assert max(abs(a-b) for a, b in zip(results["pq"], results["hlg"])) > 5


if __name__ == "__main__":
    main()
