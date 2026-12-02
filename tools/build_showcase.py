"""Build the four showcase scenes (see showcase.lua), one exe each.

    python tools/build_showcase.py [path/to/LOVE]

Produces builds/tessera_<mode>/Tessera <Mode>.exe for
    scored, bank, scored_colors, bank_colors
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from build_trailer import LOVE, build  # noqa: E402

MODES = {
    "scored": "Tessera Scored",
    "bank": "Tessera Bank",
    "scored_colors": "Tessera Scored Colors",
    "bank_colors": "Tessera Bank Colors",
}

if __name__ == "__main__":
    love_dir = sys.argv[1] if len(sys.argv) > 1 else LOVE
    for mode, exe in MODES.items():
        build("tessera_" + mode, exe, {"showcase.flag": mode + "\n"}, love_dir)
