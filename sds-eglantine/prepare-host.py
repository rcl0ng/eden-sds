"""Register the stock Eglantine SDL frontend for the two SDS seats."""
from pathlib import Path

path = Path("multi/src/sds_routes.h")
text = path.read_text(encoding="utf-8")
old = '{L"SWITCH2",L"mkw.exe"},'
new = old + '\n    {L"NX2",L"eden-cli.exe"},'
if text.count(old) != 1:
    raise RuntimeError("Unexpected Switch 2 routes")
path.write_text(text.replace(old, new), encoding="utf-8")
