import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


ENGINE = Path(__file__).resolve().parents[1]


class RunnerTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(dir=ENGINE)
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.runner = self.root / "engine" / "runner"
        self.runner.parent.mkdir()
        shutil.copy2(ENGINE / "runner", self.runner)
        self.env = os.environ.copy()
        self.env["PATH"] = str(self.root)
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
            self.assertEqual(set(data), {"ok", "error"})
            self.assertIsInstance(data["error"], str)
            self.assertTrue(data["error"])
        return data

    def create(self, name="Oyun", renderer="dxmt", **kwargs):
        return self.invoke("create", "--name", name, "--renderer", renderer, **kwargs)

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
