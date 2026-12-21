"""Run discovery against synthetic Homebrew and App Store data."""
import json
import os
import plistlib
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "first-launch.zsh"


class DiscoveryTest(unittest.TestCase):
    def test_brewfile_apps(self):
        with tempfile.TemporaryDirectory() as directory:
            home = Path(directory)
            apps = home / "Applications"
            for name in ("New App", "Extra", "Package UI", "Receipt App", "Renamed Store", "Unrelated"):
                contents = apps / f"{name}.app/Contents"
                contents.mkdir(parents=True)
                (contents / "Info.plist").write_bytes(
                    plistlib.dumps({"CFBundleIdentifier": "test." + name.replace(" ", "")})
                )
            (home / "Brewfile").touch()
            (home / "Brewfile.personal").touch()
            (home / "casks").write_text(json.dumps({"casks": [
                {"token": "new", "artifacts": [
                    {"app": ["New App.app"]}, {"app": ["Extra.app"]}, {"app": ["Extra.app"]}]},
                {"token": "suite", "artifacts": [
                    {"pkg": ["Installer.pkg"]}, {"uninstall": [{"quit": ["test.PackageUI"], "pkgutil": "test.suite.*"}]}]},
                {"token": "cli", "artifacts": [{"binary": ["tool"]}]},
                {"token": "personal", "artifacts": [{"app": ["Unrelated.app"]}]},
            ]}))
            (home / "store").write_text(json.dumps({
                "name": "Store", "path": "/System/Volumes/Data" + str(apps / "Renamed Store.app")
            }))
            for name, body in {
                "chezmoi": 'case "$1" in source-path) echo "$HOME";; *) echo "$PROFILE";; esac',
                "pkgutil": """
case "$1" in
  --pkgs) echo test.suite.installer ;;
  --files) printf 'Receipt App.app\\nReceipt App.app/Contents/Unrelated.app\\n' ;;
  *) exit 1 ;;
esac""",
                "mas": 'cat "$HOME/store"',
                "brew": """
case "$*" in
  *--cask*Brewfile.personal) echo personal ;;
  *--mas*Brewfile.personal) ;;
  *--cask*Brewfile) printf 'new\\nsuite\\ncli\\n' ;;
  *--mas*Brewfile) echo Store ;;
  info*) cat "$HOME/casks" ;;
  *) exit 1 ;;
esac""",
            }.items():
                binary = home / name
                binary.write_text("#!/bin/sh\n" + body)
                binary.chmod(0o755)
            for profile in ("amd", "personal"):
                env = dict(os.environ, PATH=f"{home}:/usr/bin:/bin", HOME=directory, PROFILE=profile)
                result = subprocess.check_output(["zsh", "-f", SCRIPT, "--list"], env=env, text=True)
                expected = ["New App", "Extra", "Package UI", "Receipt App"]
                if profile == "personal":
                    expected.append("Unrelated")
                expected.append("Renamed Store")
                self.assertEqual(result.splitlines(), [str(apps / f"{name}.app") for name in expected])


            # Fail before opening anything if a declared Store app is missing.
            (home / "store").write_text("")
            missing = subprocess.run(
                ["zsh", "-f", SCRIPT, "--list"], env=env, capture_output=True, text=True
            )
            self.assertNotEqual(missing.returncode, 0)
            self.assertIn("Missing App Store entry", missing.stderr)
            self.assertEqual(missing.stdout, "")


if __name__ == "__main__":
    unittest.main()
