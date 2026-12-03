#!/usr/bin/env python3
"""Build a real Cherry MX Blue pack from the CC0 Keyslam example pack.

Source: https://github.com/gumruyanzh/keyslam-packs (CC0 1.0)
Recordings: "Mechanical Keyboard 'Cherry Blue Switches'" by
EricsSoundschmiede, https://freesound.org/s/382057/ (CC0 1.0).

Usage:
    python3 scripts/fetch-keyslam-pack.py [--install]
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
PACK_NAME = "MX Blue CC0 (Real)"
SOURCE_ROOT = (
    "https://raw.githubusercontent.com/gumruyanzh/keyslam-packs/main/examples/mx-blue"
)
TARGET_PEAK = 0.90


def download(url: str, destination: Path) -> None:
    destination.parent.mkdir(parents=True, exist_ok=True)
    request = urllib.request.Request(url, headers={"User-Agent": "OpenThock/1.1"})
    with urllib.request.urlopen(request, timeout=60) as response:
        destination.write_bytes(response.read())


def convert_to_mono(source: Path, destination: Path) -> None:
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


def normalize(path: Path) -> None:
    with wave.open(str(path), "rb") as handle:
        channels = handle.getnchannels()
        width = handle.getsampwidth()
        rate = handle.getframerate()
        frames = handle.readframes(handle.getnframes())
    if channels != 1 or width != 2:
        raise ValueError(f"{path} is not mono 16-bit PCM")

    samples = array.array("h")
    samples.frombytes(frames)
    peak = max((abs(value) for value in samples), default=0)
    if peak == 0:
        return

    scale = (TARGET_PEAK * 32767) / peak
    for index, value in enumerate(samples):
        samples[index] = max(-32768, min(32767, int(value * scale)))

    with wave.open(str(path), "wb") as handle:
        handle.setnchannels(1)
        handle.setsampwidth(2)
        handle.setframerate(rate)
        handle.writeframes(samples.tobytes())


def build() -> Path:
    with tempfile.TemporaryDirectory(prefix="openthock-keyslam-") as tmp:
        temp = Path(tmp)
        config_path = temp / "pack.json"
        download(f"{SOURCE_ROOT}/pack.json", config_path)
        config = json.loads(config_path.read_text())
        groups = config["groups"]

        tiers = ["soft", "medium", "hard", "slam"]
        group_takes = {
            "alpha": 3,
            "space": 2,
            "enter": 2,
            "backspace": 2,
            "modifier": 1,
        }

        down_entries: list[tuple[str, str, str]] = []
        for group, takes in group_takes.items():
            for tier in tiers:
                for name in groups[group]["down"][tier][:takes]:
                    down_entries.append((group, tier, name))

        up_names = groups["alpha"]["up"][:6]

        destination = OUTPUT_ROOT / PACK_NAME
        destination.mkdir(parents=True, exist_ok=True)

        counts: dict[tuple[str, str], int] = {}
        for group, tier, name in down_entries:
            key = (group, tier)
            counts[key] = counts.get(key, 0) + 1
            source = temp / name
            download(f"{SOURCE_ROOT}/{name}", source)
            target = destination / f"down-{group}-{tier}-{counts[key]}.wav"
            convert_to_mono(source, target)
            normalize(target)

        for index, name in enumerate(up_names, start=1):
            source = temp / name
            download(f"{SOURCE_ROOT}/{name}", source)
            target = destination / f"up-{index}.wav"
            convert_to_mono(source, target)
            normalize(target)

        metadata = {
            "name": PACK_NAME,
            "family": "clicky",
            "blurb": "CC0 MX Blue · key groups",
        }
        (destination / "meta.json").write_text(
            json.dumps(metadata, indent=2, ensure_ascii=False) + "\n"
        )
        (destination / "CREDITS.txt").write_text(
            "Recordings: \"Mechanical Keyboard 'Cherry Blue Switches'\" by "
            "EricsSoundschmiede, https://freesound.org/s/382057/ (CC0 1.0).\n"
            "Sliced and leveled for Keyslam "
            "(https://github.com/gumruyanzh/keyslam-packs), CC0 1.0.\n"
            "Per-group alpha, space, enter, backspace and modifier takes "
            "across four intensity tiers; converted to 48 kHz mono for "
            "OpenThock.\n"
        )
        (OUTPUT_ROOT / "CREDITS-KEYSLAM.md").write_text(
            "# Keyslam CC0 pack credits\n\n"
            "- `MX Blue CC0 (Real)` — Cherry MX Blue\n"
            "  - Original: \"Mechanical Keyboard 'Cherry Blue Switches'\" by "
            "EricsSoundschmiede, https://freesound.org/s/382057/ (CC0 1.0)\n"
            "  - Sliced and leveled by Keyslam "
            "(https://github.com/gumruyanzh/keyslam-packs), CC0 1.0\n"
            "  - Per-group alpha, space, enter, backspace and modifier takes "
            "across soft/medium/hard/slam; six up takes; 48 kHz mono\n"
        )
        (destination / "LICENSE.txt").write_text(
            "CC0 1.0 Universal\n\n"
            "To the extent possible under law, the authors have waived all "
            "copyright and related or neighboring rights to this work.\n"
            "https://creativecommons.org/publicdomain/zero/1.0/legalcode\n"
        )

        return destination


def install(source: Path) -> None:
    destination = (
        Path.home()
        / "Library"
        / "Application Support"
        / "OpenThock"
        / "Packs"
        / PACK_NAME
    )
    shutil.copytree(source, destination, dirs_exist_ok=True)
    print(f"Installed {PACK_NAME} -> {destination}")


def main() -> int:
    OUTPUT_ROOT.mkdir(parents=True, exist_ok=True)
    destination = build()
    print(f"Built {PACK_NAME} in {destination}")

    if "--install" in sys.argv:
        install(destination)

    print("Restart OpenThock or import the folder from Settings to see it.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
