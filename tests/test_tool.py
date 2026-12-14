"""Exercise installer dispatch without running package managers or downloads."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
FISH = shutil.which("fish")


@unittest.skipUnless(FISH, "Fish is required")
class ToolTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name)
        self.bin = self.home / "commands"
        self.bin.mkdir()
        self.log = self.home / "calls.jsonl"
        self.spec = {}
        self.env = dict(
            os.environ,
            HOME=str(self.home),
            PATH=str(self.bin),
            XDG_CONFIG_HOME=str(self.home / ".config"),
            XDG_DATA_HOME=str(self.home / ".local/share"),
            TOOL_TEST_LOG=str(self.log),
        )

    def mock(self, name, stdout="", status=0, **options):
        self.spec[name] = dict(stdout=stdout, status=status, **options)
        path = self.bin / name
        path.write_text(
            f"#!{sys.executable}\n"
            "import json, os, pathlib, sys\n"
            "name = pathlib.Path(sys.argv[0]).name\n"
            "with open(os.environ['TOOL_TEST_LOG'], 'a') as log:\n"
            "    log.write(json.dumps([name, *sys.argv[1:]]) + '\\n')\n"
            "spec = json.loads(os.environ['TOOL_TEST_SPEC'])[name]\n"
            "spec = spec.get('responses', {}).get(' '.join(sys.argv[1:]), spec)\n"
            "if 'create_command' in spec:\n"
            "    path = pathlib.Path(os.environ['HOME']) / spec['create_command']\n"
            "    path.parent.mkdir(parents=True, exist_ok=True)\n"
            "    path.write_text('#!/bin/sh\\nexit 0\\n')\n"
            "    path.chmod(0o755)\n"
            "print(spec.get('stdout', ''), end='')\n"
            "sys.exit(spec.get('status', 0))\n"
        )
        path.chmod(0o755)

    def run_tool(self, target="os_packages", script=None):
        self.env["TOOL_TEST_SPEC"] = json.dumps(self.spec)
        if script is None:
            args = [FISH, "--no-config", str(ROOT / "bin/tool"), target]
        else:
            args = [
                FISH, "--no-config", "-c",
                'source "$argv[1]" true; ' + script, str(ROOT / "bin/tool"),
            ]
        return subprocess.run(args, env=self.env, capture_output=True, text=True, timeout=15)

    def calls(self):
        if not self.log.exists():
            return []
        return [json.loads(line) for line in self.log.read_text().splitlines()]

    def linux(self, uid="1000"):
        self.mock("uname", "Linux\n")
        self.mock("id", uid + "\n")
        self.mock("dnf")

    def macos(self):
        self.mock("uname", "Darwin\n")
        self.mock("id", "1000\n")
        self.mock("xcode-select", "/Library/Developer/CommandLineTools\n")
        self.mock("brew")

    def test_fedora_uses_sudo_and_preserves_original_packages(self):
        self.linux()
        self.mock("sudo")
        result = self.run_tool()
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.calls()
        install = next(call for call in calls if call[0] == "sudo")
        self.assertEqual(install[:4], ["sudo", "dnf", "install", "-y"])
        original = """acpi alacritty autojump autojump-zsh blueman calc chromium
            clang cmake dunst fd-find ffmpeg-free fish fzf git grim ImageMagick-devel
            kitty light luarocks lxpolkit mpv network-manager-applet openssl
            openssl-devel pavucontrol python3 slurp sway swaybg swayidle tldr
            waybar wdisplays wf-recorder wofi wl-clipboard zsh""".split()
        self.assertTrue(set(original).issubset(install[4:]))
        for package in ("gawk", "golang", "gcc", "gcc-c++", "make", "curl", "jq", "tmux"):
            self.assertIn(package, install)
        self.assertFalse(any(call[0] == "brew" for call in calls))

    def test_root_os_packages_does_not_require_sudo(self):
        self.linux(uid="0")
        result = self.run_tool()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(any(call[:3] == ["dnf", "install", "-y"] for call in self.calls()))

    def test_macos_uses_formulae_and_casks_not_linux_packages(self):
        self.macos()
        result = self.run_tool()
        self.assertEqual(result.returncode, 0, result.stderr)
        installs = [call for call in self.calls() if call[0] == "brew"]
        self.assertEqual(len(installs), 2)
        self.assertIn("cmake", installs[0])
        self.assertIn("gawk", installs[0])
        self.assertIn("go", installs[0])
        self.assertIn("imagemagick", installs[0])
        self.assertFalse(set(("sway", "wl-clipboard", "ImageMagick-devel")) & set(installs[0]))
        self.assertEqual(installs[1], ["brew", "install", "--cask", "kitty"])
        self.assertFalse(any(set(("alacritty", "chromium")) & set(call) for call in installs))
        self.assertFalse(any(call[0] in ("sudo", "dnf") for call in self.calls()))

    def test_missing_apple_tools_stops_before_brew_install(self):
        self.macos()
        self.mock("xcode-select", status=1)
        result = self.run_tool()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("xcode-select --install", result.stderr)
        self.assertFalse(any(call[0] == "brew" for call in self.calls()))

    def test_missing_brew_fails_clearly(self):
        self.mock("uname", "Darwin\n")
        result = self.run_tool()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Command 'brew' is not found", result.stdout)

    def test_unsupported_os_fails(self):
        self.mock("uname", "FreeBSD\n")
        result = self.run_tool()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("only supported", result.stderr)

    def test_all_stops_when_os_packages_fail(self):
        self.macos()
        self.mock("brew", status=1)
        self.mock("rustup")
        result = self.run_tool("all")
        self.assertNotEqual(result.returncode, 0)
        installs = [call for call in self.calls() if call[0] == "brew"]
        self.assertEqual(len(installs), 1)
        self.assertFalse(any(call[0] == "rustup" for call in self.calls()))

    def test_all_refuses_root(self):
        self.mock("id", "0\n")
        result = self.run_tool("all")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("normal user", result.stderr)

    def test_fresh_rust_install_adds_cargo_to_path(self):
        self.mock("curl")
        self.mock("sh", create_command=".cargo/bin/cargo")
        result = self.run_tool(script='rust; and command -s cargo')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(str(self.home / ".cargo/bin/cargo"), result.stdout)
        self.assertIn(["sh", "-s", "--", "-y"], self.calls())

    def test_existing_rust_update_succeeds_when_path_is_unchanged(self):
        (self.home / ".cargo/bin").mkdir(parents=True)
        self.mock("rustup")
        result = self.run_tool("rust")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(["rustup", "update"], self.calls())

    def test_failed_rust_update_is_not_hidden_by_path_setup(self):
        (self.home / ".cargo/bin").mkdir(parents=True)
        self.mock("rustup", status=1)
        result = self.run_tool("rust")
        self.assertNotEqual(result.returncode, 0)

    def test_repeated_rust_updates_succeed_in_one_shell(self):
        (self.home / ".cargo/bin").mkdir(parents=True)
        self.mock("rustup")
        result = self.run_tool(script="rust; and rust")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.calls().count(["rustup", "update"]), 2)

    def test_failed_rust_install_is_not_hidden_by_path_setup(self):
        self.mock("curl")
        self.mock("sh", status=1)
        result = self.run_tool("rust")
        self.assertNotEqual(result.returncode, 0)

    def test_fresh_uv_install_adds_local_bin_to_path(self):
        self.mock("curl")
        self.mock("sh", create_command=".local/bin/uv")
        result = self.run_tool(script='uv; and command -s uv')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(str(self.home / ".local/bin/uv"), result.stdout)

    def test_existing_uv_install_succeeds_when_path_is_unchanged(self):
        (self.home / ".local/bin").mkdir(parents=True)
        self.mock("curl")
        self.mock("sh")
        result = self.run_tool("uv")
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_repeated_uv_installs_succeed_in_one_shell(self):
        self.mock("curl")
        self.mock("sh", create_command=".local/bin/uv")
        result = self.run_tool(script="uv; and uv")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.calls().count(["sh"]), 2)

    def test_failed_uv_install_is_not_hidden_by_path_setup(self):
        (self.home / ".local/bin").mkdir(parents=True)
        self.mock("curl")
        self.mock("sh", status=1)
        result = self.run_tool("uv")
        self.assertNotEqual(result.returncode, 0)

    def test_javascript_loads_mise_environment_without_fish_config(self):
        self.mock("mise", responses={
            "env --shell fish": {"stdout": "set -gx TOOL_TEST_MISE_READY yes\n"},
        })
        self.mock("deno")
        self.mock("bun")
        result = self.run_tool(script='javascript; and test "$TOOL_TEST_MISE_READY" = yes')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(["mise", "env", "--shell", "fish"], self.calls())


if __name__ == "__main__":
    unittest.main()
