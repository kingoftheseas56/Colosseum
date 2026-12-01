"""Fill the spike template with tunables and render wide.png + close.png (throwaway)."""
import json, os, subprocess, sys

here = os.path.dirname(os.path.abspath(__file__))
tun = {
    "WOODTINT": "#6a8aa8", "BACKTINT": "#5c7891", "LAMP": "#ffcb92",
    "LAMPB": "6.5", "LAMPFADE": "0.6", "FILLB": "0.06", "EXPOSURE": "0.9", "PROBE": "0.3",
    "LAMPTILT": "58", "CONE": "95", "INNER": "25", "TONEMAP": "TonemapModeAces", "SPACING": "32", "KEYB": "2.2", "SAT": "1.12", "CONTRAST": "1.06", "AO": "100", "COVERROUGH": "0.62", "COVERSPEC": "0.22", "BLOOM": "0.03", "STRIP": "1.5, 0.78, 0.26", "GLOW": "false", "CONTACT": "0.6", "GLOWMIN": "1.8", "WINW": "1280", "WINH": "720", "LIGHTLO": "0", "LIGHTHI": "99", "SPLIT": "0", "GAP": "4.5", "PAD": "5.5", "BOARD": "3", "TRUESCALE": "false", "LETTERING": "false",
    "LETTERFONT": "file:///D:/Colosseum-Universes-Master/assets/fonts/cinzel/Cinzel-Variable.ttf", "LETTERSIZE": "0.8", "LETTERCAPS": "Font.MixedCase",
    "GILT": "#d9b468", "GILTMETAL": "0.25", "GILTGLOW": "0.55, 0.47, 0.32", "LETTERWEIGHT": "Font.Normal", "FILLCOLOR": "#ffdcb8", "CLEAR": "0.2", "SHX": "0.03", "SHY": "0.05", "OVERLAY": "false", "PAPER": "true", "PAPERH": "0.78", "INKSIZE": "0.46", "INK": "#2a1709", "CLEARROUGH": "0.32", "KEYCOLOR": "#ffd2a0", "LETTERSHADOW": "#00000000", "TILE": "48", "ROUGH": "0.72",
    "WOODDIFF": "file:///D:/Colosseum-Universes-Master/qml/dexter/materials/wood-mahogany.jpg",
    "WOODROUGH": "file:///D:/Colosseum-Universes-Master/qml/dexter/materials/wood-roughness.jpg",
    "WOODNORM": "file:///D:/Colosseum-Universes-Master/qml/dexter/materials/wood-normal.png",
}
for arg in sys.argv[1:]:
    k, v = arg.split("=", 1)
    tun[k] = v
src = open(os.path.join(here, tun.get("TEMPLATE", "shelf.template.qml")), encoding="utf-8").read()
src = src.replace("__BANDS__", open(os.path.join(here, tun.get("BANDSFILE", "bands.json")), encoding="utf-8").read().strip())
src = src.replace("__LEVELS__", open(os.path.join(here, "levels.json"), encoding="utf-8").read().strip())
src = src.replace("__OUT__", here.replace(os.sep, "/"))
for k, v in tun.items():
    src = src.replace("__%s__" % k, v)
assert "__" not in src, [l for l in src.splitlines() if "__" in l][:3]
qml = os.path.join(here, "shelf.qml")
open(qml, "w", encoding="utf-8").write(src)
tag = tun.get("TAG", "")
for f in ("wide.png", "close.png"):
    p = os.path.join(here, f)
    if os.path.exists(p):
        os.remove(p)
env = dict(os.environ)
env["QT_FORCE_STDERR_LOGGING"] = "1"
env["PATH"] = r"C:\Qt\6.11.1\msvc2022_64\bin;" + env["PATH"]
r = subprocess.run([r"C:\Qt\6.11.1\msvc2022_64\bin\qml.exe", qml], cwd=here, env=env, capture_output=True, text=True, timeout=120)
print((r.stdout + r.stderr)[-3000:])
import shutil
for f in ("wide", "close"):
    if tag and os.path.exists(os.path.join(here, f + ".png")): shutil.copy(os.path.join(here, f + ".png"), os.path.join(here, f + "-" + tag + ".png"))
print("wide:", os.path.exists(os.path.join(here, "wide.png")), "close:", os.path.exists(os.path.join(here, "close.png")))
