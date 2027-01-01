#!/usr/bin/env python3
"""Compare bundled routes to a trusted local MythicDungeonTools installation.

Run python3 scripts/audit_routes.py /path/to/Interface/AddOns/MythicDungeonTools
with Python's cbor2 module and lua5.1 installed. Reads local files only. A
helper/MDT mismatch always fails. Use --strict to fail on route warnings too.
Use --ui enUS to render every pull with the mocked game frames.
"""
import argparse
import base64
from pathlib import Path
import re
import shutil
import subprocess
import zlib


ROOT = Path(__file__).resolve().parents[1]


def route_rows(decode):
    """Send only numeric pull references to Lua, preserving empty pulls."""
    source = (ROOT / "MDTHelper/BundledRoutes.lua").read_text(encoding="utf-8")
    exports = re.findall(r"dungeonIdx\s*=\s*(\d+),\s*encoded\s*=\s*\[\[!~MDT2~(.+?)\]\]", source)
    if not exports or len(exports) != len(re.findall(r"\bencoded\s*=\s*\[\[", source)):
        raise ValueError("Could not identify all bundled MDT2 exports")
    for index, encoded in exports:
        raw = zlib.decompress(base64.b64decode(encoded, validate=True), -15)
        value = decode(raw)[b"value"]
        pulls = value[b"pulls"]
        if value[b"currentDungeonIdx"] != int(index) or not isinstance(pulls, list) or not pulls:
            raise ValueError(f"Invalid route for dungeon {index}")
        yield f"{index} {len(pulls)}"
        for number, pull in enumerate(pulls, 1):
            for enemy, clones in pull.items():
                if enemy == b"color":
                    continue
                if type(enemy) is not int or not isinstance(clones, list) or any(type(c) is not int for c in clones):
                    raise ValueError(f"Invalid clone list in dungeon {index}, pull {number}")
                for clone in clones:
                    yield f"{number} {enemy} {clone}"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mdt", type=Path, help="Local MythicDungeonTools add-on folder")
    parser.add_argument("--strict", action="store_true", help="Fail on missing/duplicate enemies or low forces")
    parser.add_argument("--ui", metavar="LOCALE", help="Check all guide layouts at four sizes with mocked WoW frames")
    args = parser.parse_args()
    mdt = args.mdt.resolve()
    sidebar = mdt / "Modules/SidebarModel.lua"
    dungeons = sorted((mdt / "Midnight").glob("*.lua"))
    if not sidebar.is_file() or not dungeons:
        parser.error("Expected Modules/SidebarModel.lua and Midnight/*.lua inside the supplied folder")
    lua = shutil.which("lua5.1")
    if not lua:
        parser.error("This audit requires lua5.1")
    try:
        import cbor2
    except ImportError:
        parser.error("This audit requires the Python cbor2 package")
    try:
        data = "\n".join(route_rows(cbor2.loads))
    except (ValueError, KeyError, TypeError, zlib.error, cbor2.CBORDecodeError) as error:
        parser.error(f"Cannot read bundled routes: {error}")
    result = subprocess.run(
        [lua, "scripts/audit_routes.lua", "strict" if args.strict else "report", args.ui or "-", sidebar, *dungeons],
        cwd=ROOT, text=True, input=data,
    )
    return result.returncode


if __name__ == "__main__":
    raise SystemExit(main())
