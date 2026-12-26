"""Stage the Python.org universal2 interpreter and a runner-only standard library."""
from pathlib import Path
import re
import shutil
import subprocess
import sys
import zipfile


framework = Path("/Library/Frameworks/Python.framework/Versions/3.14")
stdlib = framework / "lib/python3.14"
contents = Path(sys.argv[1])
resources = contents / "Resources"
helpers = contents / "Helpers"
libs = contents / "Frameworks"
helpers.mkdir()
libs.mkdir()


def copy_binary(src, dest):
    # Redact CPython's upstream builder directory in diagnostic strings only.
    # Keep the exact byte length so Mach-O offsets remain unchanged.
    data = src.read_bytes()
    pattern = rb"/Users/[^/\0]{1,64}/(?=build_macos_installer-v)"
    data = re.sub(pattern, lambda m: b"/build/" + b"_" * (len(m[0]) - 8) + b"/", data)
    dest.write_bytes(data)
    dest.chmod(0o755)
    archs = subprocess.check_output(["lipo", "-archs", dest], text=True).split()
    if not {"arm64", "x86_64"}.issubset(archs):
        raise ValueError(f"Expected universal2 binary: {src}")


interpreter = helpers / "python3"
library = libs / "libpython3.14.dylib"
copy_binary(framework / "Resources/Python.app/Contents/MacOS/Python", interpreter)
copy_binary(framework / "Python", library)
subprocess.run(["install_name_tool", "-change", framework / "Python",
                "@executable_path/../Frameworks/" + library.name, interpreter], check=True)
subprocess.run(["install_name_tool", "-id", "@rpath/" + library.name, library], check=True)

modules = ("_bisect _blake2 _bz2 _json _posixsubprocess _random _sha2 _struct "
           "array binascii fcntl grp math select unicodedata zlib")
for module in modules.split():
    src = stdlib / "lib-dynload" / (module + ".cpython-314-darwin.so")
    copy_binary(src, libs / src.name)

with zipfile.ZipFile(resources / "python314.zip", "x", zipfile.ZIP_DEFLATED) as archive:
    files = [p for p in stdlib.glob("*.py") if not p.name.startswith("_sysconfig")]
    for package in ("collections", "compression", "encodings", "importlib", "json",
                    "pathlib", "re", "urllib", "zipfile"):
        files.extend((stdlib / package).rglob("*.py"))
    for path in sorted(files):
        archive.write(path, path.relative_to(stdlib))

(resources / "python3._pth").write_text("../Resources/python314.zip\n../Frameworks\n")
(helpers / "python3._pth").symlink_to("../Resources/python3._pth")
shutil.copyfile(stdlib / "LICENSE.txt", resources / "Python-LICENSE.txt")
(resources / "Python-NOTICE.txt").write_text(
    "BottleDock bundles a subset of CPython 3.14 from Python.org. Changes include "
    "relocated library references, redacted build paths, a reduced standard library, "
    "isolated module paths and ad-hoc signing. See Python-LICENSE.txt.\n")
