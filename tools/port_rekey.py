"""moves the port's own sources to another game version's names.

    python tools/port_rekey.py --to 11.02                 # every source, from tools/port_base.py's BASE; then BASE = 11.02
    python tools/port_rekey.py --to 11.02 --check         # what would change; writes nothing
    python tools/port_rekey.py --from 11.00.49 --to 11.01.36 --only port/engine-heaps/src/port/engine/ReplaySimMain.hx

the tools, ``port/``, ``data/tools``, ``data/runtime`` and ``data/tests`` name game code by BASE's FFDec names (with
BASE's aliases), and ``excalibur/hooks-as3.json`` (and ``data/hooks-as3.test.json``) by BASE's FFDec and original names.
every name goes through the table the staged build uses (``tools/port_version_names.py``). a name without a match is
listed and left as it is. ``--only`` and ``--skip`` take paths relative to the repository; with ``--only`` BASE stays.
the report goes to ``build/rekey/<from>_to_<to>.txt``.
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))
from tools import port_base, port_platform, port_version_build, port_version_names

BASE_FILE = ROOT / "tools" / "port_base.py"
OVERRIDE_FILES = (ROOT / "excalibur" / "hooks-as3.json", ROOT / "data" / "hooks-as3.test.json")
MECHANICS_TESTS = {"test_port_version_names.py", "test_port_platform.py", "test_version_match.py",
                   "test_port_rekey.py"}
REPORT = ROOT / "build" / "rekey"


def source_files() -> list[Path]:
    files = [p for p in port_version_build.source_files() if p.suffix in port_version_build.TEXT]
    tests = ROOT / "data" / "tests"
    files += sorted(p for p in tests.rglob("*") if p.is_file() and p.suffix in port_version_build.TEXT
                    and "__pycache__" not in p.parts and "node_modules" not in p.parts
                    and p.name not in MECHANICS_TESTS)
    return files


def rel(path: Path) -> str:
    return path.relative_to(ROOT).as_posix()


def pick(files: list[Path], only: list[str], skip: list[str]) -> list[Path]:
    if only:
        wanted = {Path(p).as_posix() for p in only}
        files = [f for f in files if rel(f) in wanted]
        missing = wanted - {rel(f) for f in files}
        if missing:
            raise SystemExit(f"port_rekey: not a source file: {', '.join(sorted(missing))}")
    skipped = {Path(p).as_posix() for p in skip}
    return [f for f in files if rel(f) not in skipped]


def override_porter(src: str, dst: str) -> port_platform.Porter:
    return port_platform.Porter(port_platform.SymbolMap(src), port_platform.SymbolMap(dst),
                                port_version_names.matched_names(src, dst))


def set_base(version: str) -> None:
    text = BASE_FILE.read_text(encoding="utf-8")
    new = re.sub(r'^BASE = "[^"]*"$', f'BASE = "{version}"', text, count=1, flags=re.MULTILINE)
    if new == text and f'BASE = "{version}"' not in text:
        raise SystemExit(f"port_rekey: no BASE line in {BASE_FILE}")
    BASE_FILE.write_text(new, encoding="utf-8", newline="\n")


def rekey(src: str, dst: str, *, only: list[str], skip: list[str], check: bool) -> tuple[list[str], dict[str, set[str]]]:
    if src == dst:
        raise SystemExit(f"port_rekey: the sources are already {dst}'s")
    carried = port_version_names.aliased_map(port_version_names.load_map(src, dst), dst)
    overrides = [p for p in OVERRIDE_FILES if p.exists()]
    chosen = pick(source_files() + overrides, only, skip)
    overrides = [p for p in chosen if p in overrides]
    changed: list[str] = []
    missing: dict[str, set[str]] = {}
    for path in [p for p in chosen if p not in overrides]:
        raw = path.read_bytes()
        text = raw.decode("utf-8")
        names: set[str] = set()
        new = port_version_names.translate_text(text, carried, names)
        if names:
            missing[rel(path)] = names
        if new != text:
            changed.append(rel(path))
            if not check:
                path.write_bytes(new.encode("utf-8"))
    if overrides:
        carry = override_porter(src, dst)
        aliases = port_platform.target_aliases(dst)
        for path in overrides:
            carry.missing.clear()
            text = path.read_text(encoding="utf-8")
            new = port_platform.carry_text(text, carry, aliases)
            if carry.missing:
                missing[rel(path)] = set(carry.missing)
            if new != text:
                changed.append(rel(path))
                if not check:
                    path.write_bytes(new.encode("utf-8"))
    return changed, missing


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--from", dest="src", default=port_base.BASE)
    p.add_argument("--to", dest="dst", required=True)
    p.add_argument("--only", nargs="+", default=[], metavar="PATH")
    p.add_argument("--skip", nargs="+", default=[], metavar="PATH")
    p.add_argument("--check", action="store_true")
    args = p.parse_args(argv)
    changed, missing = rekey(args.src, args.dst, only=args.only, skip=args.skip, check=args.check)
    lines = [f"{args.src} -> {args.dst}: {len(changed)} files {'to change' if args.check else 'changed'}, "
             f"{sum(len(v) for v in missing.values())} names without a match"]
    lines += [f"changed {f}" for f in changed]
    lines += [f"no match in {f}: {' '.join(sorted(v))}" for f, v in sorted(missing.items())]
    if not args.check:
        REPORT.mkdir(parents=True, exist_ok=True)
        (REPORT / f"{args.src}_to_{args.dst}.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")
        if not args.only and args.src == port_base.BASE:
            set_base(args.dst)
            lines.append(f"tools/port_base.py: BASE = {args.dst}")
    print("\n".join(lines))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
