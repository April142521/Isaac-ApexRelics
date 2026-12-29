#!/usr/bin/env python3
"""Static validator for the Apex Relics Binding of Isaac mod."""

from __future__ import annotations

import argparse
import re
import struct
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

MOD_ROOT = Path(__file__).resolve().parent.parent
EXPECTED_ITEM_COUNT = 34
GFX_PATTERN = re.compile(r"^collectibles_apex_(\d{2})_[a-z0-9_]+\.png$")
PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"

REQUIRED_EFFECT_PAIRS = [
    ("resources/gfx/effects/apex_q5_aura.png", "resources/gfx/effects/apex_q5_aura.anm2", None),
    ("resources/gfx/effects/apex_altar_base.png", "resources/gfx/effects/apex_altar_base.anm2", None),
    ("resources/gfx/ui/apex_q5_badge.png", "resources/gfx/ui/apex_q5_badge.anm2", (10, 10)),
    ("content/gfx/apex_death_items.png", "content/gfx/death_items.anm2", (128, 80)),
]

REQUIRED_WAVS = [
    "resources/sfx/apex_awaken.wav",
    "resources/sfx/apex_altar_pay.wav",
]


def read_xml(path: Path, errors: list[str]) -> ET.Element | None:
    rel = path.relative_to(MOD_ROOT).as_posix()
    if not path.is_file():
        errors.append(f"Missing required XML file: {rel}")
        return None
    try:
        return ET.parse(path).getroot()
    except ET.ParseError as exc:
        errors.append(f"Invalid XML in {rel}: {exc}")
        return None


def read_png_dimensions(path: Path) -> tuple[int, int] | None:
    with path.open("rb") as fh:
        header = fh.read(24)
    if len(header) < 24 or header[:8] != PNG_SIGNATURE or header[12:16] != b"IHDR":
        return None
    width, height = struct.unpack(">II", header[16:24])
    return width, height


def check_png(rel_path: str, expected_size: tuple[int, int] | None, errors: list[str]) -> None:
    path = MOD_ROOT / rel_path
    if not path.is_file():
        errors.append(f"Missing PNG asset: {rel_path}")
        return
    dims = read_png_dimensions(path)
    if dims is None:
        errors.append(f"Invalid PNG header: {rel_path}")
        return
    if expected_size is not None and dims != expected_size:
        errors.append(f"PNG {rel_path} has size {dims[0]}x{dims[1]}, expected {expected_size[0]}x{expected_size[1]}")


def check_wav(rel_path: str, errors: list[str]) -> None:
    path = MOD_ROOT / rel_path
    if not path.is_file():
        errors.append(f"Missing WAV asset: {rel_path}")
        return
    with path.open("rb") as fh:
        header = fh.read(12)
    if len(header) < 12 or header[:4] != b"RIFF" or header[8:12] != b"WAVE":
        errors.append(f"Invalid WAV header: {rel_path}")


def validate(skip_assets: bool) -> list[str]:
    errors: list[str] = []

    # 1. metadata.xml
    meta = read_xml(MOD_ROOT / "metadata.xml", errors)
    if meta is not None:
        if meta.tag != "metadata":
            errors.append(f"metadata.xml root must be <metadata>, got <{meta.tag}>")
        expected_meta = {
            "name": "Apex Relics",
            "directory": "ApexRelics",
            "version": "1.0.0",
            "visibility": "Private",
        }
        for key, expected_val in expected_meta.items():
            node = meta.find(key)
            actual = node.text.strip() if (node is not None and node.text) else ""
            if actual != expected_val:
                errors.append(f"metadata.xml <{key}> expected '{expected_val}', got '{actual}'")

    # 2. Ensure items_metadata.xml is absent (quality/tags live inline on items.xml)
    if (MOD_ROOT / "content/items_metadata.xml").exists():
        errors.append("content/items_metadata.xml must not exist; keep quality/tags inline in content/items.xml")

    # 3. content/items.xml
    items_root = read_xml(MOD_ROOT / "content/items.xml", errors)
    item_gfxs: list[str] = []
    if items_root is not None:
        if items_root.tag != "items":
            errors.append(f"content/items.xml root must be <items>, got <{items_root.tag}>")
        if items_root.attrib.get("gfxroot") != "gfx/items/":
            errors.append("content/items.xml must declare gfxroot=\"gfx/items/\"")
        if items_root.attrib.get("version") != "1":
            errors.append("content/items.xml must declare version=\"1\"")
        if items_root.attrib.get("deathanm2") != "gfx/death_items.anm2":
            errors.append("content/items.xml must declare deathanm2=\"gfx/death_items.anm2\"")

        passives = items_root.findall("passive")
        non_passives = [child.tag for child in items_root if child.tag != "passive"]
        if non_passives:
            errors.append(f"content/items.xml contains unexpected tags: {non_passives}")
        if len(passives) != EXPECTED_ITEM_COUNT:
            errors.append(f"content/items.xml must contain {EXPECTED_ITEM_COUNT} <passive> items, found {len(passives)}")

        seen_names: set[str] = set()
        seen_gfxs: set[str] = set()
        for idx, elem in enumerate(passives, start=1):
            name = elem.attrib.get("name", "").strip()
            desc = elem.attrib.get("description", "").strip()
            gfx = elem.attrib.get("gfx", "").strip()
            quality = elem.attrib.get("quality", "").strip()
            tags = elem.attrib.get("tags", "").split()
            cache = elem.attrib.get("cache", "").strip()

            if elem.attrib.get("id", "").strip() != str(idx):
                errors.append(f"Item '{name or idx}' must declare mod-local id=\"{idx}\" for death_items.anm2 frame mapping, got '{elem.attrib.get('id', '')}'")
            if not name:
                errors.append(f"Passive #{idx} is missing a name attribute")
            elif name in seen_names:
                errors.append(f"Duplicate item name: '{name}'")
            seen_names.add(name)

            if not desc:
                errors.append(f"Item '{name}' is missing a description attribute")
            if quality != "4":
                errors.append(f"Item '{name}' must have quality=\"4\", got '{quality}'")
            if "quest" not in tags:
                errors.append(f"Item '{name}' must include 'quest' in tags, got '{elem.attrib.get('tags', '')}'")
            if cache != "all":
                errors.append(f"Item '{name}' must have cache=\"all\", got '{cache}'")

            match = GFX_PATTERN.match(gfx)
            if not match:
                errors.append(f"Item '{name}' gfx '{gfx}' does not match collectibles_apex_NN_<slug>.png")
            elif gfx in seen_gfxs:
                errors.append(f"Duplicate item gfx: '{gfx}'")
            seen_gfxs.add(gfx)
            if gfx:
                item_gfxs.append(gfx)

    # 4. content/itempools.xml
    pools_root = read_xml(MOD_ROOT / "content/itempools.xml", errors)
    if pools_root is not None:
        if pools_root.tag != "ItemPools":
            errors.append(f"content/itempools.xml root must be <ItemPools> (case-sensitive), got <{pools_root.tag}>")
        if len(list(pools_root)) != 0:
            errors.append("content/itempools.xml must remain empty (<ItemPools></ItemPools>) to prevent static pool pollution")

    # 5. content/giantbook.xml
    gb_root = read_xml(MOD_ROOT / "content/giantbook.xml", errors)
    gb_assets: list[tuple[str, str]] = []
    if gb_root is not None:
        if gb_root.tag != "giantbook":
            errors.append(f"content/giantbook.xml root must be <giantbook>, got <{gb_root.tag}>")
        anm2root = gb_root.attrib.get("anm2root", "")
        if anm2root != "gfx/ui/giantbook/":
            errors.append("content/giantbook.xml must declare anm2root=\"gfx/ui/giantbook/\"")
        entries = gb_root.findall("entry")
        awaken = [e for e in entries if e.attrib.get("name") == "ApexRelicAwaken"]
        if len(awaken) != 1:
            errors.append("content/giantbook.xml must contain exactly one <entry> named 'ApexRelicAwaken'")
        else:
            entry = awaken[0]
            if "id" in entry.attrib:
                errors.append("giantbook entry 'ApexRelicAwaken' must omit manual id attribute")
            anm2 = entry.attrib.get("anm2", "").strip()
            anim = entry.attrib.get("anim", "").strip()
            gfx = entry.attrib.get("gfx", "").strip()
            if anm2 != "apex_awaken.anm2":
                errors.append(f"giantbook entry 'ApexRelicAwaken' must set anm2=\"apex_awaken.anm2\", got '{anm2}'")
            if anim != "Appear":
                errors.append(f"giantbook entry 'ApexRelicAwaken' must set anim=\"Appear\", got '{anim}'")
            if gfx != "apex_awaken.png":
                errors.append(f"giantbook entry 'ApexRelicAwaken' must set gfx=\"apex_awaken.png\", got '{gfx}'")
            if anm2root and anm2 and gfx:
                base = f"resources/{anm2root.rstrip('/')}"
                gb_assets.append((f"{base}/{gfx}", f"{base}/{anm2}"))

    # 6. content/sounds.xml
    snd_root = read_xml(MOD_ROOT / "content/sounds.xml", errors)
    if snd_root is not None:
        if snd_root.tag != "sounds":
            errors.append(f"content/sounds.xml root must be <sounds>, got <{snd_root.tag}>")
        if snd_root.attrib.get("root") != "sfx/":
            errors.append("content/sounds.xml must declare root=\"sfx/\"")
        expected_sounds = {
            "ApexRelicAwakenSfx": "apex_awaken.wav",
            "ApexAltarPaySfx": "apex_altar_pay.wav",
        }
        sounds_by_name = {s.attrib.get("name"): s for s in snd_root.findall("sound")}
        for sname, spath in expected_sounds.items():
            node = sounds_by_name.get(sname)
            if node is None:
                errors.append(f"content/sounds.xml missing sound '{sname}'")
                continue
            samples = node.findall("sample")
            if len(samples) != 1 or samples[0].attrib.get("path") != spath:
                errors.append(f"Sound '{sname}' must contain a single sample with path=\"{spath}\"")

    # 7. Assets check (unless --skip-assets)
    if not skip_assets:
        for gfx in item_gfxs:
            check_png(f"resources/gfx/items/collectibles/{gfx}", (32, 32), errors)
        for png_rel, anm2_rel, expected_size in REQUIRED_EFFECT_PAIRS:
            check_png(png_rel, expected_size, errors)
            anm2_root = read_xml(MOD_ROOT / anm2_rel, errors)
            if anm2_rel == "content/gfx/death_items.anm2" and anm2_root is not None:
                anim = anm2_root.find("./Animations/Animation")
                if anim is None or anim.attrib.get("FrameNum") != str(EXPECTED_ITEM_COUNT + 1):
                    errors.append(f"content/gfx/death_items.anm2 must declare FrameNum=\"{EXPECTED_ITEM_COUNT + 1}\"")
                frames = anm2_root.findall("./Animations/Animation/LayerAnimations/LayerAnimation/Frame")
                if len(frames) != EXPECTED_ITEM_COUNT + 1:
                    errors.append(f"content/gfx/death_items.anm2 must contain {EXPECTED_ITEM_COUNT + 1} frames (0..{EXPECTED_ITEM_COUNT}), found {len(frames)}")
        for png_rel, anm2_rel in gb_assets:
            check_png(png_rel, None, errors)
            read_xml(MOD_ROOT / anm2_rel, errors)
        for wav_rel in REQUIRED_WAVS:
            check_wav(wav_rel, errors)

    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description="Validate Apex Relics mod XML and assets.")
    parser.add_argument("--skip-assets", action="store_true", help="Skip PNG/ANM2/WAV file existence and format checks.")
    args = parser.parse_args()

    errors = validate(skip_assets=args.skip_assets)
    if errors:
        print(f"VALIDATION FAILED ({len(errors)} error(s)):", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1

    asset_note = "assets skipped" if args.skip_assets else "all assets verified"
    print(f"VALIDATION PASSED: {EXPECTED_ITEM_COUNT} valid quest passives, empty itempools, valid giantbook & sounds ({asset_note}).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
