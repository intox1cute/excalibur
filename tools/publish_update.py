"""Build and publish a reviewed game update from committed Excalibur sources.

The launcher also uses this command for the local source-review step.  Source
changes are deliberately committed only by the explicit ``--commit-reviewed``
operation; publishing never stages or commits files implicitly.
"""
from __future__ import annotations

import argparse
import ast
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from tools import game_files, player_kit, player_release, pins, prepare_update


def run(args: list[str], cwd: Path = ROOT, env: dict | None = None) -> str:
    result = subprocess.run(args, cwd=cwd, env=env, capture_output=True, text=True, encoding="utf-8", errors="replace")
    if result.returncode:
        raise ValueError(f"{args[0]} failed: {result.stderr.strip() or result.stdout.strip()}")
    return result.stdout.strip()


def require_clean(repo: Path) -> None:
    if run(["git", "status", "--porcelain"], repo):
        raise ValueError(f"Commit the reviewed source changes in {repo} before publishing.")


def source_repositories() -> list[tuple[str, Path]]:
    """Return the same three source repositories used by the release build."""
    fields = pins.pins()
    candidates = [("engine", ROOT), ("layer", Path(fields["repo"])),
                  ("server", Path(fields["server-repo"]))]
    out: list[tuple[str, Path]] = []
    seen: set[Path] = set()
    for name, repo in candidates:
        repo = repo.resolve()
        if repo in seen:
            continue
        seen.add(repo)
        out.append((name, repo))
    return out


def source_status() -> list[dict[str, object]]:
    result = []
    for name, repo in source_repositories():
        if not repo.is_dir():
            raise ValueError(f"The {name} source repository is missing: {repo}")
        status = run(["git", "status", "--short"], repo)
        result.append({"name": name, "path": str(repo), "clean": not bool(status), "status": status})
    return result


def commit_reviewed(report: Path, message: str) -> None:
    """Commit the reviewed source work, but never push it.

    This is a separate, user-confirmed launcher action.  Keeping it separate
    from ``publish`` means a failed build or a failed GitHub request cannot
    leave the source repositories half-staged as a side effect of publishing.
    """
    report = report.resolve(strict=True)
    if not (report / "protocol.json").is_file() or not (report / "README.md").is_file():
        raise ValueError("Choose a completed game-update report before committing source changes.")
    if os.environ.get("EXCALIBUR_LAYER_COMMIT") or os.environ.get("EXCALIBUR_SERVER_COMMIT"):
        raise ValueError("Clear commit pin overrides before committing the current source branches.")
    if not message.strip():
        raise ValueError("The source commit message cannot be empty.")

    states = source_status()
    dirty = [state for state in states if not state["clean"]]
    if not dirty:
        print(json.dumps(states, indent=2), flush=True)
        print("All source repositories are already clean; nothing to commit.", flush=True)
        return

    for state in dirty:
        repo = Path(str(state["path"]))
        print(f"Staging reviewed changes in {state['name']}: {repo}", flush=True)
        run(["git", "add", "--update"], repo)
        if state["name"] in ("engine", "layer"):
            for suffix in (".json", ".aliases.json", ".packets.json"):
                path = repo / "client" / "symbols" / (player_kit.VERSION + suffix)
                if path.is_file():
                    run(["git", "add", "--", str(path)], repo)

    commits: dict[str, str] = {}
    for state in dirty:
        repo = Path(str(state["path"]))
        staged = run(["git", "diff", "--cached", "--name-only"], repo)
        if not staged:
            continue
        run(["git", "-c", "user.name=Excalibur", "-c", "user.email=excalibur@noreply.invalid",
             "commit", "-m", message.strip() + " [skip ci]"], repo)
        commits[str(state["name"])] = run(["git", "rev-parse", "HEAD"], repo)

    (report / "reviewed.json").write_text(
        json.dumps({"commits": commits, "committed_utc": datetime.now(timezone.utc).isoformat()}, indent=2)
        + "\n", encoding="utf-8")
    print(json.dumps(source_status(), indent=2), flush=True)
    print("Reviewed source changes committed locally. Nothing was pushed.", flush=True)


def require_origin(repo: Path, expected: str) -> None:
    url = run(["git", "remote", "get-url", "origin"], repo)
    actual = url.removesuffix(".git").removesuffix("/").casefold()
    allowed = {f"https://github.com/{expected}".casefold(), f"git@github.com:{expected}".casefold()}
    if actual not in allowed:
        raise ValueError(f"{repo}: origin must point to {expected}.")


def configured_version(path: Path) -> str:
    for node in ast.parse(path.read_bytes()).body:
        if isinstance(node, ast.Assign) and any(isinstance(t, ast.Name) and t.id == "VERSION" for t in node.targets):
            return ast.literal_eval(node.value)
    raise ValueError(f"No VERSION constant in {path}.")


def preflight(report: Path, *, clean: bool = True) -> tuple[str, Path, Path]:
    doc = json.loads((report / "protocol.json").read_bytes())
    wanted = doc["steam_sha256"]
    snapshot = report / "snapshot" / "steam.swf"
    if prepare_update.digest(snapshot) != wanted:
        raise ValueError("The analyzed Steam snapshot changed. Run analysis again.")
    version = player_kit.VERSION
    swf = ROOT / "versions" / version / "BrawlhallaAir.swf"
    receipt = report / "client-import.json"
    imported = json.loads(receipt.read_bytes()) if receipt.is_file() else {}
    if (imported.get("target") != version or imported.get("steam_sha256") != wanted
            or not swf.exists() or prepare_update.digest(swf) != wanted):
        raise ValueError(f"The client still targets {version}. Prepare the client for the Steam build before building or publishing.")
    for name in ("Game.swz", "Init.swz"):
        archive = swf.parent / name
        if not archive.exists() or prepare_update.digest(archive) != prepare_update.digest(snapshot.parent / name):
            raise ValueError(f"versions/{version}/{name} differs from the analyzed patch.")
    if configured_version(ROOT / "tools" / "player_engine.py") != version:
        raise ValueError("tools/player_engine.py and tools/player_kit.py must target the same game version.")
    for suffix, key in ((".json", "input_sha256"), (".packets.json", "swf_sha256")):
        path = ROOT / "client" / "symbols" / (version + suffix)
        if json.loads(path.read_bytes()).get(key) != wanted:
            raise ValueError(f"{path} does not describe the analyzed patch.")
    fields = pins.pins()
    layer, server = Path(fields["repo"]), Path(fields["server-repo"])
    if run(["git", "rev-parse", fields["branch"]], layer) != run(["git", "rev-parse", "HEAD"], layer):
        raise ValueError("Check out the layer's release branch before publishing.")
    if os.environ.get("EXCALIBUR_LAYER_COMMIT") or os.environ.get("EXCALIBUR_SERVER_COMMIT"):
        raise ValueError("Clear commit pin overrides before publishing the current branches.")
    if clean:
        for repo in (ROOT, layer, server):
            require_clean(repo)
    return wanted, layer, server


def verify_menu(engine: Path, report: Path, renderer: str) -> None:
    binary = engine / "bin"
    imported = json.loads((report / "client-import.json").read_bytes())
    steam = Path(imported["steam"])
    wanted = ROOT / "versions" / player_kit.VERSION
    if any(game_files.core(name) for name in game_files.differences(steam, game_files.listing(wanted))):
        raise ValueError("Steam changed its game files after client preparation. Prepare a new report.")
    log = report / f"client-{renderer}-boot.txt"
    log.unlink(missing_ok=True)
    with tempfile.TemporaryDirectory(prefix="excalibur-update-") as storage:
        env = dict(os.environ, BH_PORT_APP_DIR=str(steam),
                   BH_PORT_STORAGE_DIR=storage, BH_PORT_LOG=str(log), BH_PORT_STOP_AFTER_ERRORS="1")
        with subprocess.Popen([str(binary / "hl.exe"), f"game-{renderer}.hl"], cwd=binary, env=env,
                              stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) as process:
            deadline = time.monotonic() + 120
            try:
                while time.monotonic() < deadline:
                    content = log.read_text(encoding="utf-8", errors="replace") if log.is_file() else ""
                    if "BH_SPLICE " in content or "uncaught in " in content:
                        break
                    if "boot: main menu reached " in content:
                        print(f"Client reached the main menu ({renderer.upper()}).", flush=True)
                        return
                    if process.poll() is not None:
                        break
                    time.sleep(0.5)
            finally:
                if process.poll() is None:
                    process.terminate()
                    process.wait()
    raise ValueError(f"The client did not reach the main menu ({renderer.upper()}). See {log}")


def build_record(info: dict, wanted: str) -> dict:
    return {"release": info["release"], "swf_sha256": wanted, "engine_source": info["engine_source"],
            "air_pin": info["air_pin"], "source_commit": player_release.head(ROOT), "menu_verified": ["dx11", "dx12"]}


def build_client(report: Path) -> None:
    wanted, _, _ = preflight(report, clean=False)
    marker = report / "client-built.json"
    marker.unlink(missing_ok=True)
    repo = player_release.repos().get("excalibur")
    gh = shutil.which("gh") or str(ROOT / "build" / "github-cli" / "bin" / "gh.exe")
    if Path(gh).is_file():
        os.environ["PATH"] = str(Path(gh).parent) + os.pathsep + os.environ.get("PATH", "")
    else:
        repo = None
    name = player_release.next_release(repo, "excalibur", player_release.head(ROOT))
    info = player_kit.build(player_kit.DEFAULT_OUT, player_kit.DEFAULT_ENGINE, release=name)
    engine = player_kit.DEFAULT_ENGINE.resolve()
    print("Compiling the release client for DirectX 11 and DirectX 12...", flush=True)
    result = subprocess.run(["cmd", "/c", str(engine / "build.bat")], cwd=engine)
    if result.returncode or any(not (engine / "bin" / f"game-{renderer}.hl").is_file()
                                for renderer in ("dx11", "dx12")):
        raise ValueError("The client could not be compiled. See the build output.")
    for renderer in ("dx11", "dx12"):
        verify_menu(engine, report, renderer)
    marker.write_text(json.dumps(build_record(info, wanted), indent=2) + "\n", encoding="utf-8")


def install_preview(report: Path) -> None:
    wanted, _, _ = preflight(report, clean=False)
    kit = player_kit.DEFAULT_OUT
    info = json.loads((kit / "kit.json").read_bytes())
    marker = json.loads((report / "client-built.json").read_bytes())
    if (marker != build_record(info, wanted) or info["game"] != player_kit.VERSION
            or info["engine_source"] != player_release.engine_stamp.source_hash(ROOT)):
        raise ValueError("Build and verify the client before testing it online.")
    preview = report / "Preview" / "Game"
    receipt = preview / "excalibur-preview-check.json"
    receipt.unlink(missing_ok=True)
    (preview / "excalibur-match-passed.json").unlink(missing_ok=True)
    result = subprocess.run([sys.executable, "-u", str(kit / "player_engine.py"), "install",
                             "--game", str(preview), "--work", str(report / "Preview" / "Work")],
                            cwd=kit)
    if result.returncode:
        raise ValueError("The preview installation failed. See the build output.")
    receipt.write_text(json.dumps(marker), encoding="utf-8")


def verify_preview(report: Path, expected: dict, confirm_preview: bool) -> None:
    preview = report / "Preview" / "Game"
    installed = preview / "excalibur-preview-check.json"
    if not installed.is_file() or json.loads(installed.read_bytes()) != expected:
        raise ValueError("Сначала нажмите «Проверить онлайн» для текущей сборки.")
    passed = preview / "excalibur-match-passed.json"
    if not confirm_preview and (not passed.is_file() or json.loads(passed.read_bytes()) != expected):
        raise ValueError("Проверьте матч и подтвердите публикацию в лаунчере.")


def publish(report: Path, *, confirm_preview: bool = False) -> None:
    wanted, layer, server = preflight(report)
    repo = player_release.repos().get("excalibur", "")
    if len(repo.split("/")) != 2:
        raise ValueError("Configure the Excalibur release repository in tools/release_repos.json.")
    owner = repo.split("/")[0]
    require_origin(ROOT, repo)
    require_origin(layer, repo)
    require_origin(server, owner + "/excalibur-server")
    gh = shutil.which("gh") or str(ROOT / "build" / "github-cli" / "bin" / "gh.exe")
    if not Path(gh).is_file():
        raise ValueError("Install GitHub CLI (gh) before publishing.")
    env = dict(os.environ, GIT_TERMINAL_PROMPT="0", GCM_INTERACTIVE="never")
    if not env.get("GH_TOKEN") and not env.get("GITHUB_TOKEN"):
        run([gh, "auth", "switch", "--hostname", "github.com", "--user", owner], env=env)
    if run([gh, "api", "user", "--jq", ".login"], env=env).casefold() != owner.casefold():
        raise ValueError(f"Sign in to GitHub as {owner} before publishing.")
    env["PATH"] = str(Path(gh).parent) + os.pathsep + env.get("PATH", "")
    os.environ["PATH"] = env["PATH"]
    if env.get("GH_TOKEN"):
        os.environ["GH_TOKEN"] = env["GH_TOKEN"]
    current = {
        "engine": run(["git", "rev-parse", "HEAD"]),
        "layer": run(["git", "rev-parse", "HEAD"], cwd=layer),
        "server": run(["git", "rev-parse", "HEAD"], cwd=server),
    }
    published = report / "published.json"
    if published.exists() and json.loads(published.read_bytes()).get("commits") == current:
        raise ValueError("These engine, layer and server commits were already published from this report.")
    tag, previous = player_release.latest_sources(repo, "excalibur")
    source_key = player_release.sources_key("excalibur", player_kit.default_server())
    if previous == source_key:
        remote_server = run(["git", "ls-remote", "origin", "refs/heads/main"], cwd=server, env=env).split()[0]
        if remote_server == current["server"]:
            raise ValueError(f"The same engine, layer and server sources are already published as {tag}.")
    kit = player_kit.DEFAULT_OUT
    marker = report / "client-built.json"
    info = json.loads((kit / "kit.json").read_bytes()) if (kit / "kit.json").is_file() else {}
    expected_build = build_record({"release": info.get("release"),
        "engine_source": player_release.engine_stamp.source_hash(ROOT), "air_pin": pins.pins()["commit"]}, wanted)
    if not marker.is_file() or json.loads(marker.read_bytes()) != expected_build:
        raise ValueError("Сборка изменилась. Соберите клиент и повторите проверку онлайн.")
    verify_preview(report, expected_build, confirm_preview)
    if info.get("game") != player_kit.VERSION or info.get("engine_source") != player_release.engine_stamp.source_hash(ROOT):
        raise ValueError("The local client kit is stale. Build and test it again before publishing.")
    if info.get("server") != player_kit.default_server():
        raise ValueError("The local client kit targets a different server address. Build it again before publishing.")
    if json.loads((kit / "client" / "symbols" / (player_kit.VERSION + ".json")).read_bytes()).get("input_sha256") != wanted:
        raise ValueError("The local client kit targets a different Steam patch.")
    name = info["release"]
    print(f"Packaging tested local client and server release {name}...", flush=True)
    result = subprocess.run([sys.executable, "-u", str(ROOT / "tools" / "player_release.py"),
                             "--product", "excalibur", "--no-build", "--release", name], cwd=ROOT, env=env)
    if result.returncode:
        raise ValueError("The release build failed. Resolve the build error before publishing.")
    folder = player_release.OUT / ("excalibur-" + name)
    manifest_path = folder / "excalibur.json"
    manifest = json.loads(manifest_path.read_bytes())
    if manifest.get("swf_sha256") != wanted:
        raise ValueError("The built client does not target the analyzed Steam patch.")
    for asset in (manifest["client_package"], manifest["server_package"]):
        path = folder / asset["asset"]
        if path.name != asset["asset"] or path.stat().st_size != asset["size"] or prepare_update.digest(path) != asset["sha256"]:
            raise ValueError("Release asset validation failed.")
    for component, source in (("engine", ROOT), ("layer", layer), ("server", server)):
        require_clean(source)
        if run(["git", "rev-parse", "HEAD"], cwd=source) != current[component]:
            raise ValueError(f"The {component} branch changed during packaging. Build and publish again.")
    print("Pushing committed layer, engine and server sources...", flush=True)
    git = ["git", "-c", "credential.helper=", "-c", "credential.helper=!gh auth git-credential",
           "-c", f"credential.username={owner}"]
    run(git + ["fetch", "--no-tags", str(layer), "HEAD"], env=env)
    run(git + ["push", "--atomic", "origin", "HEAD:refs/heads/engine", "FETCH_HEAD:refs/heads/main"], env=env)
    run(git + ["push", "origin", "HEAD:refs/heads/main"], cwd=server, env=env)
    notes = folder / "notes.txt"
    notes.write_text(f"Excalibur for Brawlhalla {player_kit.VERSION}.\n\n"
                     + f"Sources: {player_release.sources_key('excalibur', manifest['server'])}\n"
                     + "Commits: " + json.dumps(current, sort_keys=True) + "\n", "utf-8")
    print("Publishing the client kit, server package and manifest...", flush=True)
    run([gh, "release", "create", "excalibur-" + name, str(folder / manifest["client_package"]["asset"]),
         str(folder / manifest["server_package"]["asset"]), str(manifest_path), "--repo", repo,
         "--target", run(["git", "rev-parse", "HEAD"]), "--title", f"Excalibur for Brawlhalla {player_kit.VERSION}",
         "--notes-file", str(notes)], env=env)
    url = f"https://github.com/{repo}/releases/tag/excalibur-{name}"
    (report / "published.json").write_text(json.dumps({"release": name, "url": url, "commits": current}, indent=2) + "\n", "utf-8")
    print("Published " + url, flush=True)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report", type=Path)
    parser.add_argument("--confirm-preview", action="store_true", help="owner confirmed gameplay in the installed preview")
    parser.add_argument("--status", action="store_true", help="print source repository status without changing anything")
    parser.add_argument("--commit-reviewed", action="store_true", help="commit reviewed source changes locally; never push")
    parser.add_argument("--build-client", action="store_true", help="build the committed client for both renderers; never publish")
    parser.add_argument("--install-preview", action="store_true", help="install the tested kit into this report's separate game copy")
    parser.add_argument("--message", default="Apply reviewed Brawlhalla game update", help="commit message for --commit-reviewed")
    args = parser.parse_args()
    try:
        if args.status:
            print(json.dumps(source_status(), indent=2), flush=True)
        elif args.install_preview:
            if args.report is None:
                raise ValueError("--report is required with --install-preview.")
            install_preview(args.report.resolve(strict=True))
        elif args.build_client:
            if args.report is None:
                raise ValueError("--report is required with --build-client.")
            build_client(args.report)
        elif args.commit_reviewed:
            if args.report is None:
                raise ValueError("--report is required with --commit-reviewed.")
            commit_reviewed(args.report, args.message)
        else:
            if args.report is None:
                raise ValueError("--report is required for publishing.")
            publish(args.report.resolve(strict=True), confirm_preview=args.confirm_preview)
    except (OSError, ValueError, KeyError, player_kit.KitError) as error:
        print(f"Release preparation stopped: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
