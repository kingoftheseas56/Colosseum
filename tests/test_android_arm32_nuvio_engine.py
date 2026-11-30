"""Fixture regressions for the experimental ARMv7 hardened-engine gate.

These are structural fixtures, not real engine provenance or runtime proof.
"""
import hashlib
import struct
import tempfile
import unittest
from pathlib import Path

from test_android_arm32_qualification import ABI, APP, HOST, ENGINE, elf32
from test_android_apk_qualification import make_apk, qualify_apk
from verify_nuvio_hardened_artifact import (
    REQUIRED_API_EXPORTS, elf_matches_abi, elf_dynamic_exports_and_alignment,
)


def engine_elf(abi=ABI, *, align=16384, names=None, flags=0x05000200,
               symbol_info=0x12, shndx=1, visibility=0, extra=b""):
    """ELF32/64 fixture with a load segment, dynamic symbols and strings."""
    arm32 = abi == ABI
    names = sorted(REQUIRED_API_EXPORTS if names is None else names)
    strings = bytearray(b"\0")
    entries = []
    for name in names:
        off = len(strings)
        strings.extend(name.encode("ascii") + b"\0")
        if arm32:
            entries.append(struct.pack("<IIIBBH", off, 0x100, 4, symbol_info, visibility, shndx))
        else:
            entries.append(struct.pack("<IBBHQQ", off, symbol_info, visibility, shndx, 0x100, 4))
    eh, ph, sh, sym = (52, 32, 40, 16) if arm32 else (64, 56, 64, 24)
    str_off = eh + ph
    sym_off = str_off + len(strings)
    symbols = bytes(sym) + b"".join(entries)
    sh_off = sym_off + len(symbols)
    total = sh_off + 3 * sh + len(extra)
    header = bytearray(eh)
    header[:7] = b"\x7fELF" + bytes((1 if arm32 else 2, 1, 1))
    struct.pack_into("<HHI", header, 16, 3, 40 if arm32 else 183, 1)
    if arm32:
        struct.pack_into("<II", header, 28, eh, sh_off)
        struct.pack_into("<I", header, 36, flags)
        struct.pack_into("<6H", header, 40, eh, ph, 1, sh, 3, 0)
        load = struct.pack("<8I", 1, 0, 0, 0, total, total, 5, align)
        sections = bytes(sh) + struct.pack("<10I", 0, 3, 0, 0, str_off, len(strings), 0, 0, 1, 0)
        sections += struct.pack("<10I", 0, 11, 0, 0, sym_off, len(symbols), 1, 1, 4, sym)
    else:
        struct.pack_into("<QQ", header, 32, eh, sh_off)
        struct.pack_into("<6H", header, 52, eh, ph, 1, sh, 3, 0)
        load = struct.pack("<II6Q", 1, 5, 0, 0, 0, total, total, align)
        sections = bytes(sh) + struct.pack("<IIQQQQIIQQ", 0, 3, 0, 0, str_off, len(strings), 0, 0, 1, 0)
        sections += struct.pack("<IIQQQQIIQQ", 0, 11, 0, 0, sym_off, len(symbols), 1, 1, 8, sym)
    return bytes(header) + load + strings + symbols + sections + extra


class EngineGateTests(unittest.TestCase):
    def test_abi_class_and_arm_flags(self):
        arm = engine_elf()
        aarch = engine_elf("arm64-v8a")
        self.assertTrue(elf_matches_abi(arm, ABI))
        self.assertFalse(elf_matches_abi(arm, "arm64-v8a"))
        self.assertTrue(elf_matches_abi(aarch, "arm64-v8a"))
        self.assertFalse(elf_matches_abi(aarch, ABI))
        self.assertFalse(elf_matches_abi(engine_elf(flags=0x05000400), ABI))

    def test_dynamic_exports_both_classes(self):
        for abi in (ABI, "arm64-v8a"):
            with self.subTest(abi=abi):
                exports, aligned = elf_dynamic_exports_and_alignment(engine_elf(abi))
                self.assertTrue(aligned)
                self.assertEqual(REQUIRED_API_EXPORTS, exports)
                for bad in (engine_elf(abi, symbol_info=0x02),
                            engine_elf(abi, shndx=0),
                            engine_elf(abi, visibility=2)):
                    self.assertFalse(REQUIRED_API_EXPORTS.issubset(
                        elf_dynamic_exports_and_alignment(bad)[0]))
                for bad in (engine_elf(abi, align=4096),
                            engine_elf(abi, align=24576),
                            engine_elf(abi)[:-1]):
                    self.assertFalse(elf_dynamic_exports_and_alignment(bad)[1])

    def test_apk_engine_requires_explicit_exact_validated_member(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            library = root / "libnuvio_engine.so"
            apk = root / "candidate.apk"
            good = engine_elf()
            library.write_bytes(good)
            base = {APP: elf32(), HOST: elf32()}
            make_apk(apk, libs={**base, ENGINE: good})
            report = qualify_apk.inspect_apk(str(apk), str(library), abi=ABI)
            self.assertTrue(report["engineMemberPresent"])
            self.assertEqual(hashlib.sha256(good).hexdigest(),
                             report["engineNativeLibrary"]["sha256"])
            with self.assertRaises(ValueError):
                qualify_apk.inspect_apk(str(apk), abi=ABI)
            for invalid in (base, {**base, ENGINE: engine_elf(extra=b"x")},
                            {**base, ENGINE: engine_elf(names=set())},
                            {**base, ENGINE: engine_elf("arm64-v8a")}):
                make_apk(apk, libs=invalid)
                with self.assertRaises(ValueError):
                    qualify_apk.inspect_apk(str(apk), str(library), abi=ABI)
            bad = engine_elf(names=set())
            library.write_bytes(bad)
            make_apk(apk, libs={**base, ENGINE: bad})
            with self.assertRaisesRegex(ValueError, "hardened ELF/export"):
                qualify_apk.inspect_apk(str(apk), str(library), abi=ABI)


if __name__ == "__main__":
    unittest.main()
