# excalibur (engine)
a brawlhalla modded client

The new engine Excalibur runs on. Brawlhalla is an Adobe AIR game; this branch converts the game's code, from the
player's own install on their PC, into Haxe and runs it on HashLink + Heaps instead of AIR, with Excalibur's layer from
the `main` branch built in. This repo has no game code, art or files: the conversion happens on each player's PC.

Players get all of this through [the Excalibur app](https://github.com/intox1cute/excalibur-app), which downloads the player
kit made here and runs it.

## What's here

| Path | Contents |
| --- | --- |
| `port/runtime/` | the AS3 and Flash runtime the converted game runs on |
| `port/engine-heaps/` | the engine on Heaps: display list, rendering, text and the rest of what AIR provided |
| `port/native/` | C for the engine's native side, so the install's own extensions (sound, Steam) can run |
| `port/tools/steam-launcher/` | the `Brawlhalla.exe` stub Steam's Play starts, which runs Excalibur or Official from `<game>\excalibur-engine`, or from another folder (`tools/port_steam_install.py move`), in which case only the launcher stays in the game folder and carries the engine folder's path |
| `tools/as3_to_haxe.py` | the converter |
| `tools/excalibur_build.py`, `tools/excalibur_export.py` | build Excalibur on the new engine, and export it as a standalone folder |
| `tools/player_kit.py`, `tools/player_engine.py` | build the player kit, and the driver the app runs from it |
| `tools/player_release.py` | make a Excalibur or Official release |
| `tools/setup_*.py` | install the pinned toolchain (Haxe, HashLink, RABCDAsm, OpenFL, the AS3 compiler) |
| `tools/pins.py` | where `main` and excalibur-server are (next to this folder) and which of their commits a release uses (`python tools/pins.py`) |

## Building

You need Python 3.11+, the toolchain (`python tools/setup_haxe.py` and the other `setup_*.py`), Java with FFDec, and
your own Brawlhalla install's files in `versions/<version>/` (git-ignored). Check out `main` next to this folder as
`excalibur`. Then:

```bat
python tools/excalibur_build.py --no-smoke
python tools/player_kit.py build
python tools/player_release.py --product excalibur
```

`player_release.py` prints the `gh release create` command; with `--publish` it creates the release itself.

## Releases

### Preparing a new Steam patch

In the launcher, open **Server > Game updates (developer)**. The engine source repository is
detected automatically when it is next to the app; a folder picker appears only if detection
fails. **Prepare local update** compares the selected supported Excalibur install with Steam,
extracts Game/Init tables and prepares the client target using the local Steam BuildID.
**Prepare Steam client** retries client preparation from the existing report.
**Open report** displays the report in the launcher and can
open its folder. An identical table set is not applied twice, even after another analysis.
Review same-name seasonal table variants and network diffs before publishing.

The import generates new symbol and packet maps, carries existing names and verified recovery edits
across the patch and selects the Steam target. Review unresolved symbols and changed server packet
layouts before committing. **Apply game tables locally** updates the local hosted server data.
**Build client locally** compiles both renderers and checks that the main menu loads in each.
**Test online** installs that kit into a separate copy for this update and launches the
game through the owner's existing Discord session. Use it to check a match before publishing.
**Publish to GitHub** checks the analyzed SWF and archives against the build inputs,
checks the local build, pushes committed main/engine/server sources and publishes both ZIPs
and excalibur.json to your configured GitHub repository. Players then receive Update.
It refuses a build that still targets the old patch and rejects identical published sources.
Changes to server packet layouts still require review and a multiplayer test.
The build still needs the toolchain and local conversion outputs described above.
Local snapshots and protocol diffs contain game code and stay outside published sources.

Releases are built on your own PC, because they need your Brawlhalla install and the data the converter made from it,
which never leave it. Both branches have a GitHub Actions workflow (`.github/workflows/release.yml`) that runs on a self-hosted runner there:
every push that changes the source, or a manual run from the Actions tab, builds the release with
`tools/player_release.py --publish` in the engine folder and creates the GitHub release. Players' apps then offer the
update.

One-time setup, in this repo's Settings:

1. **Actions > Runners > New self-hosted runner** (Windows x64): follow its commands in a new folder (for example
   `C:\actions-runner\excalibur`), answer the labels question with `excalibur`, and let it run as a service. Python, Git,
   the GitHub CLI and the build toolchain must be on that service's PATH.
2. **Actions > General > Fork pull request workflows**: require approval for all outside collaborators. A public repo's
   pull requests can carry their own workflows, and this runner is your PC, so never approve one you haven't read.
3. **Secrets and variables > Actions > Variables**: set `EXCALIBUR_ENGINE_DIR` to the engine checkout on the runner and optionally
   set `EXCALIBUR_SERVER` (`host:port`), the server releases play on (default `127.0.0.1:7910`).

The workflow builds from your folders as they are, so push from the same folders you build in.

## License

MIT, see [LICENSE](LICENSE).
