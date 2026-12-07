#!/usr/bin/env python3
"""Cross-check node_visuals_* settings: code reads, settingtypes.txt, docs/SETTINGS.md.

Usage: settings_doc_check.py [MOD_DIR]   (default: parent of tools/)
Exit 1 when the three key sets differ. Compares keys only, not defaults.
"""
import re
import sys
from pathlib import Path

mod = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent
KEY = r"node_visuals_\w+"
READ = re.compile(r'(?:core|minetest)\.settings:get\w*\(\s*"(' + KEY + r')"')
DECL = re.compile(r"^(" + KEY + r")\s+\(", re.M)
DOC_ROW = re.compile(r"^\|\s*`(" + KEY + r")`", re.M)

read = {}
for path in sorted(mod.rglob("*.lua")):
    rel = path.relative_to(mod)
    if rel.parts[0] in ("tests", "lua_ls"):
        continue
    text = re.sub(r"--.*", "", path.read_text())
    for key in READ.findall(text):
        read.setdefault(key, set()).add(str(rel))
declared = set(DECL.findall((mod / "settingtypes.txt").read_text()))
documented = set(DOC_ROW.findall((mod / "docs" / "SETTINGS.md").read_text()))

sets = {"code": set(read), "settingtypes.txt": declared, "SETTINGS.md": documented}
for key in sorted(set().union(*sets.values())):
    missing = [n for n, s in sets.items() if key not in s]
    if missing:
        where = f" ({', '.join(sorted(read[key]))})" if key in read else ""
        print(f"{key}: missing from {', '.join(missing)}{where}")
print(f"{len(read)} read, {len(declared)} declared, {len(documented)} documented")
sys.exit(0 if sets["code"] == declared == documented else 1)
