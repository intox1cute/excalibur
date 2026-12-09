"""where Excalibur's layer and server come from: the ``main`` branch checked out next to this folder as ``excalibur`` and
the server as ``excalibur-server`` (or EXCALIBUR_LAYER_DIR / EXCALIBUR_SERVER_DIR), each at its current commit (or
EXCALIBUR_LAYER_COMMIT / EXCALIBUR_SERVER_COMMIT).

    python tools/pins.py        # prints them
"""
from __future__ import annotations

import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LAYER_DIR = Path(os.environ.get("EXCALIBUR_LAYER_DIR") or ROOT.parent / "excalibur")
SERVER_DIR = Path(os.environ.get("EXCALIBUR_SERVER_DIR") or ROOT.parent / "excalibur-server")
LAYER_BRANCH = os.environ.get("EXCALIBUR_LAYER_BRANCH") or "main"


def head(repo: Path, ref: str) -> str:
    try:
        out = subprocess.run(["git", "-C", str(repo), "rev-parse", "--short=8", ref], capture_output=True, text=True)
    except OSError:
        return ref
    return out.stdout.strip() if out.returncode == 0 else ref


def pins() -> dict[str, str]:
    return {"repo": str(LAYER_DIR), "branch": LAYER_BRANCH,
            "commit": os.environ.get("EXCALIBUR_LAYER_COMMIT") or head(LAYER_DIR, LAYER_BRANCH),
            "server-repo": str(SERVER_DIR),
            "server-commit": os.environ.get("EXCALIBUR_SERVER_COMMIT") or head(SERVER_DIR, "HEAD")}


if __name__ == "__main__":
    for key, value in pins().items():
        print(f"{key}: {value}")
    sys.exit(0)
