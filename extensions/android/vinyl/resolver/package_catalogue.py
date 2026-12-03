"""Assemble the desktop provider and its locked pure-Python packages for Android."""
from pathlib import Path
import subprocess
import sys
import tempfile
import zipfile

source, output = map(Path, sys.argv[1:])
lock = source / "runtime-requirements.lock"
with tempfile.TemporaryDirectory() as tmp:
    # The desktop lock pins the CPython Windows accelerator. Android uses the
    # pure-Python wheel of that same release; all other pins are shared.
    mobile_lock = Path(tmp) / "requirements.lock"
    mobile_lock.write_text(lock.read_text().replace(
        "e4e81e09c1578b8df602e3db08b0b3ea0a6947ad612f52bf8dc5ea8d47691f0c",
        "b6b751274acb69d77b3323d6b7dbaa3c7fdfc1eb829b7eb61d262f32e1af9685"))
    subprocess.run([sys.executable, "-m", "pip", "download", "--require-hashes",
                    "--only-binary=:all:", "--platform", "any", "--no-deps",
                    "-r", str(mobile_lock), "-d", tmp], check=True)
    output.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(output, "w", zipfile.ZIP_DEFLATED) as dest:
        dest.write(source / "provider.py", "provider.py")
        for wheel in sorted(Path(tmp).glob("*.whl")):
            with zipfile.ZipFile(wheel) as package:
                for entry in package.namelist():
                    if not entry.endswith("/"):
                        dest.writestr(entry, package.read(entry))
