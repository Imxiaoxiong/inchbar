"""Freeze the embedded helper's single-provider list into the app at build time."""
import pathlib
import re
import subprocess
import sys

if sys.argv[1] == "--empty":
    ids = []
elif sys.argv[1] == "--fixture":
    ids = ["antigravity", "claude", "codex", "doubao", "gemini", "kimi"]
else:
    result = subprocess.run([sys.argv[1], "usage", "--help"], text=True, check=True,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=12)
    options = re.search(r"\[--provider ([a-z0-9|\-]+)\]", result.stdout)
    if not options:
        raise SystemExit("Cannot read the quota helper's provider list")
    ids = sorted(set(options[1].split("|")) - {"both", "all"})
    if not {"codex", "gemini", "claude", "antigravity"}.issubset(ids) or any(
            not re.fullmatch("[a-z0-9][a-z0-9-]{0,47}", x) for x in ids):
        raise SystemExit("Unexpected quota provider identifiers")
source = "enum ServiceDirectory {\n  static let ids: [String] = [\n" + "".join(
    f'    "{key}",\n' for key in ids) + "  ]\n  static let supported = Set(ids)\n}\n"
pathlib.Path(sys.argv[2]).write_text(source, encoding="utf-8")
print("Single-provider quota catalog", len(ids))
