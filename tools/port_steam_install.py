"""installs Excalibur on the new engine into a Brawlhalla install folder, started by Steam's Play.

    python tools/port_steam_install.py stub                      # build the launcher (MSVC) -> build/steam-launcher
    python tools/port_steam_install.py sim [--version <ver>]    # a test folder: build/game-test/steam-sim-<ver>
    python tools/port_steam_install.py install --game DIR [--from PATH] [--engine-dir DIR]
    python tools/port_steam_install.py move --game DIR --engine-dir DIR   # move the engine folder (and its saves)
    python tools/port_steam_install.py adopt-saves --game DIR    # saves to %LOCALAPPDATA%/Excalibur/Saves, real Documents
    python tools/port_steam_install.py check --game DIR [--seconds 90]
    python tools/port_steam_install.py uninstall --game DIR [--purge]
    python tools/port_steam_install.py status --game DIR         # the marker, and the launcher's start record

``install`` puts the export's engine (``bin``, ``bin-vulkan``; ``tools/excalibur_export.py``) in ``<game>/excalibur-engine``, or in
``--engine-dir``; the player's kit (``player_engine.py``) always puts it in ``%LOCALAPPDATA%/Excalibur/Engine``
(``player_engine_dir``). with the engine outside the game folder only the launcher stays there: the marker and the original
launcher's backup live in the engine folder, the launcher carries the engine folder's path at its end (``set_tail``),
and ``%LOCALAPPDATA%/Excalibur/engines.txt`` lists engine folders so an install is found after Steam replaces the launcher
and the launcher (``port/tools/steam-launcher/launcher.c``) in place of ``Brawlhalla.exe``. the game's own launcher is
kept as ``Brawlhalla.exe.excalibur-original`` and every file added is listed in ``excalibur-engine.json`` (the marker).
the game reads its files in place (content mods in ``<game>/mods``); saves go to the engine folder's ``storage``, or, after
``adopt-saves`` (the player's kit does it), to ``saves_dir`` in the marker (``%LOCALAPPDATA%/Excalibur/Saves/Excalibur`` and
``Official``, no ``BhPort`` folder) with Excalibur's documents in the real ``Documents/Excalibur``, Official's replays in the
real ``BrawlhallaReplays`` and Excalibur's in ``BrawlhallaReplays/Excalibur``; the launcher passes those to the engine.
``uninstall`` restores the original launcher (its hash checked) and removes what the marker lists; the saves stay
unless ``--purge``. a Steam update that puts the original launcher back is noticed by the next ``install``.

never while ``Brawlhalla.exe`` or ``hl.exe`` runs from the folder. the owner's folders (the Steam install, the AIR
build's) are refused unless ``--owner-folder`` is given.
"""
from __future__ import annotations

import argparse
import filecmp
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))
from tools import excalibur_export, port_base

LAUNCHER_SRC = ROOT / "port" / "tools" / "steam-launcher" / "launcher.c"
STUB = ROOT / "build" / "steam-launcher" / "Brawlhalla.exe"
BRIDGE_SRC = "src/platform/native/discord_bridge.cpp"
BRIDGE_EXE = "ExcaliburDiscord.exe"
HL_BUILD = ROOT / "build" / "port-hashlink-1.15"
HL_SRC = HL_BUILD / "src" / "src"
HL_LIB = HL_BUILD / "libhl.lib"
HL_VM = ("code.c", "jit.c", "module.c", "debugger.c", "profile.c")
VM_SRC = ROOT / "port" / "tools" / "steam-launcher" / "vm.c"
VM_DLL = STUB.parent / "excalibur-vm.dll"
UNUSED = ("mysql.hdll", "sqlite.hdll", "game-gl.hl", "sdl.hdll", "SDL2.dll")
HOSTED = ("hl.exe", "launcher.hl")
DXVK = ("d3d11.dll", "dxgi.dll")
VULKAN_EXE = "excalibur-vulkan.exe"
LOGS = "logs"
EXE = "Brawlhalla.exe"
BACKUP = "Brawlhalla.exe.excalibur-original"
ENGINE = "excalibur-engine"
MARKER = "excalibur-engine.json"
ENGINE_DIRS = ("bin", "bin-vulkan")
OWNER_FOLDERS = (Path("E:/SteamLibrary/steamapps/common/Brawlhalla"), Path("E:/Excalibur/Brawlhalla-10.11"))
VCVARS = Path("C:/Program Files/Microsoft Visual Studio/18/Community/VC/Auxiliary/Build/vcvars64.bat")


class InstallError(Exception):
    pass


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def guard(game: Path, owner_folder: bool) -> None:
    if not (game / EXE).exists():
        raise InstallError(f"{game}: no {EXE} (not a Brawlhalla install folder)")
    resolved = game.resolve()
    player = os.environ.get("EXCALIBUR_PLAYER_INSTALL") == "1"
    if not player and any(resolved == p.resolve() for p in OWNER_FOLDERS if p.exists()):
        if not owner_folder:
            raise InstallError(f"{game} is the owner's folder: needs --owner-folder")
    running = excalibur_export.running_from(game)
    if running:
        raise InstallError(f"running from {game}: {', '.join(running)}")


def bridge_source() -> bytes:
    from tools import pins
    fields = pins.pins()
    out = subprocess.run(["git", "-C", fields["repo"], "show", f"{fields['commit']}:{BRIDGE_SRC}"],
                         capture_output=True)
    if out.returncode != 0:
        raise InstallError(f"no {BRIDGE_SRC} at the pin: {out.stderr.decode(errors='replace')}")
    return out.stdout


def prebuilt_stub() -> bool:
    global STUB, VM_DLL
    folder = os.environ.get("EXCALIBUR_LAUNCHER_DIR")
    if not folder:
        return False
    stub, vm = Path(folder) / EXE, Path(folder) / "excalibur-vm.dll"
    if not stub.exists() or not vm.exists():
        raise InstallError(f"{folder}: no prebuilt {EXE} and excalibur-vm.dll")
    STUB, VM_DLL = stub, vm
    return True


def build_stub() -> Path:
    if prebuilt_stub():
        return STUB
    STUB.parent.mkdir(parents=True, exist_ok=True)
    bridge = STUB.parent / "discord_bridge.cpp"
    source = bridge_source()
    if not (HL_SRC / "main.c").exists() or not HL_LIB.exists():
        raise InstallError(f"no HashLink 1.15 build in {HL_LIB.parent} (python tools/port_hashlink_build.py)")
    vm = [VM_SRC] + [HL_SRC / name for name in HL_VM]
    stamp = STUB.parent / "stub.stamp"
    key = hashlib.sha256(LAUNCHER_SRC.read_bytes() + source + b"".join(p.read_bytes() for p in vm)
                         + HL_LIB.read_bytes()).hexdigest()
    if STUB.exists() and VM_DLL.exists() and stamp.exists() and stamp.read_text(encoding="ascii") == key:
        return STUB
    if not VCVARS.exists():
        raise InstallError(f"no MSVC ({VCVARS})")
    bridge.write_bytes(source)
    for old in (STUB, VM_DLL):
        old.unlink(missing_ok=True)
    vm_files = " ".join(f'"{p}"' for p in vm)
    vm_dir, exe_dir = STUB.parent / "obj-vm", STUB.parent / "obj-exe"
    vm_dir.mkdir(exist_ok=True)
    exe_dir.mkdir(exist_ok=True)
    bat = STUB.parent / "build.bat"
    bat.write_text(f'@call "{VCVARS}" >nul\r\n'
                   f'@cl /nologo /O2 /W1 /MD /LD /DUNICODE /D_UNICODE /DWIN32 /DNDEBUG /I"{HL_SRC}" {vm_files} '
                   f'/Fo"{vm_dir}\\\\" /Fe"{VM_DLL}" /link "{HL_LIB}" user32.lib ws2_32.lib || exit /b 1\r\n'
                   f'@cl /nologo /O1 /W3 /MT /EHsc /std:c++17 /DUNICODE /D_UNICODE /DEXCALIBUR_BRIDGE_EMBEDDED '
                   f'"{LAUNCHER_SRC}" "{bridge}" /Fo"{exe_dir}\\\\" /Fe"{STUB}" /link /SUBSYSTEM:WINDOWS user32.lib '
                   f'kernel32.lib shell32.lib advapi32.lib\r\n', encoding="ascii")
    out = subprocess.run(["cmd", "/c", str(bat)], capture_output=True, text=True, cwd=STUB.parent)
    if out.returncode != 0 or not STUB.exists() or not VM_DLL.exists():
        raise InstallError(f"cl failed:\n{out.stdout}\n{out.stderr}")
    stamp.write_text(key, encoding="ascii")
    return STUB


ICON_HUE = 0.0


def recolor_icon(image: bytes, hue: float = ICON_HUE) -> bytes:
    import colorsys
    if len(image) < 40 or image[:4] == b"\x89PNG" or int.from_bytes(image[14:16], "little") != 32:
        return image
    header = int.from_bytes(image[0:4], "little")
    width = int.from_bytes(image[4:8], "little", signed=True)
    height = int.from_bytes(image[8:12], "little", signed=True) // 2
    out = bytearray(image)
    for i in range(header, header + 4 * abs(width) * abs(height), 4):
        b, g, r = out[i], out[i + 1], out[i + 2]
        if r == g == b:
            continue
        _, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
        out[i + 2], out[i + 1], out[i] = (round(c * 255) for c in colorsys.hsv_to_rgb(hue, s, v))
    return bytes(out)


def copy_icon(original: Path, target: Path) -> bool:
    import ctypes
    from ctypes import wintypes
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.LoadLibraryExW.restype = wintypes.HMODULE
    k32.FindResourceW.restype = wintypes.HANDLE
    k32.FindResourceW.argtypes = [wintypes.HMODULE, ctypes.c_void_p, ctypes.c_void_p]
    k32.LoadResource.restype = wintypes.HANDLE
    k32.LoadResource.argtypes = [wintypes.HMODULE, wintypes.HANDLE]
    k32.LockResource.restype = ctypes.c_void_p
    k32.LockResource.argtypes = [wintypes.HANDLE]
    k32.SizeofResource.argtypes = [wintypes.HMODULE, wintypes.HANDLE]
    k32.BeginUpdateResourceW.restype = wintypes.HANDLE
    k32.UpdateResourceW.argtypes = [wintypes.HANDLE, ctypes.c_void_p, ctypes.c_void_p, wintypes.WORD, ctypes.c_void_p,
                                    wintypes.DWORD]
    k32.EndUpdateResourceW.argtypes = [wintypes.HANDLE, wintypes.BOOL]
    k32.FreeLibrary.argtypes = [wintypes.HMODULE]
    k32.LoadLibraryExW.argtypes = [wintypes.LPCWSTR, wintypes.HANDLE, wintypes.DWORD]
    k32.BeginUpdateResourceW.argtypes = [wintypes.LPCWSTR, wintypes.BOOL]
    enum_proc = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HMODULE, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p)
    k32.EnumResourceNamesW.argtypes = [wintypes.HMODULE, ctypes.c_void_p, enum_proc, ctypes.c_void_p]
    RT_ICON, RT_GROUP_ICON = 3, 14
    module = k32.LoadLibraryExW(str(original), None, 0x2 | 0x20)
    if not module:
        return False
    try:
        names: list = []
        callback = enum_proc(lambda h, t, name, p: names.append(name) or False)
        k32.EnumResourceNamesW(module, ctypes.c_void_p(RT_GROUP_ICON), callback, None)
        if not names:
            return False

        def data(name, kind) -> bytes | None:
            found = k32.FindResourceW(module, ctypes.c_void_p(name), ctypes.c_void_p(kind))
            if not found:
                return None
            return ctypes.string_at(k32.LockResource(k32.LoadResource(module, found)), k32.SizeofResource(module, found))

        group = data(names[0], RT_GROUP_ICON)
        if group is None or len(group) < 6:
            return False
        count = int.from_bytes(group[4:6], "little")
        images = []
        for i in range(count):
            entry = group[6 + 14 * i: 6 + 14 * (i + 1)]
            icon_id = int.from_bytes(entry[12:14], "little")
            image = data(icon_id, RT_ICON)
            if image is not None:
                images.append((icon_id, recolor_icon(image)))
    finally:
        k32.FreeLibrary(module)
    update = k32.BeginUpdateResourceW(str(target), False)
    if not update:
        return False
    for icon_id, image in images:
        buf = ctypes.create_string_buffer(image, len(image))
        k32.UpdateResourceW(update, ctypes.c_void_p(RT_ICON), ctypes.c_void_p(icon_id), 0, buf, len(image))
    buf = ctypes.create_string_buffer(group, len(group))
    k32.UpdateResourceW(update, ctypes.c_void_p(RT_GROUP_ICON), ctypes.c_void_p(1), 0, buf, len(group))
    return bool(k32.EndUpdateResourceW(update, False))


TAIL = b"BFEN"


def launcher_tail(exe: Path) -> Path | None:
    try:
        data = exe.read_bytes()
    except OSError:
        return None
    if len(data) < 9 or data[-4:] != TAIL:
        return None
    size = int.from_bytes(data[-8:-4], "little")
    if size <= 0 or size > len(data) - 8:
        return None
    try:
        return Path(data[-8 - size:-8].decode("utf-8"))
    except UnicodeDecodeError:
        return None


def set_tail(exe: Path, engine: Path | None) -> None:
    data = exe.read_bytes()
    if launcher_tail(exe) is not None:
        data = data[:-8 - int.from_bytes(data[-8:-4], "little")]
    if engine is not None:
        text = engine.resolve().as_posix().encode("utf-8")
        data += text + len(text).to_bytes(4, "little") + TAIL
    exe.write_bytes(data)


def index_file() -> Path | None:
    local = os.environ.get("LOCALAPPDATA")
    return Path(local) / "Excalibur" / "engines.txt" if local else None


def remember(engine: Path) -> None:
    index = index_file()
    if index is None:
        return
    lines = [line.strip() for line in (index.read_text(encoding="utf-8").splitlines() if index.exists() else []) if line.strip()]
    entry = engine.resolve().as_posix()
    known = [line for line in dict.fromkeys(lines) if line == entry or (Path(line) / MARKER).exists()]
    if entry not in known:
        known.append(entry)
    if known != lines:
        index.parent.mkdir(parents=True, exist_ok=True)
        index.write_text("\n".join(known) + "\n", encoding="utf-8")


VULKAN_COPIES = (EXE, VULKAN_EXE)


def only_vulkan_copy(folder: Path) -> bool:
    entries = list(folder.iterdir()) if folder.is_dir() else []
    return bool(entries) and all(p.is_file() and p.name in VULKAN_COPIES for p in entries)


def player_engine_home() -> Path | None:
    local = os.environ.get("LOCALAPPDATA")
    return Path(local) / "Excalibur" / "Engine" if local else None


def player_engine_dir(game: Path) -> Path | None:
    if installed(game) and outside(game, engine_dir(game)):
        return None
    home = player_engine_home()
    if home is None:
        return None
    for n in range(1, 100):
        folder = home if n == 1 else home.with_name(f"{home.name}-{n}")
        marker = folder / MARKER
        if marker.exists():
            try:
                recorded = json.loads(marker.read_text(encoding="utf-8")).get("game")
            except (OSError, ValueError):
                recorded = None
            if recorded and same_folder(Path(recorded), game):
                return folder
            if recorded and (Path(recorded) / EXE).exists():
                continue
        if only_vulkan_copy(folder):
            for p in folder.iterdir():
                p.unlink()
        if not marker.exists() and (not folder.exists() or all(p.name in CARRIED for p in folder.iterdir())):
            return folder
    return None


CARRIED = ("storage", "storage-official", LOGS)


def same_folder(a: Path, b: Path) -> bool:
    return os.path.normcase(str(a.resolve())) == os.path.normcase(str(b.resolve()))


def outside(game: Path, engine: Path) -> bool:
    return not same_folder(engine, game / ENGINE)


def engine_dir(game: Path) -> Path:
    tail = launcher_tail(game / EXE)
    if tail is not None:
        return tail
    legacy = game / MARKER
    if legacy.exists():
        try:
            value = json.loads(legacy.read_text(encoding="utf-8")).get("engine_dir")
        except (OSError, ValueError):
            value = None
        return Path(value) if value else game / ENGINE
    index = index_file()
    for line in (index.read_text(encoding="utf-8").splitlines() if index and index.exists() else []):
        candidate = Path(line.strip()) / MARKER
        try:
            recorded = json.loads(candidate.read_text(encoding="utf-8")).get("game") if candidate.exists() else None
        except (OSError, ValueError):
            recorded = None
        if recorded and same_folder(Path(recorded), game):
            return candidate.parent
    return game / ENGINE


def marker_path(game: Path, engine: Path | None = None) -> Path:
    engine = engine_dir(game) if engine is None else engine
    return engine / MARKER if outside(game, engine) else game / MARKER


def backup_path(game: Path, engine: Path | None = None) -> Path:
    engine = engine_dir(game) if engine is None else engine
    return engine / BACKUP if outside(game, engine) else game / BACKUP


def installed(game: Path) -> bool:
    return marker_path(game).exists() or (game / MARKER).exists()


def settle(game: Path, engine: Path) -> None:
    for name, want in ((MARKER, marker_path(game, engine)), (BACKUP, backup_path(game, engine))):
        for have in (game / name, engine / name):
            if same_folder(have, want) or not have.exists():
                continue
            if want.exists():
                have.unlink()
            else:
                want.parent.mkdir(parents=True, exist_ok=True)
                shutil.move(str(have), str(want))


def read_marker(game: Path, engine: Path | None = None) -> dict:
    path = marker_path(game, engine)
    return json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}


def placed(game: Path, marker: dict, engine: Path) -> None:
    if outside(game, engine):
        marker["engine_dir"] = engine.resolve().as_posix()
        added = [name for name in marker.get("added", []) if name not in (ENGINE, MARKER)]
        remember(engine)
    else:
        marker.pop("engine_dir", None)
        added = [name for name in marker.get("added", []) if name not in (ENGINE, MARKER)] + [ENGINE, MARKER]
    marker["added"] = sorted(added)
    marker["game"] = str(game.resolve())


def relaunch(game: Path, marker: dict, engine: Path) -> None:
    exe = game / EXE
    before = sha256(exe)
    if before not in (marker.get("stub_sha256"), *marker.get("stub_history", [])):
        return
    set_tail(exe, engine if outside(game, engine) else None)
    after = sha256(exe)
    if after != before:
        marker["stub_history"] = [h for h in marker.get("stub_history", []) + [before] if h][-10:]
        marker["stub_sha256"] = after
    vulkan = engine / "bin" / "vulkan"
    if vulkan.is_dir():
        shutil.copy2(exe, vulkan / VULKAN_EXE)


def move(game: Path, target: Path, owner_folder: bool = False) -> str:
    guard(game, owner_folder)
    if not installed(game):
        raise InstallError(f"{game}: not installed (no {MARKER})")
    current = engine_dir(game)
    if excalibur_export.running_from(current):
        raise InstallError("close Brawlhalla first")
    target = target.resolve()
    if same_folder(target, current):
        return f"the engine is already in {target}"
    if only_vulkan_copy(target):
        for p in target.iterdir():
            p.unlink()
    if target.exists() and any(target.iterdir()):
        raise InstallError(f"{target} isn't empty: pick a new or empty folder")
    if current.resolve() in target.parents or target in current.resolve().parents:
        raise InstallError(f"{target} is inside {current} (or the other way round)")
    settle(game, current)
    if target.exists():
        target.rmdir()
    target.parent.mkdir(parents=True, exist_ok=True)
    if current.exists():
        shutil.move(str(current), str(target))
    else:
        target.mkdir()
    for name in (MARKER, BACKUP):
        if (game / name).exists() and outside(game, target) and not (target / name).exists():
            shutil.move(str(game / name), str(target / name))
        elif (target / name).exists() and not outside(game, target):
            shutil.move(str(target / name), str(game / name))
    marker = read_marker(game, target)
    placed(game, marker, target)
    relaunch(game, marker, target)
    marker_path(game, target).write_text(json.dumps(marker, indent=1) + "\n", encoding="utf-8")
    return f"moved the engine from {current} to {target}"


def storage_dir(folder: Path) -> Path | None:
    found = sorted((folder / "storage").glob("BhPort*")) if (folder / "storage").exists() else []
    return found[0] if found else None


def shell_folder(env: str, csidl: int, fallback: str) -> Path:
    given = os.environ.get(env)
    if given:
        return Path(given)
    if os.name == "nt":
        import ctypes
        buf = ctypes.create_unicode_buffer(32768)
        if ctypes.windll.shell32.SHGetFolderPathW(None, csidl, None, 0, buf) == 0 and buf.value:
            return Path(buf.value)
    return Path.home() / fallback if fallback else Path.home()


def documents_folder() -> Path:
    return shell_folder("BH_PORT_DOCUMENTS_DIR", 5, "Documents")


def profile_folder() -> Path:
    return shell_folder("BH_PORT_USER_DIR", 40, "")


SAVES, CACHE = "Saves", "Cache"
EXCALIBUR_SAVES, OFFICIAL_SAVES = "Excalibur", "Official"
DOCUMENTS_KEPT = ("Settings", "Mods", "Screenshots", "Videos", "Workshop", "Logs", "Old")


def player_saves_dirs(engine: Path) -> tuple[Path, Path]:
    home = player_engine_home()
    if home is not None:
        if same_folder(engine, home):
            return home.parent / SAVES, home.parent / CACHE
        m = re.fullmatch(re.escape(home.name) + r"-(\d+)", engine.name, re.IGNORECASE)
        if m and same_folder(engine.parent, home.parent):
            return home.parent / f"{SAVES}-{m.group(1)}", home.parent / f"{CACHE}-{m.group(1)}"
    return engine / SAVES, engine / CACHE


def saves_of(game: Path) -> Path | None:
    value = read_marker(game).get("saves_dir") if installed(game) else None
    return Path(value) if value else None


def excalibur_documents(game: Path) -> Path | None:
    return documents_folder() / "Excalibur" if saves_of(game) is not None else None


def documents_file(documents: Path, name: str) -> Path:
    settings = documents / "Settings"
    return settings / name if settings.is_dir() else documents / name


def report_file(documents: Path, name: str) -> Path:
    logs = documents / "Logs"
    if not (documents / "Settings").is_dir() or not logs.is_dir():
        return documents / name
    try:
        text = (logs / "bh-session.txt").read_text(encoding="utf-8", errors="replace").strip()
    except OSError:
        text = ""
    if re.match(r"\d{4}-\d\d-\d\d", text) and (logs / text[:10] / name).exists():
        return logs / text[:10] / name
    days = sorted(p for p in logs.glob("????-??-??") if p.is_dir() and (p / name).exists())
    return days[-1] / name if days else documents / name


def merge_into(src: Path, dst: Path, old: Path, moved: list[str], newer_wins: bool = False) -> None:
    if not src.exists():
        return
    if src.is_dir() and not src.is_symlink():
        if dst.exists() and not dst.is_dir():
            merge_into(src, old / src.name, old.parent / (old.name + "-more"), moved, newer_wins)
            return
        dst.mkdir(parents=True, exist_ok=True)
        for child in sorted(src.iterdir()):
            merge_into(child, dst / child.name, old / child.name, moved, newer_wins)
        try:
            src.rmdir()
        except OSError:
            pass
        return
    if dst.is_file() and filecmp.cmp(src, dst, shallow=False):
        src.unlink()
        return
    if (newer_wins and dst.is_file() and src.stat().st_mtime > dst.stat().st_mtime
            and not any(m.endswith(f" -> {dst}") for m in moved)):
        merge_into(dst, old, old, moved)
    target = dst if not dst.exists() else old
    n = 1
    while target.exists():
        n += 1
        target = old.with_name(f"{old.stem} ({n}){old.suffix}")
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.move(str(src), str(target))
    moved.append(f"{src} -> {target}")


def newest_first(folders: list[Path]) -> list[Path]:
    return sorted(folders, key=lambda p: p.stat().st_mtime, reverse=True)


def adopt_storage(storage: Path, saves: Path, cache: Path, documents: Path | None, replays: Path | None,
                  moved: list[str]) -> None:
    if not storage.is_dir():
        return
    old = saves / "Old" / storage.name
    homes = newest_first([p for p in storage.iterdir() if p.is_dir() and p.name.lower().startswith("bhport")])
    for home in homes:
        for child in sorted(home.iterdir()):
            if child.name == "Cache":
                merge_into(child, cache, old / home.name / "Cache", moved, True)
            elif child.name == "Documents" and documents is not None:
                for doc in sorted(child.iterdir()):
                    if doc.name == "Excalibur" and doc.is_dir():
                        merge_into(doc, documents, saves / "Old" / "Documents-Excalibur" / home.name, moved, True)
                    else:
                        merge_into(doc, saves / "Documents" / doc.name, old / home.name / "Documents" / doc.name, moved, True)
                try:
                    child.rmdir()
                except OSError:
                    pass
            elif child.name == "User" and replays is not None:
                for item in sorted(child.iterdir()):
                    if item.name == "BrawlhallaReplays" and item.is_dir():
                        merge_into(item, replays, saves / "Old" / "BrawlhallaReplays" / home.name, moved, True)
                    else:
                        merge_into(item, saves / "User" / item.name, old / home.name / "User" / item.name, moved, True)
                try:
                    child.rmdir()
                except OSError:
                    pass
            else:
                merge_into(child, saves / child.name, old / home.name / child.name, moved, True)
        try:
            home.rmdir()
        except OSError:
            pass
    for child in sorted(storage.iterdir()):
        merge_into(child, saves / child.name, old / child.name, moved, True)
    try:
        storage.rmdir()
    except OSError:
        pass


def clear_documents(documents: Path, moved: list[str]) -> None:
    if not documents.is_dir():
        return
    old = documents / "Old"
    for child in sorted(documents.iterdir()):
        if child.name not in DOCUMENTS_KEPT:
            merge_into(child, old / child.name, old / "more" / child.name, moved)


def adopt_mods(game: Path, documents: Path, moved: list[str]) -> None:
    stamp = int(time.time() * 1000)
    src, mods = documents / "Mods", game / "mods"
    if src.is_dir() and not src.is_symlink():
        mods.mkdir(parents=True, exist_ok=True)
        for child in sorted(src.iterdir()):
            dst = mods / child.name
            if child.is_dir() and dst.exists():
                target = game / "mods-replaced" / f"{child.name}-{stamp}"
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.move(str(child), str(target))
                moved.append(f"{child} -> {target}")
            else:
                merge_into(child, dst, game / "mods-replaced" / f"{child.name}-{stamp}", moved)
        try:
            src.rmdir()
        except OSError:
            pass
    aside = documents / "Old" / "Mods"
    for kind in ("removed", "replaced"):
        merge_into(aside / kind.capitalize(), game / f"mods-{kind}", game / f"mods-{kind}" / f"documents-{stamp}", moved)
    try:
        aside.rmdir()
    except OSError:
        pass


def adopt_saves(game: Path, owner_folder: bool = False) -> str:
    guard(game, owner_folder)
    if not installed(game):
        raise InstallError(f"{game}: not installed (no {MARKER})")
    engine = engine_dir(game)
    if excalibur_export.running_from(engine) or excalibur_export.running_from(game):
        raise InstallError("close Brawlhalla first")
    marker = read_marker(game, engine)
    first = not marker.get("saves_dir")
    if first:
        saves, cache = player_saves_dirs(engine)
    else:
        saves = Path(marker["saves_dir"])
        cache = Path(marker.get("cache_dir") or player_saves_dirs(engine)[1])
    documents = documents_folder() / "Excalibur"
    moved: list[str] = []
    (saves / EXCALIBUR_SAVES).mkdir(parents=True, exist_ok=True)
    (saves / OFFICIAL_SAVES).mkdir(parents=True, exist_ok=True)
    if first and (engine / "storage").is_dir() and any(p.is_dir() and p.name.lower().startswith("bhport")
                                                     for p in (engine / "storage").iterdir()):
        clear_documents(documents, moved)
    adopt_storage(engine / "storage", saves / EXCALIBUR_SAVES, cache, documents,
                  profile_folder() / "BrawlhallaReplays" / "Excalibur", moved)
    loose = saves / EXCALIBUR_SAVES / "User" / "BrawlhallaReplays"
    if loose.is_dir():
        merge_into(loose, profile_folder() / "BrawlhallaReplays" / "Excalibur",
                   saves / EXCALIBUR_SAVES / "Old" / "BrawlhallaReplays" / "User", moved)
        try:
            loose.parent.rmdir()
        except OSError:
            pass
    adopt_storage(engine / "storage-official", saves / OFFICIAL_SAVES, cache, None,
                  profile_folder() / "BrawlhallaReplays", moved)
    adopt_mods(game, documents, moved)
    marker["saves_dir"] = saves.resolve().as_posix()
    marker["cache_dir"] = cache.resolve().as_posix()
    marker_path(game, engine).write_text(json.dumps(marker, indent=1) + "\n", encoding="utf-8")
    if moved:
        log = saves / "moved.txt"
        with log.open("a", encoding="utf-8") as f:
            f.write(time.strftime("%Y-%m-%d %H:%M:%S") + f" {len(moved)} moved\n" + "".join(m + "\n" for m in moved))
    return (f"saves in {saves} ({EXCALIBUR_SAVES}, {OFFICIAL_SAVES}), cache in {cache}, Excalibur's documents in {documents}"
            + (f"; {len(moved)} moved, listed in {saves / 'moved.txt'}" if moved else ""))


def install(game: Path, source: Path, owner_folder: bool = False, engine_at: Path | None = None) -> str:
    guard(game, owner_folder)
    for name in ENGINE_DIRS[:1]:
        if not (source / name / "hl.exe").exists():
            raise InstallError(f"{source}: no {name}/hl.exe (export it with tools/excalibur_export.py)")
    stub = build_stub()
    stub_hash = sha256(stub)
    if engine_at is not None and installed(game) and not same_folder(engine_at, engine_dir(game)):
        print(move(game, engine_at, owner_folder))
    engine = engine_at.resolve() if engine_at is not None else engine_dir(game)
    engine.mkdir(parents=True, exist_ok=True)
    settle(game, engine)
    marker = read_marker(game, engine)
    backup = backup_path(game, engine)
    current = sha256(game / EXE)
    if current != stub_hash and current != marker.get("stub_sha256") and current not in marker.get("stub_history", []):
        shutil.copy2(game / EXE, backup)
        marker["original_sha256"] = current
    elif not backup.exists():
        raise InstallError(f"{game}: {EXE} is the launcher but {BACKUP} is missing (verify the game files in Steam)")
    for name in ENGINE_DIRS:
        if (engine / name).exists():
            shutil.rmtree(engine / name)
    shutil.copytree(source / "bin", engine / "bin", ignore=shutil.ignore_patterns(*UNUSED, *HOSTED))
    shutil.copy2(VM_DLL, engine / "bin" / VM_DLL.name)
    official_native = engine / "official" / "native"
    if official_native.is_dir():
        for dll in official_native.iterdir():
            shutil.copy2(dll, engine / "bin" / dll.name)
    if (source / "bin-vulkan").exists():
        (engine / "bin" / "vulkan").mkdir()
        for name in DXVK:
            if (source / "bin-vulkan" / name).exists():
                shutil.copy2(source / "bin-vulkan" / name, engine / "bin" / "vulkan" / name)
    logs = engine / LOGS
    logs.mkdir(exist_ok=True)
    for name in ("boot.txt", "boot-previous.txt", "starts.txt"):
        if (engine / name).exists():
            os.replace(engine / name, logs / name)
    saves = storage_dir(source)
    if not (engine / "storage").exists() and saves is not None and not marker.get("saves_dir"):
        shutil.copytree(saves, engine / "storage" / saves.name)
    (game / BRIDGE_EXE).unlink(missing_ok=True)
    marker["added"] = sorted(set(marker.get("added", [])) - {BRIDGE_EXE})
    placed(game, marker, engine)
    new = game / (EXE + ".excalibur-new")
    shutil.copy2(stub, new)
    icon = copy_icon(backup, new)
    set_tail(new, engine if outside(game, engine) else None)
    stub_hash = sha256(new)
    if (engine / "bin" / "vulkan").is_dir():
        shutil.copy2(new, engine / "bin" / "vulkan" / VULKAN_EXE)
    os.replace(new, game / EXE)
    history = [h for h in marker.get("stub_history", []) + [marker.get("stub_sha256")] if h][-10:]
    marker.pop("original", None)
    marker.update({"stub_sha256": stub_hash, "stub_history": history, "discord_bridge": True, "icon": icon,
                   "engine_from": str(source), "installed": time.strftime("%Y-%m-%d %H:%M:%S"),
                   "version": excalibur_export_version(source)})
    marker_path(game, engine).write_text(json.dumps(marker, indent=1) + "\n", encoding="utf-8")
    where = f"; the engine, marker and original launcher in {engine}" if outside(game, engine) else ""
    return (f"installed the new engine from {source} into {game} ({', '.join(marker['added']) or EXE}){where}; "
            f"original launcher kept as {BACKUP}")


def excalibur_export_version(source: Path) -> str:
    readme = source / "README.md"
    m = re.search(r"Brawlhalla v([\d.]+)", readme.read_text(encoding="utf-8")) if readme.exists() else None
    return m.group(1) if m else "?"


def restore_launcher(game: Path, owner_folder: bool = False) -> str | None:
    guard(game, owner_folder)
    engine = engine_dir(game)
    if not marker_path(game, engine).exists() and not (game / MARKER).exists():
        return None
    settle(game, engine)
    marker = read_marker(game, engine)
    backup = backup_path(game, engine)
    current = sha256(game / EXE)
    if current == marker.get("stub_sha256"):
        return None
    older = current in marker.get("stub_history", [])
    if not older:
        shutil.copy2(game / EXE, backup)
        marker["original_sha256"] = current
    elif not backup.exists():
        raise InstallError(f"{game}: {EXE} is an older Excalibur launcher but {BACKUP} is missing (verify the game files in Steam)")
    stub = build_stub()
    new = game / (EXE + ".excalibur-new")
    shutil.copy2(stub, new)
    icon = copy_icon(backup, new)
    set_tail(new, engine if outside(game, engine) else None)
    stub_hash = sha256(new)
    vulkan = engine / "bin" / "vulkan"
    if vulkan.is_dir():
        shutil.copy2(new, vulkan / VULKAN_EXE)
    os.replace(new, game / EXE)
    history = [h for h in marker.get("stub_history", []) + [marker.get("stub_sha256")] if h][-10:]
    chosen = marker.pop("original", None)
    marker.update({"stub_sha256": stub_hash, "stub_history": history, "icon": icon})
    marker_path(game, engine).write_text(json.dumps(marker, indent=1) + "\n", encoding="utf-8")
    if chosen:
        return f"{EXE} is Excalibur's launcher again"
    return f"{EXE} wasn't Excalibur's launcher any more (Steam or another program replaced it): put it back"


def original_launcher(game: Path, owner_folder: bool = False) -> str:
    guard(game, owner_folder)
    if not installed(game):
        raise InstallError(f"{game}: not installed (no {MARKER})")
    engine = engine_dir(game)
    settle(game, engine)
    marker = read_marker(game, engine)
    backup = backup_path(game, engine)
    current = sha256(game / EXE)
    if current == marker.get("stub_sha256") or current in marker.get("stub_history", []):
        if not backup.exists() or sha256(backup) != marker.get("original_sha256"):
            raise InstallError(f"{BACKUP} is missing or changed: verify the game files in Steam instead")
        if outside(game, engine):
            remember(engine)
        shutil.copy2(backup, game / EXE)
    marker["original"] = True
    marker_path(game, engine).write_text(json.dumps(marker, indent=1) + "\n", encoding="utf-8")
    return f"{EXE} is Steam's own launcher again; Excalibur stays built in {engine}"


def uninstall(game: Path, purge: bool = False, owner_folder: bool = False) -> str:
    guard(game, owner_folder)
    if not installed(game):
        raise InstallError(f"{game}: not installed (no {MARKER})")
    engine = engine_dir(game)
    settle(game, engine)
    marker = read_marker(game, engine)
    backup = backup_path(game, engine)
    if sha256(game / EXE) == marker["stub_sha256"]:
        if not backup.exists() or sha256(backup) != marker["original_sha256"]:
            raise InstallError(f"{BACKUP} is missing or changed: verify the game files in Steam instead")
        shutil.copy2(backup, game / EXE)
    backup.unlink(missing_ok=True)
    names = marker.get("added", []) + ([] if ENGINE in marker.get("added", []) else [ENGINE])
    for name in names:
        path = engine if name == ENGINE else game / name
        if name == ENGINE and path.exists():
            for child in path.iterdir():
                if child.name in ("storage", "storage-official") and not purge:
                    continue
                shutil.rmtree(child) if child.is_dir() else child.unlink()
            if purge or not any(path.iterdir()):
                shutil.rmtree(path)
        elif path.is_file() and name != MARKER:
            path.unlink()
    marker_path(game, engine).unlink(missing_ok=True)
    (game / MARKER).unlink(missing_ok=True)
    kept = "" if purge or not (engine / "storage").exists() else f"; saves kept in {engine / 'storage'}"
    if marker.get("saves_dir") and not kept:
        kept = f"; saves kept in {marker['saves_dir']}"
    return f"uninstalled from {game}: {EXE} restored{kept}"


def check(game: Path, seconds: int) -> tuple[bool, str]:
    if any(game.resolve() == p.resolve() for p in OWNER_FOLDERS if p.exists()):
        raise InstallError(f"{game} is the owner's folder: check a test install (sim) instead")
    if excalibur_export.running_from(game):
        raise InstallError(f"something runs from {game}")
    from tools import excalibur_build
    env = dict(os.environ, BH_PORT_BROWSER="off", BH_PORT_NATIVEPROCESS_ARGS=excalibur_build.TEST_PIPE,
               SteamAppId=STEAM_APP_ID)
    for key in ("BH_PORT_APP_DIR", "BH_PORT_STORAGE_DIR", "BH_PORT_LOG"):
        env.pop(key, None)
    proc = subprocess.Popen([str(game / EXE)], cwd=game, env=env)
    try:
        proc.wait(timeout=seconds)
    except subprocess.TimeoutExpired:
        pass
    for exe in excalibur_export.running_from(game):
        subprocess.run(["powershell", "-NoProfile", "-Command",
                        f"Get-CimInstance Win32_Process | Where-Object {{ $_.ExecutablePath -eq '{exe}' }} | "
                        "ForEach-Object { Stop-Process -Id $_.ProcessId -Force }"], capture_output=True)
    proc.wait(timeout=30)
    engine = engine_dir(game)
    log = engine / LOGS / "boot.txt"
    saves = storage_dir(engine)
    errors = saves / "Documents" / "Excalibur" / "bh-errors.txt" if saves else Path("-")
    if (documents := excalibur_documents(game)) is not None:
        errors = report_file(documents, "bh-errors.txt")
    read = lambda p: p.read_text(encoding="utf-8", errors="replace") if p.exists() else ""
    ok, report = excalibur_export.boot_verdict(read(log), read(errors))
    return ok, report + "\n" + starts(game, last=1)


STEAM_APP_ID = "291550"


def starts(game: Path, last: int = 5) -> str:
    path = engine_dir(game) / LOGS / "starts.txt"
    if not path.exists():
        boot = engine_dir(game) / LOGS / "boot.txt"
        seen = f"; boot.txt from {time.strftime('%Y-%m-%d %H:%M:%S', time.localtime(boot.stat().st_mtime))}" \
            if boot.exists() else "; no boot.txt either (not started through the launcher since the install)"
        return "starts: none recorded (no start since a launcher that records them was installed)" + seen
    lines = [ln for ln in path.read_text(encoding="utf-8", errors="replace").splitlines() if ln.strip()]
    play = [ln for ln in lines if ln.endswith(f"steam={STEAM_APP_ID}")]
    verdict = f"last start from Steam's Play: {play[-1].split(' steam=')[0]}" if play else "no start from Steam's Play"
    return "\n".join([f"starts: {len(lines)} recorded, {verdict}"] + [f"  {ln}" for ln in lines[-last:]])


def sim(version: str) -> Path:
    source = ROOT / "build" / "game-test" / f"port-{version}"
    target = ROOT / "build" / "game-test" / f"steam-sim-{version}"
    if target.exists() and installed(target):
        raise InstallError(f"{target} has an install: uninstall it first")
    made, kept = excalibur_export.link_install(source, target)
    print(f"steam-sim: {target} ({made} linked, {kept} kept)")
    return target


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("command", choices=["stub", "sim", "install", "move", "adopt-saves", "uninstall", "check", "status"])
    p.add_argument("--game", type=Path, help="the Brawlhalla install folder")
    p.add_argument("--from", dest="source", type=Path, default=ROOT.parent / "build" / "excalibur-engine",
                   help="the exported Excalibur-on-Heaps folder (tools/excalibur_export.py)")
    p.add_argument("--version", default=port_base.BASE, help="sim: the test install's version (default: "
                   "tools/port_base.py BASE)")
    p.add_argument("--seconds", type=int, default=90)
    p.add_argument("--purge", action="store_true", help="uninstall: remove the saves too")
    p.add_argument("--engine-dir", type=Path, help="install, move: where the engine folder goes (default <game>/excalibur-engine)")
    p.add_argument("--owner-folder", action="store_true", help="allow the owner's folders")
    a = p.parse_args(argv)
    try:
        if a.command == "stub":
            print(f"launcher: {build_stub()} ({STUB.stat().st_size} bytes)")
            return 0
        if a.command == "sim":
            sim(a.version)
            return 0
        if a.game is None:
            raise InstallError("--game is required")
        if a.command == "install":
            print(install(a.game, a.source, a.owner_folder, a.engine_dir))
        elif a.command == "move":
            if a.engine_dir is None:
                raise InstallError("--engine-dir is required")
            print(move(a.game, a.engine_dir, a.owner_folder))
        elif a.command == "adopt-saves":
            print(adopt_saves(a.game, a.owner_folder))
        elif a.command == "uninstall":
            print(uninstall(a.game, a.purge, a.owner_folder))
        elif a.command == "check":
            ok, report = check(a.game, a.seconds)
            print(("BOOT OK: " if ok else "BOOT FAILED: ") + report)
            return 0 if ok else 1
        else:
            marker = marker_path(a.game)
            print(marker.read_text(encoding="utf-8") if marker.exists() else f"{a.game}: not installed")
            if marker.exists():
                print(starts(a.game))
    except InstallError as e:
        print(f"port_steam_install: {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
