"""port the extension layer and the bytecode mods to another game version.

    python tools/port_platform.py --to 10.10 [--from 11.01.36]

--from defaults to the version the layer's names are written in (src/platform/names-version.txt; 10.11 without it).
carries each name by structure: FFDec name (from) -> original (from) -> version_match -> original (to) -> FFDec name
(to). writes build/port-<to>/platform/, mods/ and PORT.txt; exit 1 if any name can't be translated.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import re
import shutil
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from tools import version_match

FFDEC = re.compile(r"\b(?:class|method|var|const|package|namespace)_\d+\b")
MOD_NAME = re.compile(r"block-(\d+)/([^\"/]+)\.class\.asasm|(?<![\w$])_-[A-Za-z0-9$]+")
TEXT = {".as", ".json", ".asasm", ".txt", ".md", ".xml"}
VERSION_FILE = re.compile(r"\d+(?:\.\d+)+\.json")
GETTERS = {"focusedScreen": "getFocusedScreen", "previousFocusedScreen": "getPreviousFocusedScreen"}
READ = re.compile(r'getproperty (QName\(PackageNamespace\(""\), ")(_-[A-Za-z0-9$]+)("\))')


NAMES_FILE = ROOT / "src" / "platform" / "names-version.txt"
NAMES_WITHOUT_FILE = "10.11"


class PortError(Exception):
    pass


def layer_version() -> str:
    return NAMES_FILE.read_text(encoding="utf-8").strip() if NAMES_FILE.exists() else NAMES_WITHOUT_FILE


class SymbolMap:

    def __init__(self, version: str):
        path = ROOT / "client" / "symbols" / f"{version}.json"
        if not path.exists():
            raise PortError(f"missing {path}: run tools/symbol_map.py build for {version}")
        data = json.loads(path.read_text(encoding="utf-8"))
        self.to_original: dict[str, str] = {}
        self.to_renamed: dict[str, str] = {}
        self.block: dict[str, int] = {}
        self.file: dict[str, str] = {}
        for b in data["blocks"]:
            seen: dict[str, int] = {}
            for c in sorted(b["classes"], key=lambda c: c[0]):
                self.to_original[c[2]] = c[1]
                self.to_renamed[c[1]] = c[2]
                self.block.setdefault(c[1], b["index"])
                n = seen.get(c[1].lower(), 0)
                seen[c[1].lower()] = n + 1
                self.file.setdefault(c[1], c[1] + "_" * n)
            for m in b["members"]:
                self.to_original[m[4]] = m[3]
                self.to_renamed[m[3]] = m[4]
        for kind in ("strings", "namespaces"):
            for b in data["blocks"]:
                for row in b.get(kind) or []:
                    self.to_original.setdefault(row[2], row[1])
                    self.to_renamed.setdefault(row[1], row[2])


class Porter:
    def __init__(self, src: SymbolMap, dst: SymbolMap, names: dict[str, str]):
        self.src, self.dst, self.names = src, dst, names
        self.done: dict[str, str] = {}
        self.missing: dict[str, str] = {}
        self.fallback: dict[str, str] = {}
        self.getters: dict[str, str] = {}

    def original(self, name: str) -> str | None:
        if not version_match.OBF.fullmatch(name):
            return name
        return self.names.get(name)

    def ffdec(self, name: str) -> str:
        orig = self.src.to_original.get(name)
        if orig is None:
            return self.fail(name, "not an FFDec name of the source version")
        orig2 = self.original(orig)
        if orig2 is None:
            return self.fail(name, f"{orig} has no match in the target")
        new = self.dst.to_renamed.get(orig2)
        if new is None:
            return self.fail(name, f"{orig} -> {orig2}, which the target's symbol map lacks")
        self.done[name] = f"{new} ({orig} -> {orig2})"
        return new

    def obfuscated(self, name: str) -> str:
        new = self.names.get(name) or self.fallback.get(name)
        if new is None:
            return self.fail(name, "no match in the target")
        self.done[name] = new
        return new

    def fail(self, name: str, why: str) -> str:
        self.missing[name] = why
        return name

    def getter_read(self, m: re.Match) -> str:
        getter = self.getters.get(m.group(2))
        if getter is None:
            return m.group(0)
        self.missing.pop(m.group(2), None)
        self.done[m.group(2)] = f"{getter}() (the field became a getter)"
        return f"callproperty {m.group(1)}{getter}{m.group(3)}, 0"

    def class_file(self, m: re.Match) -> str:
        stem = m.group(2)
        name = next((c for c, f in self.src.file.items() if f == stem), stem)
        cls = self.obfuscated(name) if version_match.OBF.fullmatch(name) else name
        block = self.dst.block.get(cls)
        if block is None:
            self.fail(m.group(0), f"class {cls} isn't in the target's symbol map")
            return m.group(0)
        return f"block-{block}/{self.dst.file[cls]}.class.asasm"


def target_aliases(version: str) -> dict[str, str]:
    path = ROOT / "client" / "symbols" / f"{version}.aliases.json"
    if not path.exists():
        return {}
    entries = json.loads(path.read_text(encoding="utf-8"))["aliases"]
    return {e["renamed"].split(".")[-1]: e["alias"] for e in entries}


def alias_names(src_ver: str, dst_ver: str, names: dict[str, str]) -> tuple[dict[str, str], dict[str, str]]:
    def entries(version: str) -> list[dict]:
        path = ROOT / "client" / "symbols" / f"{version}.aliases.json"
        return json.loads(path.read_text(encoding="utf-8"))["aliases"] if path.exists() else []

    src: dict[str, str] = {}
    for e in entries(src_ver):
        member = e["original"].split(".")[-1]
        if version_match.OBF.fullmatch(member):
            src[member] = e["alias"].split(".")[-1] if member not in src else ""
    dst: dict[str, str] = {}
    for e in entries(dst_ver):
        alias = e["alias"].split(".")[-1]
        dst[alias] = e["original"].split(".")[-1] if alias not in dst else ""
    fallback: dict[str, str] = {}
    getters: dict[str, str] = {}
    for member, alias in src.items():
        if not alias or member in names:
            continue
        if dst.get(alias):
            fallback[member] = dst[alias]
        elif alias in GETTERS and dst.get(GETTERS[alias]):
            getters[member] = dst[GETTERS[alias]]
    return fallback, getters


def aliased(name: str, aliases: dict[str, str]) -> str:
    return aliases.get(name, name)


def port_tree(src: Path, out: Path, rewrite) -> int:
    if out.exists():
        shutil.rmtree(out)
    shutil.copytree(src, out)
    changed = 0
    for f in sorted(out.rglob("*")):
        if f.is_file() and f.suffix in TEXT:
            text = f.read_text(encoding="utf-8")
            new = rewrite(text)
            if new != text:
                f.write_text(new, encoding="utf-8")
                changed += 1
    return changed


def version_key(version: str) -> tuple[int, ...]:
    return tuple(int(part) for part in version.split("."))


def via_version(src_ver: str, dst_ver: str) -> str | None:
    found = [p.name[:-5] for p in (ROOT / "client" / "symbols").glob("*.json") if VERSION_FILE.fullmatch(p.name)]
    between = [v for v in found if version_key(src_ver) < version_key(v) < version_key(dst_ver)
               and (ROOT / "versions" / v / "BrawlhallaAir.swf").is_file()]
    return max(between, key=version_key) if between else None


def matched_names(src_ver: str, dst_ver: str) -> dict[str, str]:
    names = dict(version_match.match_versions(src_ver, dst_ver)[0])
    via = via_version(src_ver, dst_ver)
    if via is None:
        return names
    first = matched_names(src_ver, via)
    second = version_match.match_versions(via, dst_ver)[0]
    taken = set(names.values())
    for name, middle in first.items():
        end = second.get(middle)
        if name not in names and end is not None and end not in taken:
            names[name] = end
            taken.add(end)
    return names


def port(src_ver: str, dst_ver: str, out: Path | None = None) -> tuple[Path, Porter]:
    porter = Porter(SymbolMap(src_ver), SymbolMap(dst_ver), matched_names(src_ver, dst_ver))
    porter.fallback, porter.getters = alias_names(src_ver, dst_ver, porter.names)
    out = out or ROOT / "build" / f"port-{dst_ver}"
    out.mkdir(parents=True, exist_ok=True)
    aliases = target_aliases(dst_ver)

    def as3(text: str) -> str:
        return FFDEC.sub(lambda m: aliased(porter.ffdec(m.group(0)), aliases), text)

    n_platform = port_tree(ROOT / "src" / "platform", out / "platform", as3)
    patches = out / "platform" / "patches.json"
    if patches.exists():
        text = patches.read_text(encoding="utf-8")
        new = version_match.OBF.sub(lambda m: porter.obfuscated(m.group(0)), text)
        if new != text:
            patches.write_text(new, encoding="utf-8")

    def mods(text: str) -> str:
        text = MOD_NAME.sub(lambda m: porter.class_file(m) if m.group(1) else porter.obfuscated(m.group(0)), text)
        return READ.sub(porter.getter_read, text)

    n_mods = port_tree(ROOT / "src" / "mods", out / "mods", mods)
    public_missing = dict(porter.missing)
    n_private = 0
    if (ROOT / "data" / "mods").is_dir():
        n_private = port_tree(ROOT / "data" / "mods", out / "data" / "mods", lambda t: mods(as3(t)))
    private_missing = {k: v for k, v in porter.missing.items() if k not in public_missing}
    porter.missing = public_missing
    lines = [f"Ported src/platform and src/mods from {src_ver} to {dst_ver} (tools/port_platform.py).",
             f"Files rewritten: platform {n_platform}, mods {n_mods}, private data/mods {n_private}. Names translated: "
             f"{len(porter.done)}; not translated: {len(porter.missing)} (private: {len(private_missing)}).", ""]
    lines += [f"not translated {k}: {v}" for k, v in sorted(porter.missing.items())]
    lines += [f"not translated in data/mods {k}: {v}" for k, v in sorted(private_missing.items())]
    lines += [f"{k} -> {v}" for k, v in sorted(porter.done.items())]
    (out / "PORT.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")
    return out, porter


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--from", dest="src", default=None)
    p.add_argument("--to", dest="dst", required=True)
    p.add_argument("--out", type=Path, help="output folder (default build/port-<to>)")
    args = p.parse_args(argv)
    args.src = args.src or layer_version()
    if args.src == args.dst:
        print(f"port_platform: the layer is already in {args.dst}'s names", file=sys.stderr)
        return 1
    try:
        out, porter = port(args.src, args.dst, args.out)
    except PortError as e:
        print(f"port_platform FAILED: {e}", file=sys.stderr)
        return 1
    print(f"{args.src} -> {args.dst}: {len(porter.done)} names translated, {len(porter.missing)} not -> {out}")
    for k, v in sorted(porter.missing.items()):
        print(f"  not translated {k}: {v}")
    return 1 if porter.missing else 0


if __name__ == "__main__":
    sys.exit(main())
