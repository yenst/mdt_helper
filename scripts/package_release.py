#!/usr/bin/env python3
"""Check exactly what ships, then optionally save the verified ZIP."""
import argparse
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from xml.etree import ElementTree
from zipfile import ZIP_DEFLATED, ZipFile


ROOT = Path(__file__).resolve().parents[1]
NAME = "MDTHelper"
ADDON = ROOT / NAME


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def validate_sources(toc):
    """WoW loads Lua from the TOC and discovers Bindings.xml separately."""
    entries = [line.strip() for line in toc.splitlines() if line.strip() and not line.lstrip().startswith("#")]
    require(entries and len(set(entries)) == len(entries), "TOC file list is empty or contains duplicates")
    require(all(re.fullmatch(r"[\w-]+\.lua", entry) for entry in entries), "Unexpected TOC file path")
    require(entries[0] == "Locales.lua" and entries[1] == "Core.lua", "Load Locales and Core first")
    require("## IconTexture: Interface\\AddOns\\MDTHelper\\MDTHelper.tga" in toc.splitlines(), "Invalid TOC icon")
    required = set(entries) | {"MDTHelper.toc", "MDTHelper.tga", "Bindings.xml"}
    for path in sorted(ADDON.rglob("*")):
        require(not path.is_symlink(), f"Symlink in addon folder: {path}")
        if path.is_file():
            name = path.relative_to(ADDON).as_posix()
            require(name in required or re.fullmatch(r"Media/Icons/[\w-]+\.tga", name), f"Unexpected addon file: {name}")
    for name in sorted(required):
        require((ADDON / name).is_file(), f"Missing addon file: {name}")
    bindings = ElementTree.parse(ADDON / "Bindings.xml").getroot()
    require(bindings.tag == "Bindings" and bindings.findall("Binding"), "Missing key bindings")
    sources = "\n".join((ADDON / entry).read_text(encoding="utf-8") for entry in entries)
    for binding in bindings:
        require("BINDING_NAME_" + binding.attrib["name"] in sources, f"Missing binding name: {binding.attrib}")
    for key in ("Func", "FuncOnEnter", "FuncOnLeave"):
        callback = re.search(rf"^## AddonCompartment{key}: (\w+)$", toc, re.MULTILINE)
        require(callback and callback[1] in sources, f"Missing Addon Compartment callback: {key}")
    return required


def validate_icons(staging, lua):
    # Derive the icon manifest in a scratch directory. Never regenerate over
    # the user's source tree as part of a check.
    icons = Path("Media/Icons")
    expected = staging / NAME / icons
    expected.mkdir(parents=True)
    subprocess.run([lua, str(ROOT / "scripts/generate_icons.lua")], cwd=staging, check=True)
    generated = {p.name for p in expected.glob("*.tga")}
    checked_in = {p.name for p in (ADDON / icons).glob("*.tga")}
    require(generated and generated == checked_in, f"Icon set differs from generator: {sorted(generated ^ checked_in)}")
    for name in sorted(generated):
        require((ADDON / icons / name).read_bytes() == (expected / name).read_bytes(),
                f"Stale icon {name}. Run lua5.1 scripts/generate_icons.lua")
    textures = {(icons / name).as_posix() for name in generated}
    for path in sorted(textures | {"MDTHelper.tga"}):
        data = (ADDON / path).read_bytes()
        # The original map pin includes the optional TGA 2.0 footer.
        if data.endswith(b"TRUEVISION-XFILE.\x00"):
            data = data[:-26]
        require(len(data) == 18 + 64 * 64 * 4 and data[:3] == b"\x00\x00\x02"
                and data[12:18] == bytes((64, 0, 64, 0, 32, 8)), f"Invalid 64px BGRA texture: {path}")
        alpha = data[21::4]
        require(min(alpha) == 0 and max(alpha) == 255, f"Invalid transparency: {path}")
    return textures


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true", help="Check a temporary archive without saving a release")
    mode.add_argument("--output", type=Path, help="Save a new verified ZIP (default: dist/MDTHelper.<version>.zip)")
    args = parser.parse_args()
    toc = (ADDON / "MDTHelper.toc").read_text(encoding="utf-8")
    match = re.search(r"^## Version: ([0-9]+(?:\.[0-9]+)+)$", toc, re.MULTILINE)
    require(match, "Missing or invalid TOC version")
    output = args.output or ROOT / "dist" / f"{NAME}.{match[1]}.zip"
    if not args.check:
        require(output.suffix.lower() == ".zip", "Output filename must end in .zip")
        require(ADDON not in output.resolve().parents, "Keep archives outside the addon folder")
        require(not output.exists(), f"Refusing to overwrite an existing release: {output}")
        if args.output is not None:
            require(output.parent.is_dir(), f"Output directory does not exist: {output.parent}")

    lua, luac = shutil.which("lua5.1"), shutil.which("luac5.1")
    require(lua and luac, "Release checks require lua5.1 and luac5.1")
    with tempfile.TemporaryDirectory(prefix="mdthelper-release-") as temp:
        staging = Path(temp)
        manifest = validate_sources(toc) | validate_icons(staging, lua)
        archive = staging / output.name
        with ZipFile(archive, "w", ZIP_DEFLATED, compresslevel=9) as package:
            for name in sorted(manifest):
                package.write(ADDON / name, f"{NAME}/{name}")
        extracted = staging / "extracted"
        with ZipFile(archive) as package:
            require(package.testzip() is None, "Archive CRC check failed")
            require(package.namelist() == [f"{NAME}/{name}" for name in sorted(manifest)], "Archive manifest differs")
            for name in manifest:
                require(package.read(f"{NAME}/{name}") == (ADDON / name).read_bytes(), f"Archive mismatch: {name}")
            package.extractall(extracted)

        shutil.copytree(ROOT / "tests", extracted / "tests")
        sources = sorted(extracted.rglob("*.lua"))
        subprocess.run([luac, "-p", *map(str, sources)], check=True)
        suites = sorted((extracted / "tests").glob("*_test.lua"))
        require(suites, "No release test suites found")
        for suite in suites:
            print(f"== {suite.name}", flush=True)
            subprocess.run([lua, str(suite)], cwd=extracted, check=True)
        if not args.check:
            if args.output is None:
                output.parent.mkdir(exist_ok=True)
            with output.open("xb") as destination:
                destination.write(archive.read_bytes())
        print(f"Verified {len(manifest)} addon files and {len(suites)} Lua suites in the extracted ZIP.")
        if not args.check:
            print(f"Saved {output}")


if __name__ == "__main__":
    main()
