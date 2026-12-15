"""ARM32 reduced-scope package and loader-metadata regression fixtures."""
import struct
import tempfile
import unittest
from pathlib import Path

from test_android_apk_qualification import make_apk, elf, qualify_apk
from verify_android_apk_runtime_bundle import verify_elf_version_dependencies

ABI = "armeabi-v7a"
APP = f"lib/{ABI}/libcolosseum_{ABI}.so"
HOST = f"lib/{ABI}/libcolosseum_nuvio_host_{ABI}.so"
ENGINE = f"lib/{ABI}/libnuvio_engine.so"


def elf32(machine=40, flags=0x05000200, align=4096, vaddr=0, needed="libcrypto_3.so",
          version_library="libcrypto_3.so"):
    # LOAD and DYNAMIC, mapped string table, version-needed record.
    header = bytearray(52)
    header[:6] = b"\x7fELF\x01\x01"
    struct.pack_into("<HH", header, 16, 3, machine)
    struct.pack_into("<I", header, 28, 52)
    struct.pack_into("<I", header, 36, flags)
    struct.pack_into("<HH", header, 42, 32, 2)
    dynoff, stroff, veroff = 116, 172, 224
    strings = b"\0" + needed.encode() + b"\0" + version_library.encode() + b"\0"
    size = 240
    load = struct.pack("<8I", 1, 0, vaddr, vaddr, size, size, 5, align)
    dynamic = struct.pack("<8I", 2, dynoff, vaddr + dynoff, vaddr + dynoff, 48, 48, 6, 4)
    blob = bytearray(header + load + dynamic)
    blob.extend(bytes(size - len(blob)))
    for i, (tag, value) in enumerate([(1, 1), (5, vaddr + stroff), (10, len(strings)),
                                       (0x6ffffffe, vaddr + veroff), (0x6fffffff, 1), (0, 0)]):
        struct.pack_into("<iI", blob, dynoff + 8 * i, tag, value)
    blob[stroff:stroff + len(strings)] = strings
    struct.pack_into("<HHIII", blob, veroff, 1, 0, len(needed) + 2, 0, 0)
    return bytes(blob)


class Arm32QualificationTests(unittest.TestCase):
    def test_loader_version_table_is_parsed_as_elf32(self):
        verify_elf_version_dependencies(elf32())
        with self.assertRaises(ValueError):
            verify_elf_version_dependencies(elf32(version_library="libcrypto.so"))
        with self.assertRaises(ValueError):
            verify_elf_version_dependencies(elf32(vaddr=1))

    def test_apk_requires_only_arm32_with_helper_and_no_engine(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / "test.apk"
            good = {APP: elf32(), HOST: elf32()}
            make_apk(p, libs=good)
            result = qualify_apk.inspect_apk(str(p), abi=ABI)
            self.assertEqual([ABI], result["abis"])
            self.assertFalse(result["engineMemberPresent"])
            for bad in ({APP: elf32()}, {**good, ENGINE: elf32()},
                        {**good, "lib/arm64-v8a/libc.so": elf()},
                        {**good, APP: elf()}, {**good, APP: elf32(machine=183)},
                        {**good, APP: elf32(flags=0x05000400)},
                        {**good, APP: elf32(align=1024)},
                        {**good, APP: elf32(vaddr=1)},
                        {**good, HOST: elf32() + b"proofWorkerStarted"},
                        {**good, "assets/libunexpected.so": elf32()}):
                with self.subTest(members=list(bad)):
                    make_apk(p, libs=bad)
                    with self.assertRaises(ValueError):
                        qualify_apk.inspect_apk(str(p), abi=ABI)

    def test_original_arm64_gate_does_not_accept_arm32(self):
        with self.assertRaises(ValueError):
            qualify_apk._elf_receipt("arm32.so", elf32())
        with self.assertRaises(ValueError):
            qualify_apk._elf_receipt("arm64.so", elf(align=4096))


if __name__ == "__main__":
    unittest.main()
