"""Stage the recursive non-system PE imports of the VBA-M frontend."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

prefix, build, stage = (Path(arg) for arg in sys.argv[1:])
available = {dll.name.casefold(): dll for dll in build.rglob("*.dll")}
available.update({dll.name.casefold(): dll for dll in prefix.glob("*.dll")})
system_dir = Path(os.environ["SystemRoot"]) / "System32"
pending = [stage / "visualboyadvance-m.exe"]
copied = set()
while pending:
    image = pending.pop()
    imports = subprocess.check_output(["objdump", "-p", str(image)], text=True)
    for name in re.findall(r"DLL Name:\s+(\S+)", imports):
        key = name.casefold()
        if key in copied:
            continue
        if key in available:
            source = available[key]
            target = stage / source.name
            shutil.copy2(source, target)
            copied.add(key)
            pending.append(target)
        elif not (system_dir / name).is_file() and not key.startswith(("api-ms-win-", "ext-ms-win-")):
            raise RuntimeError(f"Missing import {name} for {image.name}")
