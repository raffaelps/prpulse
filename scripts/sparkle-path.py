"""Locate the SDK resolved and checksum-validated by SwiftPM, never other apps."""
from pathlib import Path
import sys

root = Path(__file__).resolve().parent.parent / ".build/artifacts"
kind = sys.argv[1]
if kind == "bin":
    candidates = sorted(root.rglob("generate_appcast"))
    candidates = [p.parent for p in candidates if p.parent.name == "bin"]
elif kind == "framework":
    candidates = [p for p in root.rglob("Sparkle.framework") if "macos" in str(p).lower() and (p / "Sparkle").exists()]
else:
    raise SystemExit("Usage: sparkle-path.py bin|framework")
if not candidates:
    raise SystemExit("Sparkle não resolvido. Execute swift package resolve com acesso à internet.")
print(candidates[0].resolve())
