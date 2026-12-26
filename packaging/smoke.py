"""Run the signed macOS app with a disposable home and a fake Wine executable."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time


def reject(value):
    raise ValueError(value)


def unique(items):
    obj = dict(items)
    if len(items) != len(obj):
        raise ValueError("Duplicate JSON key")
    return obj


def launch(contents, home, upgrade):
    root = home / "Library/Application Support/WineLauncher"
    runner = root / "engine/runner"
    source = contents / "Resources/engine/runner"
    if upgrade:
        runner.parent.mkdir(parents=True)
        shutil.copyfile(source, runner)
        runner.chmod(0o600)
    env = dict(HOME=str(home), CFFIXED_USER_HOME=str(home), PATH="/usr/bin:/bin:/usr/sbin:/sbin",
               LANG="en_US.UTF-8", USER=os.environ["USER"], TMPDIR=str(home))
    with subprocess.Popen([contents / "MacOS/BottleDock"], cwd="/", env=env,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE) as gui:
        try:
            time.sleep(5)
            assert gui.poll() is None, gui.returncode
            description = subprocess.check_output(
                ["/bin/ps", "eww", "-p", str(gui.pid), "-o", "command="], text=True)
            assert "WineLauncherGUI" in description
            assert f"WINE_LAUNCHER_ROOT={root} " in description.rstrip() + " "
            assert f"PATH={contents}/Helpers:{env['PATH']}:" in description
            assert runner.read_bytes() == source.read_bytes() and os.access(runner, os.X_OK)
            assert os.access(root, os.W_OK)
            print("GUI active", gui.pid, "upgrade" if upgrade else "clean", root)
        finally:
            if gui.poll() is None:
                gui.terminate()
            try:
                out, err = gui.communicate(timeout=5)
            except subprocess.TimeoutExpired:
                gui.kill()
                out, err = gui.communicate()
                raise
            finally:
                print("stdout", out, "stderr", err)
        assert not out and not err

    wine = home / "wine"
    wine.write_text("#!/bin/sh\necho stdout\necho stderr >&2\n")
    wine.chmod(0o700)
    exe = home / "Test Game.exe"
    exe.touch()
    env.update(WINE_LAUNCHER_ROOT=str(root), PATH=f"{contents}/Helpers:{home}:/usr/bin:/bin")

    def call(*args, ok=True):
        result = subprocess.run(["./engine/runner", *args], cwd=root, env=env,
                                capture_output=True, timeout=10)
        print(result.returncode, result.stdout.decode().strip(), result.stderr.decode())
        data = json.loads(result.stdout.decode(), parse_constant=reject, object_pairs_hook=unique)
        assert not result.stderr and result.returncode == (0 if ok else 1)
        assert isinstance(data, dict) and data["ok"] is ok
        return data

    assert call("list", "--json")["bottles"] == []
    name = "Oyun 42"
    bottle = call("create", "--name", name, "--renderer", "dxmt")["bottle"]
    prefix = root / "engine/bottles" / name
    assert bottle == dict(name=name, renderer="dxmt", path=str(prefix)) and os.access(prefix, os.W_OK)
    assert call("list", "--json")["bottles"] == [bottle]
    cache = root / "cache/deps"
    assert call("deps-check", name)["cache_dir"] == str(cache)
    assert call("deps-recommend", name)["cache_dir"] == str(cache)
    download = call("deps-install", name, "--only", "vcredist", "--dry-run")
    assert download["downloads"][0]["dependency"] == "vcredist"
    assert "wine" in [item["name"] for item in download["host_dependencies"]]
    missing = call("deps-install", name, "--only", "vcredist", "--dry-run", "--offline", ok=False)
    assert missing == dict(ok=False, error="missing_local_source",
                           missing=[str(cache / "vcredist/vc_redist.x64.exe")])
    assert not cache.exists()
    env["WINE_LAUNCHER_DEPS_CACHE"] = str(home / "Custom Cache")
    assert call("deps-check", name)["cache_dir"] == env["WINE_LAUNCHER_DEPS_CACHE"]
    run = ("run", "--bottle", name, "--exe", str(exe), "--hud")
    preview = call(*run, "--dry-run")
    assert preview["env"]["WINEPREFIX"] == str(prefix) and preview["env"]["MTL_HUD_ENABLED"] == "1"
    assert preview["command"] == [str(wine), str(exe)]
    log = root / "logs" / (name + ".log")
    assert not log.exists() and call("logs", "--bottle", name)["logs"] == ""
    assert call(*run)["log"] == str(log) and os.access(log, os.W_OK)
    assert call("logs", "--bottle", name)["logs"] == log.read_text() == "stdout\nstderr\n"
    assert call("logs", "--bottle", "missing", ok=False)["error"]


if __name__ == "__main__":
    if not __debug__:
        sys.exit("Run without -O to enable assertions")
    app = Path(sys.argv[1]).resolve()
    subprocess.run(["plutil", "-lint", app / "Contents/Info.plist"], check=True)
    verify = ["codesign", "--verify", "--deep", "--strict", app]
    subprocess.run(verify, check=True)
    for upgrade in (False, True):
        with tempfile.TemporaryDirectory(prefix="Wine Test ") as folder:
            launch(app / "Contents", Path(folder).resolve(), upgrade)
    subprocess.run(verify, check=True)
