import hashlib
import io
import json
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


ENGINE = Path(__file__).resolve().parents[1]


class RunnerCase(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(dir=ENGINE)
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.runner = self.root / "engine" / "runner"
        self.runner.parent.mkdir()
        shutil.copy2(ENGINE / "runner", self.runner)
        self.env = os.environ.copy()
        self.env["PATH"] = str(self.root)
        self.env["HOME"] = str(self.root)
        self.env.pop("WINE_LAUNCHER_DEPS_CACHE", None)
        self.env.pop("WINEESYNC", None)
        self.exe = self.root / "Oyunum $(test) 1.EXE"
        self.exe.touch()

    def fake_wine(self, binary="wine"):
        wine = self.root / binary
        wine.write_text("""#!/bin/sh
printf '%s\\n' "$0" "$@" "$WINEPREFIX" "$WINEDLLOVERRIDES" "$MTL_HUD_ENABLED" "$WINEESYNC"
echo diagnostic >&2
exit "${FAKE_RESULT:-0}"
""")
        wine.chmod(0o755)
        return str(wine)

    def invoke(self, *args, ok=True):
        result = subprocess.run(
            [sys.executable, self.runner, *args], cwd=self.root, env=self.env,
            capture_output=True, text=True, timeout=10,
        )
        self.assertEqual(result.stderr, "")
        data = json.loads(result.stdout)
        self.assertIs(data["ok"], ok, data)
        self.assertEqual(result.returncode == 0, ok, data)
        if not ok:
            if data["error"] == "missing_local_source":
                self.assertEqual(set(data), {"ok", "error", "missing"})
                self.assertIsInstance(data["missing"], list)
                self.assertTrue(data["missing"])
                self.assertTrue(all(Path(path).is_absolute() for path in data["missing"]))
            else:
                self.assertEqual(set(data), {"ok", "error"})
            self.assertIsInstance(data["error"], str)
            self.assertTrue(data["error"])
        return data

    def create(self, name="Oyun", renderer="dxmt", **kwargs):
        return self.invoke("create", "--name", name, "--renderer", renderer, **kwargs)


class RunnerTests(RunnerCase):
    def test_create_and_list(self):
        self.assertEqual(self.invoke("list", "--json"), {"ok": True, "bottles": []})
        bottles = []
        for name, renderer in [("A", "dxvk"), ("B", "dxmt"), ("Çağ 3", "d3dmetal")]:
            bottle = self.create(name, renderer)["bottle"]
            path = Path(bottle["path"])
            self.assertTrue(path.is_absolute() and path.is_dir())
            self.assertEqual(bottle, {"name": name, "renderer": renderer, "path": str(path)})
            bottles.append(bottle)
        self.create("A", "dxmt", ok=False)
        self.assertEqual(self.invoke("list", "--json")["bottles"], bottles)
        self.assertEqual(len({item["path"] for item in bottles}), 3)

    def test_invalid_inputs(self):
        for name in ("", " ", ".", "..", "../bad", "/bad", "a/b", "a\\b", "a\nb"):
            self.create(name, ok=False)
        self.create(renderer="unknown", ok=False)
        self.invoke("create", ok=False)
        self.invoke("list", "--js", ok=False)
        self.invoke("unknown", ok=False)
        self.invoke(ok=False)
        self.assertFalse((self.runner.parent / "bottles").exists())

    def test_bad_metadata(self):
        path = Path(self.create()["bottle"]["path"])
        (path / ".renderer").write_text("invalid")
        self.invoke("list", "--json", ok=False)

    def test_dry_run_without_wine_or_exe(self):
        self.exe.unlink()
        self.env.update(WINEPREFIX="old", WINEDLLOVERRIDES="old", MTL_HUD_ENABLED="1")
        for renderer, dlls in [
            ("d3dmetal", "dxgi,d3d11,d3d12,d3d12core=n,b"),
            ("dxmt", "dxgi,d3d11,d3d10core=n,b"),
            ("dxvk", "dxgi,d3d11,d3d10core,d3d9,d3d8=n,b"),
        ]:
            bottle = self.create(renderer, renderer)["bottle"]
            plan = self.invoke("run", "--bottle", renderer, "--exe", self.exe.name, "--dry-run")
            self.assertEqual(plan["command"], ["wine", str(self.exe)])
            self.assertEqual(plan["env"], {
                "WINEPREFIX": bottle["path"], "WINEDLLOVERRIDES": dlls,
                "MTL_HUD_ENABLED": "0", "WINEESYNC": "1",
            })
        self.assertFalse((self.root / "logs").exists())

    def test_run_matches_preview(self):
        self.create()
        wine = self.fake_wine("wine64")
        self.env["WINEESYNC"] = "0"
        args = ["run", "--bottle", "Oyun", "--exe", self.exe, "--hud"]
        plan = self.invoke(*args, "--dry-run")
        self.assertEqual(plan["command"], [wine, str(self.exe)])
        self.assertEqual(plan["env"]["MTL_HUD_ENABLED"], "1")
        self.assertEqual(plan["env"]["WINEESYNC"], "0")
        self.assertFalse((self.root / "logs").exists())
        result = self.invoke(*args)
        log = self.root / "logs" / "Oyun.log"
        self.assertEqual(result, {"ok": True, "log": str(log), "exit_code": 0})
        self.assertEqual(log.read_text().splitlines(), [
            *plan["command"], *plan["env"].values(), "diagnostic",
        ])
        self.env["FAKE_RESULT"] = "42"
        self.assertIn("42", self.invoke(*args, ok=False)["error"])
        self.assertEqual(log.read_text().count("diagnostic"), 2)

    def test_run_errors(self):
        args = ["run", "--bottle", "Oyun", "--exe"]
        self.invoke(*args, self.exe, "--dry-run", ok=False)
        self.create()
        self.invoke(*args, self.exe, ok=False)
        self.fake_wine()
        self.invoke(*args, "missing.exe", ok=False)
        self.invoke(*args, "bad.txt", "--dry-run", ok=False)
        self.assertFalse((self.root / "logs").exists())

    def test_log_tail(self):
        args = ["logs", "--bottle", "Oyun"]
        self.invoke(*args, ok=False)
        self.create()
        self.assertEqual(self.invoke(*args), {"ok": True, "logs": ""})
        self.fake_wine()
        self.invoke("run", "--bottle", "Oyun", "--exe", self.exe)
        path = self.root / "logs" / "Oyun.log"
        self.assertEqual(self.invoke(*args)["logs"], path.read_text())
        path.write_bytes(b"old" + b"x" * 70000 + b"\xffend\n")
        tail = self.invoke(*args)["logs"]
        self.assertNotIn("old", tail)
        self.assertEqual(len(tail), 65536)
        self.assertTrue(tail.endswith("\ufffdend\n"))

    def test_symlinks(self):
        path = Path(self.create()["bottle"]["path"])
        (path.parent / "alias").symlink_to(path)
        self.invoke("logs", "--bottle", "alias", ok=False)
        self.fake_wine()
        logs = self.root / "logs"
        logs.mkdir()
        (logs / "Oyun.log").symlink_to(self.exe)
        self.invoke("logs", "--bottle", "Oyun", ok=False)
        self.invoke("run", "--bottle", "Oyun", "--exe", self.exe, ok=False)
        self.assertEqual(self.exe.read_bytes(), b"")


def write_pe(path, dll=True, machine=0x8664, builtin=False):
    # Minimal DOS and COFF headers for the file probes, never executed.
    header = bytearray(152)
    header[:2] = b"MZ"
    header[60] = 128
    if builtin:
        header[64:80] = b"Wine builtin DLL"
    header[128:132] = b"PE\0\0"
    header[132:134] = machine.to_bytes(2, "little")
    if dll:
        header[151] = 0x20
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(header)


class DependencyTests(RunnerCase):
    def setUp(self):
        super().setUp()
        self.prefix = Path(self.create()["bottle"]["path"])
        self.system = self.prefix / "drive_c/windows/system32"
        self.sources = self.root / "Library/Application Support/WineLauncher/cache/deps"

    def test_profiles(self):
        recommend = runpy.run_path(str(self.runner))["recommend"]
        for silicon in (True, False):
            with patch.dict(recommend.__globals__, apple_silicon=lambda: silicon):
                for renderer in ("dxmt", "d3dmetal", "dxvk"):
                    bottle = {"renderer": renderer}
                    result = recommend(bottle, None)
                    expected = ["vcredist", renderer]
                    if silicon and renderer != "dxvk":
                        expected.append("d3dcompiler")
                    self.assertEqual(result["recommended"], expected)
                    self.assertEqual(result["apple_silicon"], silicon)
                    self.assertEqual(recommend(bottle, "gtav")["recommended"],
                                     ["vcredist", renderer, "d3dcompiler"])

    def test_missing_sources_and_preview(self):
        for renderer in ("dxmt", "d3dmetal", "dxvk"):
            bottle = self.create(renderer, renderer)["bottle"]
            args = [renderer, "--game", "gtav"]
            profile = self.invoke("deps-recommend", *args)
            check = self.invoke("deps-check", "--bottle", *args)
            preview = self.invoke("deps-install", *args, "--preset", "recommended", "--dry-run")
            self.assertEqual(preview, {**check, "dry_run": True})
            packages = [item["dependency"] for item in preview["downloads"]]
            self.assertIn(renderer, packages)
            self.assertIn("vcredist", packages)
            self.assertIn("d3dcompiler", packages)
            self.assertEqual("wine" in packages, renderer != "d3dmetal")
            self.assertTrue(all(item["url"].startswith("https://") and len(item["sha256"]) == 64
                                for item in preview["downloads"]))
            self.assertEqual(check["profile"], profile["profile"])
            self.assertEqual(profile["cache_dir"], str(self.sources))
            self.assertEqual(check["cache_dir"], str(self.sources))
            self.assertEqual(check["missing"], profile["recommended"])
            if renderer == "dxvk":
                self.assertIn("drive_c/windows/system32/d3d9.dll", check["missing_files"][renderer])
            else:
                self.assertEqual(check["runtime"], renderer)
                self.assertFalse(any("dxgi.dll" in path for path in check["missing_sources"]))
            self.assertIsNone(check["wine"])
            self.assertIn("wine", check["missing_host"])
            self.assertIn("gstreamer", [item["name"] for item in check["host_dependencies"]])
            self.assertEqual([p.name for p in Path(bottle["path"]).iterdir()], [".renderer"])
        self.assertFalse((self.root / "logs").exists())
        self.assertFalse(self.sources.exists())

    def test_cache_override_is_exclusive(self):
        filename = "vcredist/vc_redist.x64.exe"
        write_pe(self.sources / filename, dll=False)
        write_pe(self.runner.parent / "deps/vc_redist.x64.exe", dll=False)
        self.env["WINE_LAUNCHER_DEPS_CACHE"] = "~/Özel Cache"
        cache = self.root / "Özel Cache"
        args = ["deps-install", "Oyun", "--offline", "--only", "vcredist"]
        self.assertEqual(self.invoke("deps-check", "Oyun")["cache_dir"], str(cache))
        self.assertEqual(self.invoke("deps-recommend", "Oyun")["cache_dir"], str(cache))
        error = {"ok": False, "error": "missing_local_source", "missing": [str(cache / filename)]}
        self.assertEqual(self.invoke(*args, "--dry-run", ok=False), error)
        self.assertEqual(self.invoke(*args, ok=False), error)
        self.assertFalse(cache.exists())
        write_pe(cache / filename, dll=False)
        preview = self.invoke(*args, "--dry-run")
        self.assertEqual(preview["cache_dir"], str(cache))
        self.assertEqual(preview["plan"][-1]["command"][1], str(cache / filename))

    def test_relative_cache_and_only_missing_files(self):
        self.env["WINE_LAUNCHER_DEPS_CACHE"] = "cache"
        cache = self.root / "cache"
        write_pe(self.system / "dxgi.dll")
        write_pe(cache / "dxmt/d3d11.dll")
        write_pe(cache / "dxvk/d3d10core.dll")
        error = self.invoke("deps-install", "Oyun", "--offline", "--only", "dxmt", ok=False)
        self.assertEqual(error["missing"], [str(cache / "dxmt/d3d10core.dll"),
                                            str(cache / "dxmt/winemetal.dll")])
        self.assertFalse((self.system / "d3d11.dll").exists())

    def test_invalid_selection(self):
        for args in [
            [], ["missing"], ["../Oyun"], ["Oyun", "--game", "unknown"],
            ["Oyun", "--only", "dxvk"], ["Oyun", "--only", "../dotnet"],
            ["Oyun", "--only", "vcredist", "--preset", "recommended"],
            ["Oyun", "--only", "vcredist,"], ["Oyun", "--bottle", "Oyun"],
        ]:
            self.invoke("deps-install", *args, ok=False)
        self.assertFalse((self.root / "logs").exists())

    def test_preflight_prevents_partial_install(self):
        self.fake_wine()
        write_pe(self.sources / "vcredist/vc_redist.x64.exe", dll=False, machine=0x14C)
        write_pe(self.sources / "dxmt/dxgi.dll", machine=0x14C)
        args = ["deps-install", "Oyun", "--offline", "--only", "vcredist,dxmt", "--only", "dxmt"]
        preview = self.invoke(*args, "--dry-run", ok=False)
        self.assertEqual(self.invoke(*args, ok=False), preview)
        dlls = ("dxgi.dll", "d3d11.dll", "d3d10core.dll", "winemetal.dll")
        self.assertEqual(preview["missing"], [str(self.sources / "dxmt" / name) for name in dlls])
        log = self.invoke("logs", "--bottle", "Oyun")["logs"]
        self.assertEqual(json.loads(log), {"action": "deps-install", **preview})
        self.assertFalse(self.system.exists())

    def test_wine_required_for_fresh_prefix(self):
        write_pe(self.sources / "d3dcompiler/d3dcompiler_47.dll")
        args = ["deps-install", "Oyun", "--only", "d3dcompiler"]
        preview = self.invoke(*args, "--dry-run")
        self.assertEqual(preview["missing_sources"], [])
        self.assertIn("wine", preview["missing_host"])
        self.assertEqual(preview["downloads"][0]["dependency"], "wine")
        self.assertIn("wine64", self.invoke(*args, "--offline", ok=False)["error"])
        self.assertFalse(self.system.exists())

    def test_only_missing_dlls_are_replaced(self):
        self.fake_wine()
        (self.prefix / "system.reg").touch()
        write_pe(self.system / "dxgi.dll")
        dxgi = (self.system / "dxgi.dll").stat()
        write_pe(self.system / "d3d11.dll", builtin=True)
        shared = self.root / "shared.dll"
        os.link(self.system / "d3d11.dll", shared)
        for name in ("d3d11.dll", "winemetal.dll", "d3d10core.dll"):
            write_pe(self.sources / "dxmt" / name)
        args = ["deps-install", "Oyun", "--only", "dxmt"]
        plan = self.invoke(*args, "--dry-run")
        self.assertEqual(len(plan["plan"]), 3)
        self.assertEqual(plan["missing_sources"], [])
        self.assertEqual(self.invoke(*args)["installed"], ["dxmt"])
        self.assertEqual((self.system / "dxgi.dll").stat().st_ino, dxgi.st_ino)
        self.assertIn(b"Wine builtin DLL", shared.read_bytes())
        self.assertNotIn(b"Wine builtin DLL", (self.system / "d3d11.dll").read_bytes())
        self.assertEqual(self.invoke(*args)["installed"], [])
        self.assertNotIn("dxmt", self.invoke("deps-check", "Oyun")["missing"])

    def test_install_rechecks_runtime_and_logs_failures(self):
        wine = self.fake_wine("wine64")
        (self.prefix / "system.reg").touch()
        write_pe(self.sources / "dotnet/ndp48-x86-x64-allos-enu.exe", dll=False)
        args = ["deps-install", "Oyun", "--only", "dotnet"]
        self.assertEqual(self.invoke(*args, "--dry-run")["plan"][0]["command"][0], wine)
        self.assertIn("doğrulanamadı", self.invoke(*args, ok=False)["error"])
        self.env["FAKE_RESULT"] = "42"
        self.assertIn("42", self.invoke(*args, ok=False)["error"])
        log = self.invoke("logs", "--bottle", "Oyun")["logs"]
        self.assertEqual(log.count("diagnostic"), 2)
        self.assertIn("42", log)

    def test_full_install_and_bottle_isolation(self):
        other = Path(self.create("Diğer")["bottle"]["path"])
        self.env["WINEPREFIX"] = str(other)
        self.sources = self.root / "Custom Cache"
        self.env["WINE_LAUNCHER_DEPS_CACHE"] = str(self.sources)
        write_pe(self.sources / "vcredist/vc_redist.x64.exe", dll=False)
        for name in ("dxgi", "d3d11", "winemetal", "d3d10core"):
            write_pe(self.sources / "dxmt" / (name + ".dll"))
        write_pe(self.sources / "d3dcompiler/d3dcompiler_47.dll")
        wine = self.root / "wine"
        wine.write_text("""#!/bin/sh
set -e
echo "$WINEPREFIX $*" >&2
case "$1" in
    wineboot) echo init > "$WINEPREFIX/system.reg" ;;
    */vc_redist.x64.exe)
        test -f "$WINEPREFIX/system.reg"
        dir="$WINEPREFIX/drive_c/windows/system32"
        /bin/mkdir -p "$dir"
        /bin/cp "$FIXTURE" "$dir/vcruntime140.dll"
        /bin/cp "$FIXTURE" "$dir/msvcp140.dll" ;;
    *) exit 1 ;;
esac
""")
        wine.chmod(0o755)
        self.env["FIXTURE"] = str(self.sources / "dxmt/dxgi.dll")
        args = ["--bottle", "Oyun", "--game", "gtav"]
        preview = self.invoke("deps-install", *args, "--dry-run")
        self.assertEqual(preview, {**self.invoke("deps-check", *args), "dry_run": True})
        self.assertEqual(preview["missing_sources"], [])
        self.assertFalse((self.root / "logs").exists())
        self.assertFalse((self.prefix / "system.reg").exists())
        data = self.invoke("deps-install", *args)
        self.assertEqual(data["cache_dir"], str(self.sources))
        self.assertEqual(data["installed"], data["recommended"])
        self.assertEqual(self.invoke("deps-check", *args)["missing"], [])
        installer = self.sources / "vcredist/vc_redist.x64.exe"
        self.assertIn(f"{installer} /install /quiet /norestart", Path(data["log"]).read_text())
        self.assertEqual([p.name for p in other.iterdir()], [".renderer"])

    def test_linked_dependencies_rejected(self):
        (self.prefix / "drive_c").symlink_to(self.root)
        self.invoke("deps-install", "Oyun", ok=False)
        (self.prefix / "drive_c").unlink()
        self.sources.parent.mkdir(parents=True)
        self.sources.symlink_to(self.root)
        self.assertIn("sembolik", self.invoke("deps-install", "Oyun", ok=False)["error"])
        self.assertFalse((self.root / "windows").exists())

    def test_download_checksum_failure_does_not_publish(self):
        functions = runpy.run_path(str(self.runner))
        fetch = functions["download_sources"]
        target = self.sources / "vcredist/vc_redist.x64.exe"
        preview = {"downloads": [{"dependency": "vcredist"}],
                   "runtime": None, "missing_sources": [str(target)]}

        def wrong_file(cmd, **kwargs):
            self.assertEqual(cmd[0], "/usr/bin/curl")
            self.assertIn("=https", cmd)
            write_pe(Path(cmd[cmd.index("--output") + 1]), dll=False)
            return subprocess.CompletedProcess(cmd, 0)

        with patch("subprocess.run", side_effect=wrong_file):
            with self.assertRaisesRegex(ValueError, "SHA-256"):
                fetch(self.sources, preview, io.BytesIO())
            self.assertEqual(list(self.sources.iterdir()), [])
            script = self.root / "valid"
            write_pe(script, dll=False)
            digest = hashlib.sha256(script.read_bytes()).hexdigest()
            with patch.dict(fetch.__globals__["PACKAGES"], vcredist=("https://example.org/", digest)):
                fetch(self.sources, preview, io.BytesIO())
            self.assertEqual(target.read_bytes(), script.read_bytes())
        self.assertFalse(self.system.exists())

    def test_host_only_download_preview(self):
        args = ["deps-install", "Oyun", "--only", "wine", "--dry-run"]
        preview = self.invoke(*args)
        self.assertEqual([d["dependency"] for d in preview["downloads"]], ["wine"])
        self.assertEqual(preview["plan"], [])
        self.fake_wine()
        self.assertEqual(self.invoke(*args)["downloads"], [])
        self.assertFalse(self.sources.exists())

    def test_cached_download_only_never_starts_wine(self):
        self.fake_wine()
        write_pe(self.sources / "vcredist/vc_redist.x64.exe", dll=False)
        result = self.invoke("deps-install", "Oyun", "--only", "vcredist", "--download-only")
        self.assertEqual(result["downloaded"], [])
        self.assertEqual(result["installed"], [])
        self.assertNotIn("diagnostic", Path(result["log"]).read_text())
        self.assertEqual(list(self.prefix.iterdir()), [self.prefix / ".renderer"])

    def test_managed_gptk_supplies_builtins_instead_of_loose_dlls(self):
        self.create("Metal", "d3dmetal")
        root = self.sources / "d3dmetal/3.0-3/Game Porting Toolkit.app/Contents/Resources/wine"
        for path in ["bin/wine64", "bin/wineserver", "lib/external/D3DMetal.framework/D3DMetal",
                     "lib/external/libd3dshared.dylib"]:
            target = root / path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.touch(mode=0o700)
        for name in ("dxgi", "d3d11", "d3d12"):
            for folder, ext in [("x86_64-windows", ".dll"), ("x86_64-unix", ".so")]:
                target = root / "lib/wine" / folder / (name + ext)
                target.parent.mkdir(parents=True, exist_ok=True)
                target.touch()
        self.fake_wine()
        check = self.invoke("deps-check", "Metal")
        self.assertEqual(check["wine"], str(root / "bin/wine64"))
        self.assertNotIn("d3dmetal", check["missing"])
        self.assertNotIn("d3dmetal", check["missing_host"])
        run = self.invoke("run", "--bottle", "Metal", "--exe", "game.exe", "--dry-run")
        self.assertEqual(run["command"][0], check["wine"])
        self.assertEqual(run["env"]["WINEDLLOVERRIDES"], "dxgi,d3d11,d3d12=b")
        self.assertNotEqual(self.invoke("deps-check", "Oyun")["wine"], check["wine"])
