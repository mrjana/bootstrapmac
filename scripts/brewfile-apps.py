"""Print ordered cask-token / app-path pairs for the active Chezmoi Brewfiles."""
from __future__ import annotations

import json
import plistlib
import re
import subprocess
import sys
from pathlib import Path

ROOTS = (Path.home() / "Applications", Path("/Applications"))


def run(*args: str) -> str:
    return subprocess.check_output(args, text=True).strip()


def bundle_id(app: Path) -> str:
    try:
        with (app / "Contents/Info.plist").open("rb") as info:
            return plistlib.load(info).get("CFBundleIdentifier", "")
    except (OSError, plistlib.InvalidFileException):
        return ""


def package_apps(artifacts: list[dict]) -> list[Path]:
    """Resolve GUI apps in pkg casks without running installer scripts."""
    ids = set()
    receipts = set()
    for artifact in artifacts:
        for action in artifact.get("uninstall", []):
            for key, values in (("quit", ids), ("pkgutil", receipts)):
                value = action.get(key, [])
                values.update([value] if isinstance(value, str) else value)

    # Some installers stage files in a temporary directory. Only consider
    # top-level app bundles actually installed in an Applications folder.
    names = set()
    if receipts:
        for receipt in run("pkgutil", "--pkgs").splitlines():
            if any(re.fullmatch(pattern, receipt) for pattern in receipts):
                for entry in run("pkgutil", "--files", receipt).splitlines():
                    if entry.endswith(".app") and ".app/" not in entry:
                        names.add(Path(entry).name)
    found = {}
    for root in ROOTS:
        for app in sorted(root.glob("*.app")):
            identifier = bundle_id(app)
            if identifier and (identifier in ids or app.name in names):
                found.setdefault(identifier, app)
    return list(found.values())


def cask_apps(cask: dict) -> list[Path]:
    artifacts = cask["artifacts"]
    result = []
    for artifact in artifacts:
        if not artifact.get("app"):
            continue
        source = Path(artifact["app"][0])
        target = Path(artifact.get("target") or source.name).expanduser()
        if not target.is_absolute():
            target = ROOTS[1] / target
        # Prefer an existing per-user installation of the same app.
        local = ROOTS[0] / target.name
        local_id = bundle_id(local)
        if local_id and (not target.exists() or local_id == bundle_id(target)):
            target = local
        result.append(target)

    if any("pkg" in artifact for artifact in artifacts):
        result.extend(package_apps(artifacts))
    return result


def discover() -> dict[Path, str]:
    source = Path(run("chezmoi", "source-path"))
    profile = run("chezmoi", "execute-template", '{{ includeTemplate "machine-profile" . }}')
    files = [source / "Brewfile"]
    if profile == "personal":
        files.append(source / "Brewfile.personal")

    def entries(kind: str) -> list[str]:
        names = []
        for file in files:
            names.extend(run("brew", "bundle", "list", kind, f"--file={file}").splitlines())
        return list(dict.fromkeys(names))

    result = {}
    tokens = entries("--cask")
    if tokens:
        data = json.loads(run("brew", "info", "--json=v2", "--cask", *tokens))
        casks = {item["token"]: item for item in data["casks"]}
        for token in tokens:
            apps = cask_apps(casks[token.split("/")[-1]])
            if not apps:
                print(f"No desktop bundle found for {token}", file=sys.stderr)
            for app in apps:
                result.setdefault(app, token)

    names = entries("--mas")
    if names:
        store = {}
        for line in run("mas", "list", "--json").splitlines():
            item = json.loads(line)
            if item.get("path"):
                # AppKit uses /Applications rather than the APFS data volume prefix.
                app = Path(item["path"])
                if app.is_relative_to("/System/Volumes/Data"):
                    app = Path("/") / app.relative_to("/System/Volumes/Data")
                for alias in [item["name"], *item.get("alternateNames", [])]:
                    store.setdefault(alias.removesuffix(".app"), app)
        for name in names:
            if name not in store:
                raise ValueError(f"Missing App Store entry: {name}")
            result.setdefault(store[name], "-")
    return result


if __name__ == "__main__":
    try:
        for path, token in discover().items():
            if path.suffix != ".app" or not path.is_absolute() or any(
                char in str(path) + token for char in "\t\r\n"
            ):
                raise ValueError(f"Invalid launch entry: {path!r}")
            print(f"{token}\t{path}")
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        sys.exit(f"App discovery failed: {error}")
