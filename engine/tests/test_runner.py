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
