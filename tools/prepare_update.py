"""Compare a supported local game with a new Steam patch for server maintenance.

    python tools/prepare_update.py --old OLD_SWF --new NEW_SWF --out REPORT_DIRECTORY

Reports and bytecode diffs stay on this PC. This command does not publish a
release or change the server protocol.
"""
from __future__ import annotations

import argparse
import difflib
import hashlib
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from tools import compare_methods as methods, version_match


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def constant_assignments(code: list[str], classes: set[str], values: dict[tuple[str, str], int]) -> None:
    """Interpret straight-line constant assignments, dropping unknown expressions."""
    stack, locals_ = [], {}
    def pop():
        return stack.pop() if stack else None
    for line in code:
        op, _, arg = line.partition(" ")
        if op in ("getlex", "findpropstrict"):
            name = arg.rsplit(":", 1)[-1]
            stack.append(("class", name) if name in classes else None)
        elif op in ("pushbyte", "pushshort", "pushint", "pushuint"):
            stack.append(int(arg))
        elif op == "getlocal":
            stack.append(locals_.get(arg))
        elif op == "setlocal":
            locals_[arg] = pop()
        elif op == "dup":
            stack.append(stack[-1] if stack else None)
        elif op == "swap":
            a, b = pop(), pop()
            stack.extend((a, b))
        elif op == "pop":
            pop()
        elif op == "getproperty":
            owner = pop()
            stack.append(values.get((owner[1], arg.rsplit(":", 1)[-1])) if isinstance(owner, tuple) else None)
        elif op in ("initproperty", "setproperty"):
            value, owner = pop(), pop()
            if isinstance(owner, tuple) and isinstance(value, int):
                values[owner[1], arg.rsplit(":", 1)[-1]] = value
        elif op in ("increment", "increment_i", "decrement", "decrement_i"):
            value = pop()
            stack.append(value + (-1 if op.startswith("decrement") else 1) if isinstance(value, int) else None)
        elif op in ("convert_u", "coerce_u", "convert_i", "coerce_i"):
            value = pop()
            stack.append(value & 0xFFFFFFFF if isinstance(value, int) else None)
        elif op in ("add", "add_i", "subtract", "subtract_i", "bitor", "bitand", "lshift", "rshift", "urshift"):
            b, a = pop(), pop()
            if isinstance(a, int) and isinstance(b, int):
                if op.startswith("add"): value = a + b
                elif op.startswith("subtract"): value = a - b
                elif op == "bitor": value = a | b
                elif op == "bitand": value = a & b
                elif op == "lshift": value = a << (b & 31)
                elif op == "rshift": value = a >> (b & 31)
                else: value = (a & 0xFFFFFFFF) >> (b & 31)
                stack.append(value)
            else:
                stack.append(None)
        elif op in ("pushscope", "popscope", "returnvoid"):
            stack.clear()
        else:
            # An unsupported instruction cannot be used as evidence of a constant.
            stack.clear()
            if op.startswith("if") or op in ("jump", "lookupswitch"):
                locals_.clear()


def packet_classes(blocks: list[bytes]) -> dict[str, dict[str, int]]:
    found = {}
    for block in blocks:
        abc = methods.Abc(block)
        class_names = {abc.class_name(i) for i in range(len(abc.classes))}
        packet_fields = {}
        for index, cls in enumerate(abc.classes):
            fields = {abc.mn(t["name"]).rsplit(":", 1)[-1] for t in cls["traits"]}
            if sum(name.startswith("PKTTYPE_") for name in fields) >= 2:
                packet_fields[abc.class_name(index)] = fields
        if not packet_fields:
            continue
        values = {}
        initializers = methods.method_keys(abc)
        # Packet numbering can start from a constant in another class's script initializer.
        for key, method in sorted(initializers.items(), key=lambda item: not item[0].startswith("script ")):
            if key.endswith(("/init", "/cinit", " init")):
                constant_assignments(methods.normalize(abc, method)["code"] or [], class_names, values)
        for name, fields in packet_fields.items():
            numbers = {field: value for (owner, field), value in values.items() if owner == name and field in fields}
            if numbers:
                found[name] = numbers
    return found


def translated_body(body: dict, names: dict[str, str]) -> list[str]:
    lines = [str(body["sig"]), *(body["code"] or []), str(body["exceptions"])]
    return [version_match.OBF.sub(lambda m: names.get(m[0], m[0]), line) for line in lines]


def analyze(old: Path, new: Path, out: Path) -> dict:
    out.mkdir(parents=True, exist_ok=True)
    old_hash, new_hash = digest(old), digest(new)
    maps = []
    for path in (ROOT / "client" / "symbols").glob("*.packets.json"):
        doc = json.loads(path.read_bytes())
        if doc.get("swf_sha256") == old_hash:
            maps.append(doc)
    if not maps:
        raise ValueError("The baseline SWF has no matching packet map in client/symbols. Select a supported Excalibur game as the baseline.")
    baseline = maps[0]
    print("Reading the two SWFs and network constants...", flush=True)
    before_blocks, after_blocks = methods.swf_blocks(old), methods.swf_blocks(new)
    before, after = methods.collect(before_blocks), methods.collect(after_blocks)
    old_classes, new_classes = packet_classes(before_blocks), packet_classes(after_blocks)
    candidates = sorted(old_classes, key=lambda k: len(set(old_classes[k]) & set(baseline["packets"])), reverse=True)
    if not candidates:
        raise ValueError("The baseline packet class could not be identified.")
    old_class = candidates[0]
    if len(set(old_classes[old_class]) & set(baseline["packets"])) < len(baseline["packets"]) // 2:
        raise ValueError("The baseline packet class does not agree with its packet map.")
    for field, number in baseline["packets"].items():
        extracted = old_classes[old_class].get(field)
        if extracted is not None and extracted != number:
            raise ValueError(f"Baseline constant {field} disagrees with its packet map.")
    print("Matching methods across game versions...", flush=True)
    names, pairs = version_match.match(before, after)
    pattern = version_match.fresh_pattern(before, after)
    changed_pairs = version_match.changed_pairs(before, after, pairs, names, pattern)
    new_class = names.get(old_class, old_class)
    new_packets = new_classes.get(new_class)
    changes = []
    if new_packets is not None:
        for field, number in baseline["packets"].items():
            target = names.get(field, field)
            value = new_packets.get(target)
            if value != number:
                changes.append({"old_field": field, "new_field": target, "old_number": number, "new_number": value})
    network = {}
    diffs = []
    for key, body in before.items():
        references_packets = any(f":::{old_class}" in line for line in body["code"] or [])
        if not key.startswith(old_class + "/") and key != f"script {old_class}/init" and not references_packets:
            continue
        target = pairs.get(key) or changed_pairs.get(key)
        if target is None and key in after:
            target = key
        if target is None:
            network[key] = {"status": "unmatched", "new_method": None}
            continue
        a, b = translated_body(body, names), translated_body(after[target], {})
        if a == b:
            network[key] = {"status": "unchanged", "new_method": target}
        else:
            network[key] = {"status": "changed", "new_method": target}
            diffs.extend(difflib.unified_diff(a, b, fromfile=key, tofile=target, lineterm=""))
    count = {status: sum(v["status"] == status for v in network.values()) for status in ("unchanged", "changed", "unmatched")}
    used = {row["new_method"] for row in network.values() if row["new_method"] is not None}
    added = [key for key, body in after.items()
             if (key.startswith(new_class + "/") or key == f"script {new_class}/init"
                 or any(f":::{new_class}" in line for line in body["code"] or [])) and key not in used]
    for key in added:
        diffs.extend(difflib.unified_diff([], translated_body(after[key], {}), fromfile="unmatched/new", tofile=key, lineterm=""))
    report = {
        "baseline_version": baseline["version"], "baseline_sha256": old_hash, "steam_sha256": new_hash,
        "same_swf": old_hash == new_hash, "protocol_review_required": old_hash != new_hash,
        "baseline_packet_class": old_class, "new_packet_class": new_class,
        "new_packet_class_found": new_packets is not None, "packet_number_changes": changes,
        "network_methods": network, "method_counts": count, "new_or_unmatched_methods": added,
        "baseline_constants": old_classes[old_class], "new_constants": new_packets,
    }
    (out / "protocol.json").write_text(json.dumps(report, indent=2, ensure_ascii=True) + "\n", "utf-8")
    (out / "protocol-diff.txt").write_text("\n".join(diffs) + "\n", "utf-8")
    lines = [
        "# Excalibur game update", "",
        f"Baseline game: {baseline['version']}", f"Baseline SHA-256: {old_hash}", f"Steam SWF SHA-256: {new_hash}", "",
        f"Network methods unchanged: {count['unchanged']}, changed: {count['changed']}, unmatched: {count['unmatched']}.",
        f"New or unmatched methods in the new network code: {len(added)}.",
        f"Packet numbers changed or unresolved: {len(changes)}.",
        f"New packet class identified: {new_packets is not None}.", "",
        "## Server maintenance", "",
        "Review protocol.json and protocol-diff.txt. Matching is structural and requires developer review.",
        "The report covers the primary packet class and methods referencing it. It is not a proof of full protocol compatibility.",
        "Start with excalibur-server/bh_server/frame.py for version framing and packet IDs,",
        "protocol.py for login and dispatch, then the affected feature module (rooms, clans, tournaments, etc.).",
        "PACKETS.md documents the supported layouts.", "",
        "The launcher can apply the extracted Game and Init tables after review.",
        "Table import updates game data. Protocol changes require edits to server source,",
        "and a new client needs its symbol maps, hooks, conversion metadata and a tested player kit.",
        "Commit the reviewed client and server changes, then use Build and publish release in the launcher.",
        "That action builds the kit, pushes the committed main/engine/server branches, and publishes the archives and excalibur.json.",
        "It checks that the client targets the exact Steam SWF captured by this analysis.", "",
        "## Packet number changes", "",
    ]
    lines.extend(f"- {c['old_field']} ({c['old_number']}) -> {c['new_field']} ({c['new_number'] if c['new_number'] is not None else 'unresolved'})" for c in changes)
    lines.extend(["", "## Network methods to inspect", ""])
    lines.extend(f"- {key}: {row['status']} -> {row['new_method'] or 'unresolved'}" for key, row in network.items() if row["status"] != "unchanged")
    lines.extend(["", "## New or unmatched methods in the new patch", ""])
    lines.extend("- " + key for key in added)
    (out / "README.md").write_text("\n".join(lines) + "\n", "utf-8")
    print(f"Report: {out / 'README.md'}", flush=True)
    return report


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--old", type=Path, required=True)
    parser.add_argument("--new", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    try:
        analyze(args.old.resolve(strict=True), args.new.resolve(strict=True), args.out.resolve())
    except (OSError, ValueError, methods.AbcError) as error:
        print(f"Update analysis failed: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
