"""the game version tools work on by default: the newest game in ``versions/`` (a folder with ``BrawlhallaAir.swf``),
or, with none installed, the version the layer's names are written in (``src/platform/names-version.txt``).

    python tools/game_version.py        # prints it
"""

from __future__ import annotations

from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
NAMES_FILE = Path("src") / "platform" / "names-version.txt"


def order(version: str) -> list:
    return [int(x) if x.isdigit() else x for x in version.split(".")]


def installed(root: Path = ROOT) -> list[str]:
    folder = root / "versions"
    found = [d.name for d in folder.iterdir() if (d / "BrawlhallaAir.swf").is_file()] if folder.is_dir() else []
    return sorted(found, key=order)


def layer(root: Path = ROOT) -> str:
    return (root / NAMES_FILE).read_text(encoding="utf-8").strip()


def current(root: Path = ROOT) -> str:
    found = installed(root)
    return found[-1] if found else layer(root)


if __name__ == "__main__":
    print(current())
    sys.exit(0)
