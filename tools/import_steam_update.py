"""Prepare local client build inputs from a launcher update report and Steam."""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from tools import engine_aliases, game_files, pins, port_version_names, prepare_update, recovered_edits, version_match


def read(path):
    return json.loads(path.read_bytes())


def write(path, data):
    path.write_text(json.dumps(data, ensure_ascii=True, indent=1) + "\n", encoding="utf-8")


def keep_existing(src, dst):
    return dst if Path(dst).exists() else shutil.copy2(src, dst)


def target_version(steam: Path, swf: Path) -> str:
    manifest = (steam.parent.parent / "appmanifest_291550.acf").read_text(encoding="utf-8-sig")
    build = re.search(r'"buildid"\s+"([1-9][0-9]*)"', manifest)
    methods = prepare_update.methods
    codes = set()
    for payload in methods.swf_blocks(swf):
        abc = methods.Abc(payload)
        codes.update(n for n in (*abc.ints, *abc.uints) if 1_000_000_000 <= n < 2_000_000_000 and n % 10_000 == 0)
    if build is None or len(codes) != 1:
        raise ValueError("Could not identify the Steam build and game version from the local files.")
    code = codes.pop()
    return f"{code // 100_000_000}.{code // 1_000_000 % 100:02}.{build[1]}"


def aliases_for(old, symbols, names):
    classes, members = {}, {}
    for block in symbols["blocks"]:
        for _, original, renamed, *_ in block["classes"]:
            classes[original] = renamed
        scope = {cls[0]: (cls[1], cls[2]) for cls in block["classes"]}
        for _, owner, kind, original, renamed, *_ in block["members"]:
            if owner in scope:
                original_owner, renamed_owner = scope[owner]
                if kind in ("slot", "const"):
                    kind = "field"
                members.setdefault((original_owner, original, kind), set()).add(f"{renamed_owner}.{renamed}")
    carried, unresolved = [], []
    for entry in old["aliases"]:
        original = entry["original"]
        owner, dot, member = original.rpartition(".")
        if entry["kind"] == "class":
            mapped = names.get(original, original)
            renamed = classes.get(mapped)
        elif dot:
            mapped_owner = names.get(owner, owner)
            mapped_member = names.get(member, member)
            candidates = members.get((mapped_owner, mapped_member, entry["kind"]), set())
            renamed = next(iter(candidates)) if len(candidates) == 1 else None
            mapped = f"{mapped_owner}.{mapped_member}"
        else:
            renamed = None
        if renamed is None:
            unresolved.append(original)
        else:
            carried.append({**entry, "original": mapped, "renamed": renamed})
    return carried, unresolved


def recover_methods(baseline: str, version: str, kit: Path, baseline_hash: str, target_hash: str) -> int:
    work = kit.parent / "Work"
    old_ffdec = work / "air" / "build" / "as3" / baseline / "ffdec" / "export-aliased" / "scripts"
    old_swf = work / "air" / "versions" / baseline / "BrawlhallaAir.swf"
    recipe = kit / "recovered" / f"{baseline}.json"
    if not (old_swf.is_file() and old_ffdec.is_dir() and recipe.is_file()
            and prepare_update.digest(old_swf) == baseline_hash):
        raise ValueError("The installed baseline build workspace is missing. Rebuild the current game in the launcher before preparing a Steam update.")
    engine_aliases.command_tree(version)
    new_ffdec = engine_aliases.export_current(version)
    old_files, new_files = recovered_edits.class_files(old_ffdec), recovered_edits.class_files(new_ffdec)
    mapping = port_version_names.aliased_map(port_version_names.load_map(baseline, version), version)
    translate = lambda body: port_version_names.translate_text(body, mapping)
    methods = read(recipe)
    destination = ROOT / "src" / "as3-recovered" / version
    with tempfile.TemporaryDirectory() as temp:
        fresh = Path(temp)
        for name, edit in methods.items():
            owner, method = edit["class"], edit["method"]
            new_owner, new_method = translate(owner), translate(method)
            old_path, new_path = old_files.get(owner), new_files.get(new_owner)
            old = recovered_edits.method_text(old_path.read_text(encoding="utf-8"), method) if old_path else None
            new = recovered_edits.method_text(new_path.read_text(encoding="utf-8"), new_method) if new_path else None
            if old is None or new is None:
                raise ValueError(f"Recovered method {name} is missing from the baseline or new Steam export.")
            expected = translate(old)
            restored = translate(recovered_edits.apply_one(edit, old))
            if new != expected:
                # This Steam build removed one condition from the existing item-spawn branch.
                before, after = "if(!_loc13_ || _loc9_ == null)", "if(_loc9_ == null)"
                reviewed = (name == "ItemManager.SpawnItem.as"
                            and target_hash == "b2dd08d597d6634bd344dc1f6ac33898b14424e532026e03fa0f40fd9f180d52"
                            and expected.count(before) == restored.count(before) == 1
                            and new == expected.replace(before, after))
                if not reviewed:
                    raise ValueError(f"Steam changed recovered method {name}. Review the method before building the update.")
                restored = restored.replace(before, after)
            (fresh / f"{new_owner}.{new_method}.as").write_bytes(recovered_edits.encode(edit, restored))
        recovered_edits.make(fresh, new_ffdec)
        shutil.copytree(fresh, destination, dirs_exist_ok=True)
    return len(methods)


def prepare(report: Path, steam: Path, kit: Path) -> None:
    protocol = read(report / "protocol.json")
    snapshot = report / "snapshot"
    swf = snapshot / "steam.swf"
    if prepare_update.digest(swf) != protocol["steam_sha256"]:
        raise ValueError("The analyzed Steam snapshot changed. Prepare a new report.")
    version = target_version(steam, swf)
    if version == protocol["baseline_version"] and protocol["same_swf"]:
        raise ValueError("Steam and the installed client already use the same game build.")
    if not protocol["new_packet_class_found"] or not protocol["new_constants"]:
        raise ValueError("The new packet map could not be identified. See the protocol report.")
    source = game_files.files(steam)
    for name, captured in (("BrawlhallaAir.swf", swf), ("Game.swz", snapshot / "Game.swz"),
                           ("Init.swz", snapshot / "Init.swz")):
        if prepare_update.digest(source[name]) != prepare_update.digest(captured):
            raise ValueError("Steam game files changed after analysis. Prepare a new report.")

    layer = Path(pins.pins()["repo"])
    java = kit / "jre" / "bin" / "java.exe"
    jar = kit / "air" / ".tools" / "ffdec" / "ffdec.jar"
    if not java.is_file() or not jar.is_file():
        raise ValueError("Install Excalibur's build tools before preparing the client.")
    print(f"Preparing client sources for Steam build {version}...", flush=True)
    folder = ROOT / "versions" / version
    folder.mkdir(parents=True, exist_ok=True)
    for name, path in source.items():
        shutil.copy2(path, folder / name)
    for name, captured in (("BrawlhallaAir.swf", swf), ("Game.swz", snapshot / "Game.swz"),
                           ("Init.swz", snapshot / "Init.swz")):
        if prepare_update.digest(folder / name) != prepare_update.digest(captured):
            raise ValueError("Steam modified a game file during the copy. Prepare a new report.")

    symbols = ROOT / "client" / "symbols"
    symbol_file = symbols / f"{version}.json"
    renamed = snapshot / "steam-renamed.swf"
    if not symbol_file.exists() or read(symbol_file)["input_sha256"] != protocol["steam_sha256"]:
        subprocess.run([str(java), "-jar", str(jar), "-renameInvalidIdentifiers", "typeNumber",
                        str(swf), str(renamed)], check=True)
        subprocess.run([sys.executable, str(layer / "tools" / "symbol_map.py"), "build", "--original", str(swf),
                        "--renamed", str(renamed), "--version", version, "--out", str(symbol_file)], cwd=layer, check=True)
    write(symbols / f"{version}.packets.json", {"version": version, "swf_sha256": protocol["steam_sha256"],
          "packets": protocol["new_constants"]})
    baseline = protocol["baseline_version"]
    names, _ = version_match.match_versions(baseline, version)
    old = read(symbols / f"{baseline}.aliases.json")
    carried, unresolved = aliases_for(old, read(symbol_file), names)
    if unresolved:
        preview = ", ".join(unresolved[:8])
        raise ValueError(f"Could not match {len(unresolved)} client symbols. Review the symbol map: {preview}.")
    alias_file = symbols / f"{version}.aliases.json"
    if not alias_file.exists():
        write(alias_file, {**old, "game_version": version, "aliases": carried})
    layer_symbols = layer / "client" / "symbols"
    for path in (symbol_file, alias_file, symbols / f"{version}.packets.json"):
        dest = layer_symbols / path.name
        if not dest.exists():
            shutil.copy2(path, dest)
    exported = ROOT / "src" / "as3" / version / "scripts"
    ffdec_paths = [Path("build") / "as3" / version / "ffdec" / name for name in ("aliased.swf", "renamed.swf")]
    if not exported.is_dir() or not all((layer / path).is_file() for path in ffdec_paths):
        air_version = layer / "versions" / version
        air_version.mkdir(parents=True, exist_ok=True)
        shutil.copy2(swf, air_version / "BrawlhallaAir.swf")
        env = dict(os.environ, PATH=str(java.parent) + os.pathsep + os.environ.get("PATH", ""))
        subprocess.run([sys.executable, str(layer / "tools" / "export_as3.py"), "--version", version,
                        "--ffdec", str(jar)], cwd=layer, env=env, check=True)
        shutil.copytree(layer / "src" / "as3" / version / "scripts", exported, dirs_exist_ok=True)
    for path in ffdec_paths:
        target = ROOT / path
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(layer / path, target)
    recovered = recover_methods(baseline, version, kit, protocol["baseline_sha256"], protocol["steam_sha256"])
    print(f"Verified {recovered} recovered methods for {version}.", flush=True)
    for source_tools, target_tools in ((kit / "engine" / "tools" / "haxe", ROOT / ".tools" / "haxe"),
                                       (kit / ".tools" / "haxelib", ROOT / ".tools" / "haxelib"),
                                       (kit / "air" / ".tools" / "ffdec", layer / ".tools" / "ffdec"),
                                       (kit / "air" / ".tools" / "rabcdasm", layer / ".tools" / "rabcdasm")):
        shutil.copytree(source_tools, target_tools, dirs_exist_ok=True, copy_function=keep_existing)
    for name in ("player_kit.py", "player_engine.py"):
        path = ROOT / "tools" / name
        code, count = re.subn(r'(?m)^VERSION = "[^"]+"$', f'VERSION = "{version}"', path.read_text(encoding="utf-8"))
        if count != 1:
            raise ValueError(f"Unable to select the new build in {name}.")
        path.write_text(code, encoding="utf-8")
    write(report / "client-import.json", {"target": version, "steam": str(steam),
          "steam_sha256": protocol["steam_sha256"], "carried_aliases": len(carried),
          "unresolved_aliases": unresolved, "recovered_methods": recovered})
    write(ROOT / "build" / "update-toolkit.json", {"version": version, "kit": str(kit)})
    print(f"Client target: {version}. Carried aliases: {len(carried)}. Unresolved aliases: {len(unresolved)}.", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("report", "steam", "kit"):
        parser.add_argument("--" + name, required=True, type=Path)
    args = parser.parse_args()
    try:
        prepare(args.report.resolve(), args.steam.resolve(), args.kit.resolve())
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError,
            engine_aliases.AliasError, recovered_edits.EditError) as error:
        print(f"Client preparation failed: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
