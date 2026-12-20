#!/usr/bin/env python3
"""Import the supplied festival icons into both native app asset catalogs.

Needs cwebp (brew install webp) for the Android copies.
"""

import json
import shutil
import struct
import subprocess
from pathlib import Path

# Android launchers draw legacy icons at no more than ~192-288 px, so the
# 1024 px artwork (about 1 MB each) is stored as a 432 px WebP (about
# 50 KB). iOS keeps the 1024 px PNG: its single-size app icon needs it.
ANDROID_ICON_SIZE = 432
ANDROID_WEBP_QUALITY = 92


ICONS = {
    "new_year": "HD_new",
    "republic_day": "HD_new",
    "independence_day": "HD_new",
    "holi": "HD_new",
    "deepavali": "HD_new",
    "christmas": "HD_new",
    "thai_pongal": "HD_new",
    "bhogi": "Older_upscaled",
    "mattu_pongal": "Older_upscaled",
    "kaanum_pongal": "Older_upscaled",
    "tamil_new_year": "Older_upscaled",
    "thaipusam": "Older_upscaled",
    "maha_shivaratri": "Older_upscaled",
    "vinayagar_chaturthi": "Older_upscaled",
    "navaratri": "Older_upscaled",
    "ayudha_pooja": "Older_upscaled",
    "vijayadashami": "Older_upscaled",
    "karthigai_deepam": "Older_upscaled",
    "aadi_perukku": "Older_upscaled",
    "vaikasi_visakam": "Older_upscaled",
}


def validate_png(path: Path) -> None:
    with path.open("rb") as image:
        header = image.read(24)
    if header[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError(f"{path} is not a PNG")
    width, height = struct.unpack(">II", header[16:24])
    if (width, height) != (1024, 1024):
        raise ValueError(f"{path} is {width}x{height}, expected 1024x1024")


def main() -> None:
    root = Path(__file__).resolve().parents[1]
    source_root = root / "docs/Balaji_Points_20_Icons_Mixed_Quality (1)"
    android_root = root / "android/app/src/main/res/drawable-nodpi"
    ios_root = root / "ios/Runner/Assets.xcassets"
    contents = {
        "images": [
            {
                "filename": "Icon.png",
                "idiom": "universal",
                "platform": "ios",
                "size": "1024x1024",
            }
        ],
        "info": {"author": "xcode", "version": 1},
    }

    for key, source_folder in ICONS.items():
        source = source_root / source_folder / f"{key}.png"
        validate_png(source)

        ios_set = ios_root / f"{key}.appiconset"
        ios_set.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, ios_set / "Icon.png")
        (ios_set / "Contents.json").write_text(
            json.dumps(contents, indent=2) + "\n", encoding="utf-8"
        )

        android_root.mkdir(parents=True, exist_ok=True)
        (android_root / f"festival_icon_{key}.png").unlink(missing_ok=True)
        subprocess.run(
            [
                "cwebp", "-quiet", "-q", str(ANDROID_WEBP_QUALITY), "-m", "6",
                "-sharp_yuv", "-resize", str(ANDROID_ICON_SIZE),
                str(ANDROID_ICON_SIZE), str(source),
                "-o", str(android_root / f"festival_icon_{key}.webp"),
            ],
            check=True,
        )

    print(f"Imported {len(ICONS)} supplied icons for iOS and Android.")


if __name__ == "__main__":
    main()
