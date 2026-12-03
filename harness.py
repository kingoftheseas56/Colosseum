#!/usr/bin/env python3
"""Repository-relative entry point; Python 3.11+, standard library only."""
from pathlib import Path
import runpy
import sys

root = Path(__file__).resolve().parent
entry = root / "tools/colosseum-harness/run.py"
sys.path.insert(0, str(entry.parent))
sys.argv = [str(entry), "--root", str(root), *sys.argv[1:]]
runpy.run_path(str(entry), run_name="__main__")
