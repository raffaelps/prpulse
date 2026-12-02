"""Apply validated release metadata without modifying the source Info.plist."""
import base64
import os
from pathlib import Path
import plistlib
import re
import sys

target = Path(sys.argv[1])
with target.open("rb") as stream:
    info = plistlib.load(stream)
version = os.environ.get("PRPULSE_VERSION", info["CFBundleShortVersionString"])
build = os.environ.get("PRPULSE_BUILD", info["CFBundleVersion"])
if not re.fullmatch(r"\d+\.\d+\.\d+", version) or not re.fullmatch(r"[1-9]\d*", build):
    raise SystemExit("Version must be x.y.z and build must be a positive integer.")
key_file = Path(__file__).resolve().parent.parent / "Resources/SparklePublicKey.txt"
key = os.environ.get("SPARKLE_PUBLIC_KEY", "").strip() or key_file.read_text().strip()
if key:
    try:
        valid = len(base64.b64decode(key, validate=True)) == 32
    except ValueError:
        valid = False
    if not valid:
        raise SystemExit("Invalid Sparkle Ed25519 public key.")
if os.environ.get("PRPULSE_DISTRIBUTION") == "1":
    if os.environ.get("PRPULSE_OFFLINE_BUILD") == "1" or not key:
        raise SystemExit("Distribution requires Sparkle and its signing public key. Run scripts/publish.sh first.")
info.update(CFBundleShortVersionString=version, CFBundleVersion=build, SUPublicEDKey=key)
with target.open("wb") as stream:
    plistlib.dump(info, stream)
