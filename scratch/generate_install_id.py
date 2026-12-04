#!/usr/bin/env python3
"""
Generate random install IDs matching Godot's TelemetryLogger logic:
    Crypto.new().generate_random_bytes(16).hex_encode()
Produces a 32-character hexadecimal string from 16 cryptographically secure random bytes.
"""

import argparse
import os
import secrets
import sys
from pathlib import Path


def generate_install_id() -> str:
    """Generate a 32-character hex string from 16 cryptographically random bytes."""
    return secrets.token_hex(16)


def get_godot_user_dir() -> Path:
    """Return the platform-specific Godot user:// directory for FORGE."""
    app_data = os.environ.get("APPDATA")
    if app_data and sys.platform.startswith("win"):
        return Path(app_data) / "Godot" / "app_userdata" / "FORGE - Adaptive Dungeon Prototype"
    elif sys.platform == "darwin":
        return Path.home() / "Library" / "Application Support" / "Godot" / "app_userdata" / "FORGE - Adaptive Dungeon Prototype"
    else:
        return Path.home() / ".local" / "share" / "godot" / "app_userdata" / "FORGE - Adaptive Dungeon Prototype"


def main():
    parser = argparse.ArgumentParser(
        description="Generate random install IDs using the same logic as Godot's TelemetryLogger."
    )
    parser.add_argument(
        "-n", "--count",
        type=int,
        default=1,
        help="Number of install IDs to generate (default: 1)"
    )
    parser.add_argument(
        "--apply",
        action="store_true",
        help="Save the generated install ID directly to Godot's forge_install_id.txt in user://"
    )
    parser.add_argument(
        "-o", "--output",
        type=str,
        default=None,
        help="Write generated ID(s) to the specified file path"
    )

    args = parser.parse_args()

    ids = [generate_install_id() for _ in range(max(1, args.count))]

    for i in ids:
        print(i)

    if args.apply:
        target_dir = get_godot_user_dir()
        target_dir.mkdir(parents=True, exist_ok=True)
        target_file = target_dir / "forge_install_id.txt"
        target_file.write_text(ids[0], encoding="utf-8")
        print(f"\n[OK] Applied '{ids[0]}' to Godot user file: {target_file}")

    if args.output:
        out_path = Path(args.output)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text("\n".join(ids) + "\n", encoding="utf-8")
        print(f"[OK] Saved {len(ids)} ID(s) to {out_path}")


if __name__ == "__main__":
    main()
