"""Turns raw simulator captures into App Store-ready screenshots.

For each device folder made by tool/appstore_screenshots.sh it:
  * checks every image is one of Apple's accepted sizes for that class,
  * removes the alpha channel (Apple rejects transparency),
  * copies the chosen screens, in upload order, to docs/app_store_screenshots/.

Needs Pillow:  python3 -m pip install pillow
Usage:         python3 tool/appstore_screenshots_finish.py build/appstore_raw
"""
import shutil
import sys
from pathlib import Path

from PIL import Image

# Folder name -> (simulator, Apple size class, accepted portrait sizes).
DEVICES = {
    "iphone_6_9": ("iPhone 17 Pro Max", "iPhone Dynamic Island large (6.9\")",
                   {(1320, 2868), (1290, 2796), (1260, 2736)}),
    "iphone_6_5": ("iPhone 14 Plus", "iPhone Face ID large (6.5\")",
                   {(1284, 2778), (1242, 2688)}),
    "iphone_6_3": ("iPhone 17 Pro", "iPhone Dynamic Island medium (6.3\")",
                   {(1206, 2622), (1179, 2556)}),
    "iphone_6_1": ("iPhone 16e", "iPhone Face ID medium (6.1\")",
                   {(1170, 2532), (1125, 2436), (1080, 2340)}),
    "iphone_4_7": ("iPhone SE (3rd generation)", "iPhone Home Button (4.7\")",
                   {(750, 1334)}),
    "ipad_13": ("iPad Pro 13-inch (M5)", "iPad 13\"",
                {(2064, 2752), (2048, 2732)}),
    "ipad_11": ("iPad Pro 11-inch (M5)", "iPad 11\"",
                {(1668, 2420), (1668, 2388), (1640, 2360), (1488, 2266),
                 (1512, 2316)}),
}

# Upload order (max 10). The first three show in App Store search results.
# (/daily-spin is an old screen no menu opens; the draw members see is the
# "Today's winner" card on Home, in home_leaderboard.)
ORDER = [
    "home",
    "catalogs",
    "wallet",
    "catalog_viewer",
    "home_leaderboard",
    "add_bill",
    "notifications",
    "admin_dashboard",
    "admin_member_search",
    "branches",
]
# iPad: branches and member search leave most of the big screen empty, so
# the guest home and profile take their places.
ORDER_IPAD = [
    "home",
    "catalogs",
    "wallet",
    "catalog_viewer",
    "home_leaderboard",
    "guest_home",
    "add_bill",
    "admin_dashboard",
    "notifications",
    "profile",
]


def main(raw_root: Path, out_root: Path) -> int:
    problems = 0
    if out_root.exists():
        shutil.rmtree(out_root)
    for folder, (sim, size_class, sizes) in DEVICES.items():
        src = raw_root / folder
        if not src.is_dir():
            print(f"skip {folder}: no captures")
            continue
        dst = out_root / folder
        dst.mkdir(parents=True)
        n = 0
        for name in ORDER_IPAD if folder.startswith("ipad") else ORDER:
            png = src / f"{name}.png"
            if not png.exists():
                print(f"  {folder}: missing {name}")
                problems += 1
                continue
            img = Image.open(png)
            if img.size not in sizes:
                print(f"  {folder}/{name}: {img.size} is not an accepted "
                      f"{size_class} size")
                problems += 1
                continue
            n += 1
            img.convert("RGB").save(dst / f"{n:02d}_{name}.png", optimize=True)
        print(f"{folder}: {n} screenshots, {sim}, {size_class}")
    return 1 if problems else 0


if __name__ == "__main__":
    raw = Path(sys.argv[1] if len(sys.argv) > 1 else "build/appstore_raw")
    sys.exit(main(raw, Path("docs/app_store_screenshots")))
