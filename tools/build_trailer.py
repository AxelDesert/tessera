"""Build the self-playing Tessera trailer.

    python tools/build_trailer.py [path/to/LOVE]

Produces:
    builds/tessera_trailer.love       (run with: love tessera_trailer.love)
    builds/tessera_trailer/Tessera Trailer.exe  (+ LOVE DLLs, double-click to play)

The .love contains a trailer.flag file, so it always starts in trailer mode.
build() is also used by tools/build_showcase.py.
"""
import os
import shutil
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LOVE = r"C:\Program Files\LOVE"
OUT = os.path.join(ROOT, "builds")
DIRS = ["core", "ui", "assets", "audio"]
FILES = ["main.lua", "conf.lua", "trailer.lua", "showcase.lua"]
DLLS = ["SDL2.dll", "OpenAL32.dll", "love.dll", "lua51.dll", "mpg123.dll", "msvcp120.dll", "msvcr120.dll"]


def build(name, exe_name, flags, love_dir=LOVE):
    """flags: {filename: text} written into the .love (e.g. trailer.flag)."""
    os.makedirs(OUT, exist_ok=True)
    love_path = os.path.join(OUT, name + ".love")
    with zipfile.ZipFile(love_path, "w", zipfile.ZIP_DEFLATED) as z:
        for f in FILES:
            z.write(os.path.join(ROOT, f), f)
        for d in DIRS:
            for base, _, names in os.walk(os.path.join(ROOT, d)):
                for n in names:
                    full = os.path.join(base, n)
                    z.write(full, os.path.relpath(full, ROOT).replace(os.sep, "/"))
        for fname, text in flags.items():
            z.writestr(fname, text)
    print("wrote", love_path)

    exe_dir = os.path.join(OUT, name)
    if os.path.isdir(exe_dir):
        shutil.rmtree(exe_dir)
    os.makedirs(exe_dir)
    exe = os.path.join(exe_dir, exe_name + ".exe")
    with open(exe, "wb") as out:
        for src in (os.path.join(love_dir, "love.exe"), love_path):
            with open(src, "rb") as f:
                shutil.copyfileobj(f, out)
    for dll in DLLS:
        shutil.copy2(os.path.join(love_dir, dll), exe_dir)
    shutil.copy2(os.path.join(love_dir, "license.txt"), os.path.join(exe_dir, "love-license.txt"))
    print("wrote", exe)


if __name__ == "__main__":
    build("tessera_trailer", "Tessera Trailer", {"trailer.flag": "autoplay\n"},
          sys.argv[1] if len(sys.argv) > 1 else LOVE)
