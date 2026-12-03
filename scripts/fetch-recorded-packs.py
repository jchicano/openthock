#!/usr/bin/env python3
"""Build real recorded switch packs from Mechvibes' MIT-licensed soundpacks.

Each Mechvibes pack is a single Ogg file plus a JSON map of per-key timing
segments. This script converts the Ogg to 48 kHz mono WAV and extracts six
key-down and six key-up segments, which OpenThock can import as a custom
pack.

Requires macOS `afconvert` (part of the OS) and network access.

Usage:
    python3 scripts/fetch-recorded-packs.py [--install]

--install also copies the generated packs into
~/Library/Application Support/OpenThock/Packs.
"""

from __future__ import annotations

import array
import json
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import wave
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
OUTPUT_ROOT = REPO_ROOT / "recorded-packs"
SOURCE_ROOT = "https://raw.githubusercontent.com/hainguyents13/mechvibes/main/soundpacks/keyboard"
TARGET_PEAK = 0.90

# Preferred keys: a mix of letters plus Space and Enter for stabilizer character.
PREFERRED_KEYS = ["KeyA", "KeyS", "KeyD", "KeyF", "KeyG", "Space", "Enter"]
MAX_VARIANTS = 6

PACKS = [
    {
        "id": "cherrymx-blue-pbt",
        "name": "Cherry MX Blue PBT (Real)",
        "family": "clicky",
        "blurb": "Real Cherry MX Blue recording",
    },
    {
        "id": "cherrymx-brown-pbt",
        "name": "Cherry MX Brown PBT (Real)",
        "family": "tactile",
        "blurb": "Real Cherry MX Brown recording",
    },
    {
        "id": "cherrymx-red-abs",
        "name": "Cherry MX Red ABS (Real)",
        "family": "linear",
        "blurb": "Real Cherry MX Red recording",
    },
    {
        "id": "cherrymx-black-pbt",
        "name": "Cherry MX Black PBT (Real)",
        "family": "linear",
        "blurb": "Real Cherry MX Black recording",
    },
    {
        "id": "eg-crystal-purple",
        "name": "EG Crystal Purple (Real)",
        "family": "tactile",
        "blurb": "Real EG Crystal Purple recording",
    },
    {
        "id": "topre-purple-hybrid-pbt",
        "name": "Topre Purple Hybrid (Real)",
        "family": "topre",
        "blurb": "Real Topre Purple Hybrid recording",
    },
]


def download(url: str, destination: Path) -> None:
    destination.parent.mkdir(parents=True, exist_ok=True)
    request = urllib.request.Request(url, headers={"User-Agent": "OpenThock/1.1"})
    with urllib.request.urlopen(request, timeout=60) as response:
        destination.write_bytes(response.read())


def convert_to_wav(source: Path, destination: Path) -> None:
    subprocess.run(
        [
            "afconvert",
            "-f", "WAVE",
            "-d", "LEI16@48000",
            "-c", "1",
            str(source),
            str(destination),
        ],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE,
    )


def read_wav(path: Path) -> tuple[int, array.array]:
    data = path.read_bytes()
    if data[:4] != b"RIFF" or data[8:12] != b"WAVE":
        raise ValueError(f"{path} is not a RIFF/WAVE file")

    offset = 12
    format_info = None
    audio_data = None

    while offset + 8 <= len(data):
        chunk_id = data[offset:offset + 4]
        chunk_size = int.from_bytes(data[offset + 4:offset + 8], "little")
        body = data[offset + 8:offset + 8 + chunk_size]

        if chunk_id == b"fmt " and len(body) >= 16:
            tag = int.from_bytes(body[0:2], "little")
            channels = int.from_bytes(body[2:4], "little")
            sample_rate = int.from_bytes(body[4:8], "little")
            bits = int.from_bytes(body[14:16], "little")
            # WAVE_FORMAT_EXTENSIBLE stores the real format in the GUID.
            if tag == 0xFFFE and len(body) >= 26:
                tag = int.from_bytes(body[24:26], "little")
            format_info = (tag, channels, sample_rate, bits)
        elif chunk_id == b"data":
            audio_data = body

        offset += 8 + chunk_size + (chunk_size % 2)

    if format_info is None or audio_data is None:
        raise ValueError(f"{path} has no fmt/data chunks")

    tag, channels, sample_rate, bits = format_info
    if tag != 1 or bits != 16:
        raise ValueError(f"{path} is not 16-bit PCM (tag={tag}, bits={bits})")
    if channels < 1:
        raise ValueError(f"{path} has no channels")

    samples = array.array("h")
    samples.frombytes(audio_data)
    if channels > 1:
        samples = array.array("h", samples[0::channels])
    return sample_rate, samples


def write_segment(
    samples: array.array,
    sample_rate: int,
    start_ms: float,
    end_ms: float,
    destination: Path,
) -> bool:
    start = max(0, int(start_ms * sample_rate / 1000))
    end = min(len(samples), int(end_ms * sample_rate / 1000))
    if end - start < int(0.02 * sample_rate):
        return False

    segment = array.array("h", samples[start:end])
    peak = max((abs(value) for value in segment), default=0)
    if peak == 0:
        return False

    scale = (TARGET_PEAK * 32767) / peak
    for index, value in enumerate(segment):
        scaled = int(value * scale)
        segment[index] = max(-32768, min(32767, scaled))

    with wave.open(str(destination), "wb") as handle:
        handle.setnchannels(1)
        handle.setsampwidth(2)
        handle.setframerate(sample_rate)
        handle.writeframes(segment.tobytes())
    return True


def build_pack(pack: dict, source_dir: Path, destination: Path) -> None:
    ogg = source_dir / "sound.ogg"
    config_path = source_dir / "config.json"
    wav = source_dir / "sound.wav"

    download(f"{SOURCE_ROOT}/{pack['id']}/config.json", config_path)
    config = json.loads(config_path.read_text())
    audio_name = config.get("audio_file", "sound.ogg")
    download(f"{SOURCE_ROOT}/{pack['id']}/{audio_name}", ogg)
    convert_to_wav(ogg, wav)

    definitions = config.get("definitions", {})
    sample_rate, samples = read_wav(wav)

    destination.mkdir(parents=True, exist_ok=True)

    selected = []
    for key in PREFERRED_KEYS:
        timings = definitions.get(key, {}).get("timing") or []
        if timings:
            down = timings[0]
            up = timings[1] if len(timings) > 1 else None
            selected.append((key, down, up))
        if len(selected) >= MAX_VARIANTS:
            break

    if not selected:
        raise RuntimeError(f"No timing definitions found for {pack['id']}")

    down_count = 0
    up_count = 0
    for key, down, up in selected:
        if write_segment(
            samples,
            sample_rate,
            down[0],
            down[1],
            destination / f"down-{down_count + 1}.wav",
        ):
            down_count += 1
        if up and write_segment(
            samples,
            sample_rate,
            up[0],
            up[1],
            destination / f"up-{up_count + 1}.wav",
        ):
            up_count += 1

    if down_count == 0:
        raise RuntimeError(f"No usable key-down segments for {pack['id']}")

    metadata = {
        "name": pack["name"],
        "family": pack["family"],
        "blurb": pack["blurb"],
    }
    (destination / "meta.json").write_text(
        json.dumps(metadata, indent=2, ensure_ascii=False) + "\n"
    )
    (destination / "CREDITS.txt").write_text(
        "Recorded by Mechvibes (https://github.com/hainguyents13/mechvibes).\n"
        "Mechvibes is released under the MIT License.\n"
        f"Source pack: soundpacks/keyboard/{pack['id']}\n"
        "Extracted per-key down/up segments for OpenThock.\n"
    )

    print(f"  {pack['name']}: {down_count} down, {up_count} up")


def install(packs_root: Path) -> None:
    application_support = (
        Path.home()
        / "Library"
        / "Application Support"
        / "OpenThock"
        / "Packs"
    )
    application_support.mkdir(parents=True, exist_ok=True)

    for pack in PACKS:
        source = packs_root / pack["name"]
        target = application_support / pack["name"]
        shutil.copytree(source, target, dirs_exist_ok=True)
        print(f"  installed {pack['name']} -> {target}")


def main() -> int:
    print(f"Building recorded packs in {OUTPUT_ROOT}")
    OUTPUT_ROOT.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="openthock-recorded-") as tmp:
        temp_root = Path(tmp)
        for pack in PACKS:
            print(f"- {pack['id']}")
            source_dir = temp_root / pack["id"]
            build_pack(pack, source_dir, OUTPUT_ROOT / pack["name"])

    credits = [
        "# Recorded sound pack credits",
        "",
        "The packs in this folder were extracted from the MIT-licensed",
        "[Mechvibes](https://github.com/hainguyents13/mechvibes) project.",
        "",
        "Original recordings, per pack:",
        "",
    ]
    for pack in PACKS:
        credits.append(
            f"- `{pack['name']}` — `soundpacks/keyboard/{pack['id']}` "
            "(Mechvibes, MIT)"
        )
    credits.append("")
    credits.append(
        "Each pack was converted to 48 kHz mono WAV and split into six "
        "key-down and six key-up segments (one per selected key). "
        "OpenThock does not ship the original Ogg files."
    )
    (OUTPUT_ROOT / "CREDITS-MECHVIBES.md").write_text("\n".join(credits) + "\n")

    if "--install" in sys.argv:
        print("Installing into Application Support")
        install(OUTPUT_ROOT)
        print("Restart OpenThock or import the folders from Settings to see them.")

    print("Done.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
